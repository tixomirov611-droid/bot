-- P1.1 regression for the staging reminder queue. Run on a disposable restore.
\set ON_ERROR_STOP on
begin;
do $$ begin
 if current_database() !~ '^check_fleet_[0-9]+$' then
  raise exception 'disposable FLEET restore required';
 end if;
end $$;

create temp table cutover_fixture (
 rental_id uuid primary key, effective_at timestamptz not null,
 opening_amount numeric(16,2) not null check (opening_amount >= 0),
 absorbed_claims uuid[] not null
);
create temp table generated_weeks (
 rental_id uuid not null, week_start date not null, amount numeric(16,2) not null,
 primary key (rental_id,week_start)
);
create temp table active_week_ids (
 rental_id uuid not null, week_start date not null, charge_id uuid not null unique,
 primary key (rental_id,week_start)
);

-- Rehearse the filters and settlement on the staging schema. The real refresh
-- generates candidate weeks. The fixture supplies those weeks explicitly.
create function pg_temp.refresh_one(target_rental uuid, as_of timestamptz)
returns void language plpgsql as $$
declare
 boundary cutover_fixture%rowtype;
 contract public.rental_requests%rowtype;
 first_week date;
 local_week date;
 remaining numeric(16,2);
 opening_paid numeric(16,2);
 charge record;
 settled numeric(16,2);
begin
 select * into strict boundary from cutover_fixture where rental_id=target_rental;
 if as_of<boundary.effective_at then return; end if;
 select * into strict contract from public.rental_requests where id=target_rental;
 first_week:=date_trunc('week',boundary.effective_at at time zone 'Europe/Kyiv')::date;
 local_week:=date_trunc('week',as_of at time zone 'Europe/Kyiv')::date;

 -- Reject historical and future candidates before allocating an ID or upserting.
 insert into active_week_ids(rental_id,week_start,charge_id)
 select g.rental_id,g.week_start,gen_random_uuid() from generated_weeks g
 where g.rental_id=target_rental and g.week_start between first_week and local_week
 on conflict (rental_id,week_start) do nothing;

 -- Recompute from authoritative claims once per ID. The opening already
 -- reflects absorbed claims, including a claim whose confirmation was restamped.
 select coalesce(sum(p.amount),0) into remaining
 from public.payment_claims p
 where p.rental_request_id=target_rental and p.driver_id=contract.driver_id
 and p.status='confirmed' and p.driver_note like '[rent]%' and p.amount>0
 and p.confirmed_at>=boundary.effective_at and p.confirmed_at<=as_of
 and p.id<>all(boundary.absorbed_claims);
 opening_paid:=least(remaining,boundary.opening_amount);
 remaining:=remaining-opening_paid;
 update public.nikcar_rent_opening_balances
 set paid_amount=opening_paid where rental_id=target_rental;

 for charge in
  select a.charge_id,g.* from active_week_ids a join generated_weeks g using(rental_id,week_start)
  where a.rental_id=target_rental and a.week_start<=local_week order by a.week_start
 loop
  settled:=least(remaining,charge.amount);
  remaining:=remaining-settled;
  if exists(select from public.nikcar_weekly_rent where id=charge.charge_id) then
   update public.nikcar_weekly_rent set amount_due=charge.amount,paid_amount=settled,
    status=case when settled=charge.amount then 'paid' else 'pending' end
   where id=charge.charge_id;
  else
   insert into public.nikcar_weekly_rent
    (id,rental_id,driver_id,car_id,week_start,amount_due,paid_amount,status)
   values(charge.charge_id,target_rental,contract.driver_id,contract.car_id,
    charge.week_start,charge.amount,settled,case when settled=charge.amount then 'paid' else 'pending' end);
  end if;

  with new_review as (
   insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
   values(target_rental,contract.driver_id,contract.car_id,charge.charge_id,first_week,'active')
   on conflict(rental_id,weekly_id) do nothing returning id
  )
  insert into reminder_fixture.calls(debt_id,outcome,follow_up_at)
  select id,'contacted',boundary.effective_at from new_review;
 end loop;
end $$;

do $$
declare
 r uuid:=gen_random_uuid();
 drv uuid:=gen_random_uuid();
 car uuid:=gen_random_uuid();
 old_week uuid:=gen_random_uuid();
 old_claim uuid:=gen_random_uuid();
 new_claim uuid:=gen_random_uuid();
 historical_allocation uuid:=gen_random_uuid();
 opening_decision uuid;
 prior jsonb;
 after_refresh jsonb;
 -- Kyiv is UTC+02 here. PostgreSQL runs in UTC to catch session-zone reliance.
 monday date:='2026-12-14';
 boundary timestamptz:='2026-12-13 22:00:00+00';
begin
 if (boundary at time zone 'Europe/Kyiv')::date<>monday
  or ((boundary-interval '1 microsecond') at time zone 'Europe/Kyiv')::date<>monday-1
 then raise exception 'Kyiv midnight test anchors'; end if;

 insert into public.rental_requests(id,driver_id,car_id,status,handed_over_at)
 values(r,drv,car,'approved',boundary-interval '1 month');
 insert into cutover_fixture values(r,boundary,2000,array[old_claim]);
 insert into generated_weeks values(r,monday-14,5500),(r,monday-7,5500),(r,monday,5500),(r,monday+7,5500);
 insert into public.nikcar_weekly_rent(id,rental_id,driver_id,car_id,week_start,amount_due,paid_amount,status)
 values(old_week,r,drv,car,monday-7,5500,3500,'overdue');
 select to_jsonb(w) into strict prior from public.nikcar_weekly_rent w where id=old_week;
 insert into public.payment_claims(id,rental_request_id,driver_id,amount,status,driver_note,confirmed_at)
 values (old_claim,r,drv,3500,'confirmed','[rent] absorbed',boundary),
        (new_claim,r,drv,3500,'confirmed','[rent] new',boundary+interval '1 second'),
        (gen_random_uuid(),r,drv,6000,'pending','[rent] pending',boundary);
 insert into public.nikcar_rent_allocations(id,payment_id,weekly_rent_id,amount)
 values(historical_allocation,old_claim,old_week,3500);
 insert into public.nikcar_rent_opening_balances(rental_id,driver_id,car_id,amount,paid_amount)
 values(r,drv,car,2000,0);
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
 values(r,drv,car,old_week,monday,'active');
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,first_active_week,state)
 values(r,drv,car,monday,'active') returning id into opening_decision;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at)
 select id,'contacted',boundary from reminder_fixture.decisions where rental_id=r;

 perform pg_temp.refresh_one(r,boundary-interval '1 microsecond');
 if exists(select from active_week_ids where rental_id=r)
  or (select count(*) from public.nikcar_weekly_rent where rental_id=r)<>1
 then raise exception 'Monday accrued early'; end if;

 perform pg_temp.refresh_one(r,boundary);
 if (select sum(outstanding) from reminder_fixture.queue where rental_id=r) is distinct from 7500::numeric
  or (select count(*) from active_week_ids where rental_id=r)<>1
  or (select paid_amount from public.nikcar_rent_opening_balances where rental_id=r) is distinct from 0::numeric
  or (select paid_amount from public.nikcar_weekly_rent where rental_id=r and week_start=monday) is distinct from 0::numeric
  or (select count(*) from reminder_fixture.queue where rental_id=r)<>2
  or exists(select from reminder_fixture.queue where rental_id=r and weekly_id=old_week)
 then raise exception 'Monday or absorbed claim incorrect'; end if;

 perform pg_temp.refresh_one(r,boundary+interval '1 second');
 select jsonb_agg(to_jsonb(w) order by week_start) into after_refresh
 from public.nikcar_weekly_rent w where rental_id=r;
 for retry in 1..3 loop
  perform pg_temp.refresh_one(r,boundary+interval '1 second');
  if (select jsonb_agg(to_jsonb(w) order by week_start) from public.nikcar_weekly_rent w where rental_id=r)
       is distinct from after_refresh
   or (select sum(outstanding) from reminder_fixture.queue where rental_id=r) is distinct from 4000::numeric
   or (select amount_due-paid_amount from public.nikcar_weekly_rent where rental_id=r and week_start=monday) is distinct from 4000::numeric
   or (select count(*) from reminder_fixture.queue where rental_id=r)<>1
   or (select paid_amount from public.nikcar_rent_opening_balances where rental_id=r) is distinct from 2000::numeric
  then raise exception 'refresh duplicated a charge, payment or reminder'; end if;
 end loop;
 if (select count(*) from public.nikcar_weekly_rent where rental_id=r)<>2
  or (select to_jsonb(w) from public.nikcar_weekly_rent w where id=old_week) is distinct from prior
  or (select amount from public.nikcar_rent_allocations where id=historical_allocation) is distinct from 3500::numeric
  or (select count(*) from public.nikcar_rent_allocations where weekly_rent_id=old_week)<>1
  or (select count(*) from reminder_fixture.calls c join reminder_fixture.decisions d on d.id=c.debt_id where rental_id=r)<>3
 then raise exception 'historical charge, allocation or call history changed'; end if;
end $$;
rollback;
\echo Kyiv Monday, absorbed claims, repeated refresh and staging reminder queue passed.

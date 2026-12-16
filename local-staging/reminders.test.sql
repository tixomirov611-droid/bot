-- Local only. Every scenario rolls back, including synthetic payments.
\set ON_ERROR_STOP on
begin;
do $$ begin
 if current_database() <> 'fleet_fixture' then raise exception 'fixture DB required'; end if;
end $$;
-- Isolate scenarios from other fixtures without touching persisted reminder history.
update reminder_fixture.decisions set state='archived';
create function pg_temp.expect_queue(expected numeric, n integer) returns void language plpgsql as $$
declare x jsonb; s jsonb;
begin
 x:=public.nikcar_debt_calls_overview_v1(30,'all',60);
 s:=x->'followstats';
 if jsonb_array_length(x->'followups')<>n or (s->>'outstanding_sum')::numeric<>expected
    or (s->>'due')::int+(s->>'upcoming')::int<>n then
   raise exception 'expected % reminders totalling %, got %',n,expected,s;
 end if;
end $$;

do $$
declare
 r uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 w uuid:=gen_random_uuid(); debt uuid; opening uuid; pay uuid:=gen_random_uuid();
 monday date:=date_trunc('week',now() at time zone 'Europe/Kyiv')::date;
 s text; x jsonb; old_week uuid;
begin
 insert into public.rental_requests(id,driver_id,car_id,status,handed_over_at)
 values(r,d,c,'approved',now()-interval '30 days');
 insert into public.nikcar_weekly_rent(id,rental_id,driver_id,car_id,week_start,amount_due,paid_amount,status)
 values(w,r,d,c,monday,5500,0,'overdue');
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
 values(r,d,c,w,monday,'active') returning id into debt;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at,promised_amount)
 values(debt,'promised',now()-interval '1 hour',5500);
 perform pg_temp.expect_queue(5500,1);
 foreach s in array array['held_for_review','disputed','archived','paid','closed'] loop
  update reminder_fixture.decisions set state=s where id=debt;
  perform pg_temp.expect_queue(0,0);
 end loop;
 update reminder_fixture.decisions set state='active' where id=debt;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'disputed',now());
 x:=public.nikcar_debt_calls_overview_v1(30,'promised',60);
 if jsonb_array_length(x->'followups')<>0 or (x->'stats'->>'promised')::int<1
   then raise exception 'history filter changed eligibility'; end if;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'contacted',null);
 perform pg_temp.expect_queue(0,0);
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at,promised_amount)
 values(debt,'promised',now()+interval '1 day',5500);
 -- A new promise alone cannot resolve a dispute.
 perform pg_temp.expect_queue(0,0);
 update reminder_fixture.decisions set resolved_dispute_seq=(
  select max(seq) from reminder_fixture.calls where debt_id=debt and outcome='disputed'
 ) where id=debt;
 -- Two stale weeks, even with call records, cannot bypass the baseline.
 for i in 1..2 loop
  old_week:=gen_random_uuid();
  insert into public.nikcar_weekly_rent(id,rental_id,driver_id,car_id,week_start,amount_due,paid_amount,status)
  values(old_week,r,d,c,monday-i*7,5500,0,'overdue');
  with old as (
   insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
   values(r,d,c,old_week,monday,'active') returning id
  ) insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) select id,'contacted',now() from old;
 end loop;
 perform pg_temp.expect_queue(5500,1);
 -- Pending evidence never reduces the posted balance.
 insert into public.payment_claims(id,rental_request_id,driver_id,amount,status,driver_note)
 values(pay,r,d,3500,'pending','[rent] fixture');
 perform pg_temp.expect_queue(5500,1);
 update public.payment_claims set status='confirmed' where id=pay;
 insert into public.nikcar_rent_allocations(id,payment_id,weekly_rent_id,amount)
 values(gen_random_uuid(),pay,w,3500);
 update public.nikcar_weekly_rent set paid_amount=3500 where id=w;
 perform pg_temp.expect_queue(2000,1);
 perform pg_temp.expect_queue(2000,1);
 x:=public.nikcar_debt_calls_overview_v1(30,'all',60);
 if (x->'followstats'->>'promised_sum')::numeric<>2000 or (x->'followstats'->>'upcoming')::int<>1
   then raise exception 'stale promise amount'; end if;
 update public.nikcar_weekly_rent set paid_amount=5499.99 where id=w;
 perform pg_temp.expect_queue(0.01,1);
 -- Independent opening debt for the same driver. A held debt cannot suppress its sibling.
 insert into public.nikcar_rent_opening_balances(rental_id,driver_id,car_id,amount,paid_amount)
 values(r,d,c,900,200);
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,first_active_week,state)
 values(r,d,c,monday,'held_for_review') returning id into opening;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(opening,'contacted',now());
 perform pg_temp.expect_queue(0.01,1);
 update reminder_fixture.decisions set state='active' where id=opening;
 perform pg_temp.expect_queue(700.01,2);
 update public.nikcar_rent_opening_balances set paid_amount=900 where rental_id=r;
 perform pg_temp.expect_queue(0.01,1);
 update public.nikcar_weekly_rent set status='paid' where id=w;
 perform pg_temp.expect_queue(0,0);
 update public.nikcar_weekly_rent set status='pending',driver_id=gen_random_uuid() where id=w;
 perform pg_temp.expect_queue(0,0);
 update public.nikcar_weekly_rent set driver_id=d where id=w;
 update public.rental_requests set returned_at=now() where id=r;
 perform pg_temp.expect_queue(0,0);
 update public.rental_requests set returned_at=null where id=r;
 update public.nikcar_weekly_rent set paid_amount=5500 where id=w;
 perform pg_temp.expect_queue(0,0);
 update public.nikcar_weekly_rent set paid_amount=6000 where id=w;
 perform pg_temp.expect_queue(0,0);
 -- Rehearse three independent confirmed claims from the same original position.
 -- Native allocation is capped at the charge. Excess stays with the claim.
 for i in 1..3 loop
  begin
   declare tender numeric:=(array[3500,5500,6000])[i]; credit numeric;
   begin
    update public.payment_claims set amount=tender where id=pay;
    update public.nikcar_rent_allocations a set amount=least(wr.amount_due,p.amount)
     from public.nikcar_weekly_rent wr,public.payment_claims p
     where a.payment_id=p.id and wr.id=a.weekly_rent_id and wr.id=w and p.id=pay
       and p.status='confirmed' and p.driver_id=wr.driver_id and p.rental_request_id=wr.rental_id;
    update public.nikcar_weekly_rent set paid_amount=(
     select sum(amount) from public.nikcar_rent_allocations where weekly_rent_id=w
    ) where id=w;
    select p.amount-sum(a.amount) into credit from public.payment_claims p
     join public.nikcar_rent_allocations a on a.payment_id=p.id where p.id=pay group by p.id,p.amount;
    if credit is distinct from (array[0,0,500])[i]::numeric then raise exception 'incorrect carry credit'; end if;
    perform pg_temp.expect_queue(case when i=1 then 2000 else 0 end,case when i=1 then 1 else 0 end);
   end;
  end;
 end loop;
 if (select count(*) from reminder_fixture.calls where debt_id=debt)<>4 then raise exception 'lost call history'; end if;
end $$;
rollback;

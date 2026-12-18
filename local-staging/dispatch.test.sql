-- Local synthetic decisions only. No external sends, no committed changes.
\set ON_ERROR_STOP on
begin isolation level read committed;
do $$
declare
 r uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 w uuid:=gen_random_uuid(); debt uuid; opening uuid; decision text;
 monday date:=date_trunc('week',now() at time zone 'Europe/Kyiv')::date;
 ts timestamptz:=now()-interval '2 hours';
 task reminder_fixture.dispatch_candidates; replacement reminder_fixture.dispatch_candidates;
begin
 if current_database()<>'fleet_fixture' then raise exception 'local fixture required'; end if;
 if has_schema_privilege('fleet_viewer','reminder_fixture','USAGE')
  or has_table_privilege('fleet_viewer','reminder_fixture.simulations','INSERT')
  or has_function_privilege('fleet_viewer','reminder_fixture.simulate_one(reminder_fixture.dispatch_candidates)','EXECUTE')
 then raise exception 'simulation is not private'; end if;
 insert into public.rental_requests(id,driver_id,car_id,status,handed_over_at)
 values(r,d,c,'approved',now()-interval '3 weeks');
 insert into public.nikcar_weekly_rent(id,rental_id,driver_id,car_id,week_start,amount_due,paid_amount,status)
 values(w,r,d,c,monday,5500,0,'pending');
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
 values(r,d,c,w,monday,'active') returning id into debt;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'contacted',now()+interval '1 day');
 if exists(select from reminder_fixture.dispatch_candidates where debt_id=debt) then raise exception 'early selection'; end if;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'promised',ts);
 select * into strict task from reminder_fixture.dispatch_candidates where debt_id=debt;
 replacement:=task;
 replacement.follow_up_at:=now()+interval '1 hour';
 if reminder_fixture.simulate_one(replacement)<>'not_due' then raise exception 'early reminder'; end if;
 replacement:=task;
 replacement.driver_id:=gen_random_uuid();
 if reminder_fixture.simulate_one(replacement)<>'stale' then raise exception 'wrong driver'; end if;
 foreach decision in array array['held_for_review','disputed','closed','paid','archived'] loop
  update reminder_fixture.decisions set state=decision where id=debt;
  if reminder_fixture.simulate_one(task)<>'suppressed' then raise exception 'late state %',decision; end if;
 end loop;
 update reminder_fixture.decisions set state='active' where id=debt;
 update public.rental_requests set returned_at=now() where id=r;
 if reminder_fixture.simulate_one(task)<>'suppressed' then raise exception 'returned car'; end if;
 update public.rental_requests set returned_at=null where id=r;
 update public.nikcar_weekly_rent set paid_amount=5500 where id=w;
 if reminder_fixture.simulate_one(task)<>'suppressed' then raise exception 'paid after selection'; end if;
 update public.nikcar_weekly_rent set paid_amount=6000 where id=w;
 if reminder_fixture.simulate_one(task)<>'suppressed' then raise exception 'overpaid'; end if;
 update public.nikcar_weekly_rent set paid_amount=3500 where id=w;
 if exists(select from reminder_fixture.simulations where debt_id=debt) then raise exception 'suppression consumed slot'; end if;
 begin
  if reminder_fixture.simulate_one(task)<>'simulated' then raise exception 'first try'; end if;
  raise exception using errcode='Z0001',message='intentional rollback';
 exception when sqlstate 'Z0001' then null;
 end;
 if reminder_fixture.simulate_one(task)<>'simulated' then raise exception 'retry after rollback'; end if;
 if reminder_fixture.simulate_one(task)<>'duplicate' then raise exception 'duplicate'; end if;
 if (select outstanding from reminder_fixture.simulations where debt_id=debt) is distinct from 2000 then raise exception 'cached amount'; end if;
 if exists(select from reminder_fixture.dispatch_candidates where debt_id=debt) then raise exception 'already simulated'; end if;
 if not exists(select from reminder_fixture.queue where debt_id=debt) then raise exception 'call incorrectly closed'; end if;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'other',ts);
 if exists(select from reminder_fixture.dispatch_candidates where debt_id=debt) then raise exception 'same time duplicated'; end if;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'other',ts+interval '1 minute');
 select * into strict task from reminder_fixture.dispatch_candidates where debt_id=debt;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'disputed',null);
 if reminder_fixture.simulate_one(task)<>'stale' then raise exception 'missed later dispute'; end if;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(debt,'promised',ts+interval '2 minutes');
 if exists(select from reminder_fixture.dispatch_candidates where debt_id=debt) then raise exception 'unresolved dispute'; end if;
 update reminder_fixture.decisions set resolved_dispute_seq=(select max(seq) from reminder_fixture.calls where debt_id=debt and outcome='disputed') where id=debt;
 select * into strict replacement from reminder_fixture.dispatch_candidates where debt_id=debt;
 if reminder_fixture.simulate_one(task)<>'stale' then raise exception 'superseded slot'; end if;
 if reminder_fixture.simulate_one(replacement)<>'simulated' then raise exception 'new slot blocked'; end if;
 insert into public.nikcar_rent_opening_balances(rental_id,driver_id,car_id,amount,paid_amount) values(r,d,c,1500,0);
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,first_active_week,state)
 values(r,d,c,monday,'active') returning id into opening;
 insert into reminder_fixture.calls(debt_id,outcome,follow_up_at) values(opening,'contacted',ts);
 select * into strict task from reminder_fixture.dispatch_candidates where debt_id=opening;
 update public.nikcar_rent_opening_balances set paid_amount=1500 where rental_id=r;
 if reminder_fixture.simulate_one(task)<>'suppressed' then raise exception 'paid opening'; end if;
 update public.nikcar_rent_opening_balances set paid_amount=1499.99 where rental_id=r;
 if reminder_fixture.simulate_one(task)<>'simulated' then raise exception 'sibling collision'; end if;
 if (select outstanding from reminder_fixture.simulations where debt_id=opening) is distinct from 0.01 then raise exception 'lost kopeck'; end if;
end $$;
rollback;

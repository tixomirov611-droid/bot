-- Disposable table shapes only. No production rows, tokens, auth or jobs.
create role fleet_viewer nologin;
create role api_local login noinherit password 'fixture_only';
grant fleet_viewer to api_local;
create table public.announcements (id uuid, author_id uuid, title_uk text, title_en text, body_uk text, body_en text, pinned boolean, created_at timestamp with time zone, updated_at timestamp with time zone);
create table public.cars (id uuid, plate text, model text, year smallint, daily_rate numeric, status text, created_at timestamp with time zone, vin text, photo_path text, registration_certificate text, registration_photo_path text, weekly_rate numeric, registration_photo_back_path text);
create table public.chat_messages (id uuid, sender_id uuid, body text, created_at timestamp with time zone);
create table public.days_off_notifications (id uuid, day_off_id uuid, recipient_profile_id uuid, kind text, created_at timestamp with time zone, read_at timestamp with time zone);
create table public.driver_days_off (id uuid, driver_id uuid, vehicle_id uuid, date_from date, date_to date, reason text, approved_by uuid, approved_role text, status text, created_at timestamp with time zone, cancelled_at timestamp with time zone, cancelled_by uuid);
create table public.driver_documents (id uuid, driver_id uuid, car_id uuid, kind text, object_path text, created_at timestamp with time zone);
create table public.expense_entries (id uuid, car_id uuid, repair_id uuid, amount numeric, category text, entered_by uuid, created_at timestamp with time zone);
create table public.fleet_damage_reviews (id uuid, car_id uuid, before_file_id uuid, after_file_id uuid, result jsonb, model text, created_at timestamp with time zone, confirmed_at timestamp with time zone, owner_decision text);
create table public.fleet_files (id uuid, car_id uuid, kind text, title text, object_path text, notes text, created_at timestamp with time zone);
create table public.fleet_fines (id uuid, car_id uuid, rental_request_id uuid, driver_id uuid, source text, notice_number text, violation_at timestamp with time zone, amount numeric, status text, notes text, created_at timestamp with time zone, updated_at timestamp with time zone);
create table public.fleet_fuel_price (id boolean, price_uah numeric, updated_at timestamp with time zone, updated_by uuid);
create table public.fleet_fuel_price_history (id bigint, old_price_uah numeric, new_price_uah numeric, changed_at timestamp with time zone, changed_by uuid);
create table public.fleet_inspections (id uuid, car_id uuid, inspected_at timestamp with time zone, odometer_km integer, engine text, brakes text, tires text, body text, notes text, created_at timestamp with time zone);
create table public.fleet_service_events (id uuid, car_id uuid, kind text, title text, due_date date, due_odometer_km integer, current_odometer_km integer, notes text, completed_at timestamp with time zone, created_at timestamp with time zone);
create table public.fleet_tracking_assets (id uuid, car_id uuid, title text, category text, provider text, device_identifier text, note text, created_at timestamp with time zone, updated_at timestamp with time zone, sim_phone text);
create table public.nikcar_ai_memory (id uuid, note text, created_by uuid, created_at timestamp with time zone);
create table public.nikcar_driver_birthdays (profile_id uuid, birth_month smallint, birth_day smallint, share_with_team boolean, updated_at timestamp with time zone);
create table public.nikcar_rent_allocations (id uuid, payment_id uuid, weekly_rent_id uuid, amount numeric, created_at timestamp with time zone);
create table public.nikcar_rent_opening_allocations (payment_id uuid, rental_id uuid, amount numeric);
create table public.nikcar_rent_opening_balances (rental_id uuid, driver_id uuid, car_id uuid, amount numeric, paid_amount numeric, created_at timestamp with time zone);
create table public.nikcar_service_photos (id uuid, ticket_id uuid, storage_path text, uploaded_by uuid, created_at timestamp with time zone);
create table public.nikcar_service_tickets (id uuid, car_id uuid, driver_id uuid, description text, status text, mechanic_id uuid, mechanic_note text, created_at timestamp with time zone, updated_at timestamp with time zone, appointment_at timestamp with time zone, appointment_notice_at timestamp with time zone, appointment_reminder_at timestamp with time zone);
create table public.nikcar_staff_assignments (profile_id uuid, staff_role text, assigned_by uuid, assigned_at timestamp with time zone);
create table public.nikcar_weekly_rent (id uuid, rental_id uuid, driver_id uuid, car_id uuid, week_start date, due_at timestamp with time zone, gross numeric, discount numeric, amount_due numeric, status text, created_at timestamp with time zone, paid_amount numeric);
create table public.payment_claims (id uuid, driver_id uuid, rental_request_id uuid, amount numeric, method text, status text, driver_note text, owner_note text, created_at timestamp with time zone, confirmed_at timestamp with time zone, confirmed_by uuid);
create table public.profiles (id uuid, user_id uuid, full_name text, phone text, role text, access text, hold_reason text, created_at timestamp with time zone, avatar_path text);
create table public.rental_damage_photos (id uuid, rental_request_id uuid, car_id uuid, driver_id uuid, photo_path text, description text, created_at timestamp with time zone);
create table public.rental_requests (id uuid, car_id uuid, driver_id uuid, status text, created_at timestamp with time zone, decided_at timestamp with time zone, handed_over_at timestamp with time zone, returned_at timestamp with time zone, odometer_out_km integer, odometer_in_km integer, fuel_full_out boolean, fuel_full_in boolean, handover_note text, return_note text);
create table public.repair_jobs (id uuid, car_id uuid, vin text, title text, symptoms text, labor_cost numeric, status text, created_by uuid, created_at timestamp with time zone, posted_at timestamp with time zone);
create table public.repair_parts (id uuid, repair_id uuid, item_name text, article text, quantity numeric, unit_price numeric, supplier text, supplier_url text, price_source text, created_at timestamp with time zone);
create table public.sos_requests (id uuid, requester_id uuid, helper_id uuid, category text, note text, location_text text, status text, created_at timestamp with time zone, resolved_at timestamp with time zone);
grant usage on schema public to fleet_viewer;
grant select on all tables in schema public to fleet_viewer;
alter table public.cars add primary key (id);
alter table public.cars alter column id set default gen_random_uuid();
alter table public.cars alter column created_at set default now();
grant insert, update on public.cars to fleet_viewer;
alter table public.cars enable row level security;
create policy local_cars on public.cars to fleet_viewer using (true) with check (true);
insert into profiles(id,user_id,full_name,role,access,created_at) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000011','Тестовий власник','owner','active',now()),
 ('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000012','Тестовий водій','driver','active',now());
insert into cars(id,plate,model,year,status,weekly_rate,created_at) values
 ('00000000-0000-4000-8000-000000000003','TEST-01','Renault · STAGING',2024,'rented',5500,now()),
 ('00000000-0000-4000-8000-000000000004','TEST-02','Skoda · STAGING',2023,'available',5000,now());
insert into rental_requests(id,car_id,driver_id,status,created_at,handed_over_at) values
 ('00000000-0000-4000-8000-000000000005','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000002','approved',now()-interval '10 days',now()-interval '9 days');
insert into nikcar_weekly_rent(id,rental_id,driver_id,car_id,week_start,due_at,gross,discount,amount_due,paid_amount,status,created_at)
 select gen_random_uuid(),id,driver_id,car_id,date_trunc('week',current_date)::date,current_date+6,5500,0,5500,0,'pending',now() from rental_requests;

-- P1.1: offline FLEET only. Never run this fixture against a hosted project.
begin;
do $$ begin
 if current_database() <> 'fleet_fixture' then raise exception 'fixture DB required'; end if;
end $$;
create schema reminder_fixture;
-- Each decision identifies one approved net opening OR one exact weekly charge.
-- Unreviewed source rows have no decision and cannot generate a reminder.
create table reminder_fixture.decisions (
 id uuid primary key default gen_random_uuid(), rental_id uuid not null,
 driver_id uuid not null, car_id uuid not null, weekly_id uuid, resolved_dispute_seq bigint,
 first_active_week date not null check(extract(isodow from first_active_week)=1),
 state text not null check(state in ('active','held_for_review','disputed','closed','paid','archived')),
 unique nulls not distinct(rental_id,weekly_id)
);
create table reminder_fixture.calls (
 seq bigint generated always as identity primary key, debt_id uuid not null references reminder_fixture.decisions,
 created_at timestamptz not null default now(), staff_profile_id uuid, outcome text not null,
 promised_amount numeric(16,2) check(promised_amount>=0), follow_up_at timestamptz, note text
);
-- Use posted net balances. Do not subtract a claim or carry credit a second time.
-- Fail closed on ambiguous joins, stale identities, invalid balances or a status change.
create view reminder_fixture.eligible as
with targets as (
 select id weekly_id,rental_id,driver_id,car_id,week_start,amount_due due,paid_amount paid,status
 from public.nikcar_weekly_rent
 union all
 select null::uuid,rental_id,driver_id,car_id,null::date,amount,paid_amount,'opening'
 from public.nikcar_rent_opening_balances
), checked as (
 select d.id,d.rental_id,d.driver_id,d.car_id,d.first_active_week,d.weekly_id,
        t.week_start,t.due,t.paid,t.status,r.status contract_status,r.returned_at,r.handed_over_at,
        (t.driver_id=d.driver_id and t.car_id=d.car_id and r.driver_id=d.driver_id and r.car_id=d.car_id) matched,
        count(*) over (partition by d.id) matches
 from reminder_fixture.decisions d
 join targets t on t.rental_id=d.rental_id and t.weekly_id is not distinct from d.weekly_id
 join public.rental_requests r on r.id=d.rental_id
 where d.state='active'
)
select id debt_id,rental_id,driver_id,car_id,weekly_id,(due-paid)::numeric(16,2) outstanding
from checked where matches=1 and matched and contract_status='approved'
 and handed_over_at<=now() and returned_at is null
 and due>paid and paid>=0 and due<100000000000000 and due=round(due,2) and paid=round(paid,2)
 and first_active_week<=(now() at time zone 'Europe/Kyiv')::date
 and ((weekly_id is null and status='opening' and week_start is null)
 or (weekly_id is not null and status in ('pending','overdue')
     and week_start between first_active_week and (now() at time zone 'Europe/Kyiv')::date));

-- Rank before filtering: a dispute, cancellation or missing next date suppresses old calls.
create view reminder_fixture.queue as
with latest as (
 select distinct on (debt_id) * from reminder_fixture.calls
 order by debt_id,created_at desc,seq desc
)
select e.*,l.follow_up_at,l.outcome,
 case when l.outcome='promised' and l.promised_amount is not null
      then least(l.promised_amount,e.outstanding) end promised_amount
from latest l join reminder_fixture.eligible e using(debt_id)
join reminder_fixture.decisions d on d.id=e.debt_id
where l.follow_up_at is not null and l.outcome in ('promised','no_answer','contacted','other')
  and not exists (
    select 1 from reminder_fixture.calls dispute
    where dispute.debt_id=e.debt_id and dispute.outcome='disputed'
      and dispute.seq>coalesce(d.resolved_dispute_seq,0)
  );

-- Match the existing FLEET debt-call screen. History filters cannot resurrect reminders.
create function public.nikcar_debt_calls_overview_v1(p_days integer,p_outcome text,p_limit integer)
returns jsonb language sql stable security definer set search_path='' as $$
 with history as (
  select c.*,d.driver_id from reminder_fixture.calls c join reminder_fixture.decisions d on d.id=c.debt_id
  where (p_days is null or c.created_at>=now()-make_interval(days=>p_days))
    and (p_outcome='all' or c.outcome=p_outcome)
 ), q as (select * from reminder_fixture.queue)
 select jsonb_build_object(
  'rows',coalesce((select jsonb_agg(h order by created_at desc,seq desc) from
    (select * from history order by created_at desc,seq desc limit least(100,greatest(0,p_limit))) h),'[]'::jsonb),
  'stats',(select jsonb_build_object('total',count(*),'no_answer',count(*) filter(where outcome='no_answer'),
    'promised',count(*) filter(where outcome='promised'),'promised_amount',coalesce(sum(promised_amount) filter(where outcome='promised'),0)) from history),
  'followups',coalesce((select jsonb_agg(f order by follow_up_at,debt_id) from
    (select * from q order by follow_up_at,debt_id limit 100) f),'[]'::jsonb),
  'followstats',(select jsonb_build_object('due',count(*) filter(where follow_up_at<=now()),
    'upcoming',count(*) filter(where follow_up_at>now()),'promises',count(*) filter(where outcome='promised'),
    'promised_sum',coalesce(sum(promised_amount),0),'outstanding_sum',coalesce(sum(outstanding),0)) from q))
$$;
revoke all on function public.nikcar_debt_calls_overview_v1(integer,text,integer) from public;
grant execute on function public.nikcar_debt_calls_overview_v1(integer,text,integer) to fleet_viewer;

with reviewed as (
 insert into reminder_fixture.decisions(rental_id,driver_id,car_id,weekly_id,first_active_week,state)
 select rental_id,driver_id,car_id,id,week_start,'active' from public.nikcar_weekly_rent
 where rental_id='00000000-0000-4000-8000-000000000005'
 returning id
)
insert into reminder_fixture.calls(debt_id,outcome,follow_up_at)
select id,'contacted',now()+interval '1 day' from reviewed;
notify pgrst,'reload schema';
commit;

-- P1.1: private local simulation. No external delivery or public RPC.
begin;
do $$ begin
 if current_database() <> 'fleet_fixture' then raise exception 'fixture DB required'; end if;
end $$;

create table reminder_fixture.simulations (
 debt_id uuid not null, follow_up_at timestamptz not null, call_seq bigint not null unique,
 rental_id uuid not null, driver_id uuid not null, car_id uuid not null, weekly_id uuid,
 outstanding numeric(16,2) not null check(outstanding>0),
 simulated_at timestamptz not null default clock_timestamp(),
 primary key(debt_id,follow_up_at)
);

-- A candidate is a scheduling identity only. Never trust a cached balance.
create view reminder_fixture.dispatch_candidates as
select q.debt_id,q.rental_id,q.driver_id,q.car_id,q.weekly_id,
       q.follow_up_at,c.seq call_seq,d.first_active_week
from reminder_fixture.queue q
join reminder_fixture.decisions d on d.id=q.debt_id
cross join lateral (
 select seq from reminder_fixture.calls where debt_id=q.debt_id
 order by created_at desc,seq desc limit 1
) c
where q.follow_up_at<=statement_timestamp()
 and not exists (
  select 1 from reminder_fixture.simulations s
  where s.call_seq=c.seq or (s.debt_id=q.debt_id and s.follow_up_at=q.follow_up_at)
 );

create function reminder_fixture.simulate_one(p reminder_fixture.dispatch_candidates)
returns text language plpgsql volatile security invoker set search_path='' as $$
declare
 latest bigint;
 amount numeric;
begin
 if current_setting('transaction_isolation') <> 'read committed' then
  raise exception 'fresh read committed snapshot required';
 end if;
 if p.follow_up_at is null or p.follow_up_at>clock_timestamp() then return 'not_due'; end if;
 -- Serialize competing attempts. The FK on calls also makes a new call wait
 -- behind this decision lock. Read the latest history again after any wait.
 perform 1 from reminder_fixture.decisions d
 where d.id=p.debt_id and d.rental_id=p.rental_id and d.driver_id=p.driver_id
 and d.car_id=p.car_id and d.weekly_id is not distinct from p.weekly_id
 and d.first_active_week=p.first_active_week for update;
 if not found then return 'stale'; end if;
 if exists(select from reminder_fixture.simulations s where s.call_seq=p.call_seq
           or (s.debt_id=p.debt_id and s.follow_up_at=p.follow_up_at)) then
  return 'duplicate';
 end if;
 perform 1 from public.rental_requests where id=p.rental_id for share;
 if p.weekly_id is null then
  perform 1 from public.nikcar_rent_opening_balances where rental_id=p.rental_id for share;
 else
  perform 1 from public.nikcar_weekly_rent where rental_id=p.rental_id and id=p.weekly_id for share;
 end if;
 perform 1 from reminder_fixture.calls where debt_id=p.debt_id order by seq for share;
 select seq into latest from reminder_fixture.calls where debt_id=p.debt_id
 order by created_at desc,seq desc limit 1;
 if latest is distinct from p.call_seq then return 'stale'; end if;
 -- Re-evaluate eligibility and amount after locking, including payment or dispute
 -- committed while this attempt was waiting. Only the database writes a result.
 select q.outstanding into amount from reminder_fixture.queue q
 where q.debt_id=p.debt_id and q.follow_up_at=p.follow_up_at
 and q.rental_id=p.rental_id and q.driver_id=p.driver_id and q.car_id=p.car_id
 and q.weekly_id is not distinct from p.weekly_id and q.outstanding>0;
 if not found then return 'suppressed'; end if;
 insert into reminder_fixture.simulations
 (debt_id,follow_up_at,call_seq,rental_id,driver_id,car_id,weekly_id,outstanding)
 values(p.debt_id,p.follow_up_at,p.call_seq,p.rental_id,p.driver_id,p.car_id,p.weekly_id,amount)
 on conflict do nothing;
 if not found then return 'duplicate'; end if;
 return 'simulated';
end $$;
revoke all on function reminder_fixture.simulate_one(reminder_fixture.dispatch_candidates) from public;
create index calls_latest on reminder_fixture.calls(debt_id,created_at desc,seq desc);
commit;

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

-- Made-up sample data for local development. Not real gyms or addresses.

-- The price is made up. No real price has been decided.
insert into public.plans (id, name, price) values
  ('b0000000-0000-0000-0000-000000000001', 'Monthly, unlimited (sample price)', 299)
on conflict (id) do nothing;

insert into public.partners (id, legal_name, status) values
  ('c0000000-0000-0000-0000-000000000001', 'Sample Fitness Partner', 'active')
on conflict (id) do nothing;

insert into public.gym_locations (partner_id, name, emirate, address, status) values
  ('c0000000-0000-0000-0000-000000000001', 'Sample Gym Marina', 'Dubai', '1 Example Street', 'approved'),
  ('c0000000-0000-0000-0000-000000000001', 'Sample Gym Downtown', 'Dubai', '2 Example Street', 'approved'),
  ('c0000000-0000-0000-0000-000000000001', 'Sample Gym Corniche', 'Abu Dhabi', '3 Example Street', 'approved'),
  ('c0000000-0000-0000-0000-000000000001', 'Sample Gym Al Majaz', 'Sharjah', '4 Example Street', 'approved'),
  ('c0000000-0000-0000-0000-000000000001', 'Sample Gym Not Yet Approved', 'Ajman', '5 Example Street', 'pending');

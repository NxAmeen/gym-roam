-- Made-up sample data for local development. Not real gyms or addresses.

-- Sample workouts, not checked by a fitness professional. Replace before launch.
insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('e0000000-0000-0000-0000-000000000001', 'Sample: Full body starter', 'beginner', 30, 'Strength', 'approved', 'own'),
  ('e0000000-0000-0000-0000-000000000002', 'Sample: Easy cardio', 'beginner', 20, 'Cardio', 'approved', 'own'),
  ('e0000000-0000-0000-0000-000000000003', 'Sample: Core basics', 'beginner', 15, 'Core', 'approved', 'own')
on conflict (id) do nothing;

insert into public.workout_exercises (workout_id, position, name, sets, reps) values
  ('e0000000-0000-0000-0000-000000000001', 1, 'Bodyweight squat', 3, '10'),
  ('e0000000-0000-0000-0000-000000000001', 2, 'Incline push-up', 3, '8'),
  ('e0000000-0000-0000-0000-000000000001', 3, 'Glute bridge', 3, '12'),
  ('e0000000-0000-0000-0000-000000000002', 1, 'Brisk walk', 1, '10 minutes'),
  ('e0000000-0000-0000-0000-000000000002', 2, 'Easy cycling', 1, '10 minutes'),
  ('e0000000-0000-0000-0000-000000000003', 1, 'Dead bug', 3, '8 each side'),
  ('e0000000-0000-0000-0000-000000000003', 2, 'Plank', 3, '20 seconds')
on conflict (workout_id, position) do nothing;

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

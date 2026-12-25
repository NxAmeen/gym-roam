-- Made-up sample data for local development. Not real gyms or addresses.

-- Starter workouts and one program, written by Claude (source own). NOT yet
-- checked by a fitness professional, so they load as pending and members see
-- none of them. Approve each on the dashboard only after that check (the
-- checklist is in the workout content draft). Never seed them as approved.
insert into public.workouts (id, title, level, duration_min, category, status, source) values
  ('e0000000-0000-0000-0000-000000000001', 'Full body basics', 'beginner', 30, 'Strength', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000002', 'Lower body strength', 'intermediate', 40, 'Strength', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000003', 'Upper body strength', 'intermediate', 40, 'Strength', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000004', 'Easy steady cardio', 'beginner', 25, 'Cardio', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000005', 'Interval cardio', 'intermediate', 30, 'Cardio', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000006', 'Low-impact cardio mix', 'beginner', 25, 'Cardio', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000007', 'Core basics', 'beginner', 15, 'Core', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000008', 'Core and balance', 'intermediate', 20, 'Core', 'pending', 'own'),
  ('e0000000-0000-0000-0000-000000000009', 'Mobility and stretch', 'advanced', 20, 'Core', 'pending', 'own')
on conflict (id) do nothing;

insert into public.workout_exercises (workout_id, position, name, sets, reps) values
  ('e0000000-0000-0000-0000-000000000001', 1, 'Bodyweight squat', 3, '10'),
  ('e0000000-0000-0000-0000-000000000001', 2, 'Incline push-up (hands on a bench)', 3, '8'),
  ('e0000000-0000-0000-0000-000000000001', 3, 'Glute bridge', 3, '12'),
  ('e0000000-0000-0000-0000-000000000001', 4, 'Dumbbell row (light weight)', 3, '10'),
  ('e0000000-0000-0000-0000-000000000001', 5, 'Dumbbell shoulder press (light weight)', 2, '10'),
  ('e0000000-0000-0000-0000-000000000001', 6, 'Plank', 3, '20 seconds'),
  ('e0000000-0000-0000-0000-000000000002', 1, 'Goblet squat', 4, '10'),
  ('e0000000-0000-0000-0000-000000000002', 2, 'Romanian deadlift (dumbbells)', 3, '10'),
  ('e0000000-0000-0000-0000-000000000002', 3, 'Reverse lunge', 3, '10 each leg'),
  ('e0000000-0000-0000-0000-000000000002', 4, 'Step-up', 3, '10 each leg'),
  ('e0000000-0000-0000-0000-000000000002', 5, 'Hip thrust', 3, '12'),
  ('e0000000-0000-0000-0000-000000000002', 6, 'Standing calf raise', 3, '15'),
  ('e0000000-0000-0000-0000-000000000003', 1, 'Push-up', 4, '8'),
  ('e0000000-0000-0000-0000-000000000003', 2, 'One-arm dumbbell row', 3, '10 each side'),
  ('e0000000-0000-0000-0000-000000000003', 3, 'Dumbbell shoulder press', 3, '10'),
  ('e0000000-0000-0000-0000-000000000003', 4, 'Lat pulldown (machine)', 3, '10'),
  ('e0000000-0000-0000-0000-000000000003', 5, 'Dumbbell biceps curl', 2, '12'),
  ('e0000000-0000-0000-0000-000000000003', 6, 'Triceps pushdown (cable)', 2, '12'),
  ('e0000000-0000-0000-0000-000000000004', 1, 'Easy walk (warm-up)', 1, '5 minutes'),
  ('e0000000-0000-0000-0000-000000000004', 2, 'Steady walk or easy cycling', 1, '15 minutes'),
  ('e0000000-0000-0000-0000-000000000004', 3, 'Easy walk (cool-down)', 1, '5 minutes'),
  ('e0000000-0000-0000-0000-000000000005', 1, 'Easy jog or cycling (warm-up)', 1, '5 minutes'),
  ('e0000000-0000-0000-0000-000000000005', 2, '1 minute fast, then 90 seconds easy', 8, '1 round'),
  ('e0000000-0000-0000-0000-000000000005', 3, 'Easy walk (cool-down)', 1, '5 minutes'),
  ('e0000000-0000-0000-0000-000000000006', 1, 'Stationary bike, easy pace', 1, '8 minutes'),
  ('e0000000-0000-0000-0000-000000000006', 2, 'Rowing machine, easy pace', 1, '6 minutes'),
  ('e0000000-0000-0000-0000-000000000006', 3, 'Cross-trainer, easy pace', 1, '8 minutes'),
  ('e0000000-0000-0000-0000-000000000006', 4, 'Easy walk (cool-down)', 1, '3 minutes'),
  ('e0000000-0000-0000-0000-000000000007', 1, 'Dead bug', 3, '8 each side'),
  ('e0000000-0000-0000-0000-000000000007', 2, 'Bird dog', 3, '8 each side'),
  ('e0000000-0000-0000-0000-000000000007', 3, 'Plank', 3, '20 seconds'),
  ('e0000000-0000-0000-0000-000000000007', 4, 'Side plank on knees', 2, '15 seconds each side'),
  ('e0000000-0000-0000-0000-000000000008', 1, 'Plank', 3, '40 seconds'),
  ('e0000000-0000-0000-0000-000000000008', 2, 'Side plank', 3, '20 seconds each side'),
  ('e0000000-0000-0000-0000-000000000008', 3, 'Dead bug (slow)', 3, '10 each side'),
  ('e0000000-0000-0000-0000-000000000008', 4, 'Single-leg balance', 3, '30 seconds each side'),
  ('e0000000-0000-0000-0000-000000000008', 5, 'Pallof press (cable or band)', 3, '10 each side'),
  ('e0000000-0000-0000-0000-000000000009', 1, 'Cat-cow', 2, '10'),
  ('e0000000-0000-0000-0000-000000000009', 2, 'Open book (thoracic rotation)', 2, '8 each side'),
  ('e0000000-0000-0000-0000-000000000009', 3, 'Hip flexor stretch', 2, '30 seconds each side'),
  ('e0000000-0000-0000-0000-000000000009', 4, 'Hamstring stretch', 2, '30 seconds each side'),
  ('e0000000-0000-0000-0000-000000000009', 5, 'Deep squat hold', 3, '30 seconds'),
  ('e0000000-0000-0000-0000-000000000009', 6, 'Pigeon pose', 2, '45 seconds each side'),
  ('e0000000-0000-0000-0000-000000000009', 7, 'Child''s pose', 2, '30 seconds')
on conflict (workout_id, position) do nothing;

-- Beginner 4-week start: 3 workouts a week, built from the beginner workouts above.
insert into public.programs (id, title, level, weeks, status, source) values
  ('e1000000-0000-0000-0000-000000000001', 'Beginner 4-week start', 'beginner', 4, 'pending', 'own')
on conflict (id) do nothing;

insert into public.program_workouts (program_id, week, position, workout_id) values
  ('e1000000-0000-0000-0000-000000000001', 1, 1, 'e0000000-0000-0000-0000-000000000001'),
  ('e1000000-0000-0000-0000-000000000001', 1, 2, 'e0000000-0000-0000-0000-000000000004'),
  ('e1000000-0000-0000-0000-000000000001', 1, 3, 'e0000000-0000-0000-0000-000000000007'),
  ('e1000000-0000-0000-0000-000000000001', 2, 1, 'e0000000-0000-0000-0000-000000000001'),
  ('e1000000-0000-0000-0000-000000000001', 2, 2, 'e0000000-0000-0000-0000-000000000006'),
  ('e1000000-0000-0000-0000-000000000001', 2, 3, 'e0000000-0000-0000-0000-000000000007'),
  ('e1000000-0000-0000-0000-000000000001', 3, 1, 'e0000000-0000-0000-0000-000000000001'),
  ('e1000000-0000-0000-0000-000000000001', 3, 2, 'e0000000-0000-0000-0000-000000000004'),
  ('e1000000-0000-0000-0000-000000000001', 3, 3, 'e0000000-0000-0000-0000-000000000007'),
  ('e1000000-0000-0000-0000-000000000001', 4, 1, 'e0000000-0000-0000-0000-000000000001'),
  ('e1000000-0000-0000-0000-000000000001', 4, 2, 'e0000000-0000-0000-0000-000000000006'),
  ('e1000000-0000-0000-0000-000000000001', 4, 3, 'e0000000-0000-0000-0000-000000000007')
on conflict (program_id, week, position) do nothing;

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

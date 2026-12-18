-- A member's name is at most 100 characters, as at sign-up and in the app.
-- Members can change their name directly, and the desk shows it at check-in,
-- so the database now holds the same limit. Sign-up already trims to 100.

alter table public.members
  add constraint members_full_name_length check (char_length(full_name) <= 100);

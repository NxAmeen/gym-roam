-- A month can be calculated only 24 hours after it ends. A gym desk without a
-- connection can still send a visit it saw before midnight for that long, and
-- an approved month cannot change. The test names the moments itself, because
-- the database clock cannot be changed. Everything is rolled back.

begin;

select plan(6);

select ok(not private.month_closed('2026-01-17', '2026-01-31 12:00+04'),
  'a month is not closed while it is still running');
select ok(not private.month_closed('2026-01-17', '2026-02-01 00:00+04'),
  'a month is not closed the moment it ends');
select ok(not private.month_closed('2026-01-17', '2026-02-01 23:59:59+04'),
  'a month is not closed in the 24 hours after it ends');
select ok(private.month_closed('2026-01-17', '2026-02-02 00:00+04'),
  'a month is closed 24 hours after it ends, on UAE time');
select ok(private.month_closed('2026-01-01', '2026-03-15 09:00+04'),
  'a month that ended long ago is closed');
select ok(not has_function_privilege('authenticated', 'private.month_closed(date, timestamptz)', 'execute'),
  'only the database itself can call it');

select * from finish();

rollback;

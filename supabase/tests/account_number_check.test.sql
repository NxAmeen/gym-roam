-- The check that keeps bank account numbers out of payout references and
-- correction reasons. It refuses anything that is a real IBAN (the right shape
-- and the standard checksum), from any country, also typed with spaces, in
-- lower case or inside a sentence. Ordinary references pass. Uses made-up
-- values only. Everything is rolled back.

begin;

select plan(20);

-- 1-5. Real IBANs from several countries are refused.
select ok(private.looks_like_account_number('GB82WEST12345698765432'), 'a UK IBAN is refused');
select ok(private.looks_like_account_number('DE89370400440532013000'), 'a German IBAN is refused');
select ok(private.looks_like_account_number('FR1420041010050500013M02606'), 'a French IBAN with a letter is refused');
select ok(private.looks_like_account_number('NL91ABNA0417164300'), 'a Dutch IBAN is refused');
select ok(private.looks_like_account_number('AE070331234567890123456'), 'a UAE IBAN is refused');

-- 6-8. However it is typed.
select ok(private.looks_like_account_number('gb82 west 1234 5698 7654 32'), 'spaces and lower case are refused');
select ok(private.looks_like_account_number('IBAN: GB82 WEST 1234 5698 7654 32'), 'a label before it is refused');
select ok(private.looks_like_account_number('to DE89 3704 0044 0532 0130 00 thanks'), 'words around it are refused');

-- 9. The earlier rule stays: AE and 21 digits, even with a wrong checksum.
select ok(private.looks_like_account_number('AE000000000000000000000'), 'the earlier UAE rule still refuses');

-- 10-18. Ordinary references and sentences pass.
select ok(not private.looks_like_account_number('TT24123456789012'), 'a transfer reference with an IBAN-like shape passes');
select ok(not private.looks_like_account_number('FT24123ABCDE'), 'a short bank reference passes');
select ok(not private.looks_like_account_number('PAYOUT2026DEC0001'), 'a reference with a year passes');
select ok(not private.looks_like_account_number('E2E-REF-0001'), 'a short reference with dashes passes');
select ok(not private.looks_like_account_number('Transfer for December 2026'), 'a plain sentence passes');
select ok(not private.looks_like_account_number('GB82 WEST 1234 5698 7654 33'), 'a wrong checksum is not an IBAN');
select ok(not private.looks_like_account_number(null), 'null passes');
select ok(not private.looks_like_account_number(''), 'an empty value passes');
select ok(not private.looks_like_account_number('Not a mistake: the desk scanned your code at 10:00.'),
  'a reply to a member passes');

-- 19-20. Only the database's own functions can run the helpers.
select ok(not has_function_privilege('authenticated', 'private.looks_like_account_number(text)', 'execute'),
  'members and administrators cannot call the check directly');
select ok(not has_function_privilege('anon', 'private.looks_like_account_number(text)', 'execute'),
  'signed-out users cannot call the check');

select * from finish();

rollback;

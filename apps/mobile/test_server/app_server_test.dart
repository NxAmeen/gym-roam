// The app's real server code against the real local database, with no fakes.
// Needs the local Supabase stack. Not part of `flutter test`; run it with
// `flutter test test_server`. All accounts are made up and new on each run.
@Timeout(Duration(minutes: 2))
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/auth/consent.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/offline_desk.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/new_id.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_server.dart';

/// One person with the app on their own phone.
class Person {
  Person(this.client)
      : auth = SupabaseAuthService(client),
        gyms = SupabaseGymService(client),
        checkIn = SupabaseCheckInService(client),
        membership = SupabaseMembershipService(client),
        workouts = SupabaseWorkoutService(client);

  final SupabaseClient client;
  final SupabaseAuthService auth;
  final SupabaseGymService gyms;
  final SupabaseCheckInService checkIn;
  final SupabaseMembershipService membership;
  final SupabaseWorkoutService workouts;

  String get id => client.auth.currentUser!.id;
}

void main() {
  // Names differ on every run, so the tests need no database reset.
  final run = newId().substring(0, 8);
  final random = Random.secure();
  final password = List.generate(20, (_) => random.nextInt(36).toRadixString(36)).join();
  final gym = newId();
  final hiddenGym = newId();
  final workout = newId();
  final pendingWorkout = newId();
  final program = newId();

  late LocalServer server;
  late Person member; // paying, unlimited visits
  late Person limited; // one visit per period
  late Person visitor; // never joined
  late Person noConsent; // joined, but agreed to old wording
  late Person desk; // front-desk staff at the gym
  late Person desk2; // a second desk at the same gym

  Future<Person> signUp(String name, {String consent = consentVersion}) async {
    final person = Person(server.phone());
    final signedIn = await person.auth.signUp(
      email: 'app-$name-$run@example.test',
      password: password,
      fullName: 'Test $name',
      emirate: 'Dubai',
      consentVersion: consent,
    );
    expect(signedIn, isTrue);
    return person;
  }

  Future<RedeemResult> showCode(Person who, {String? code, String? attempt}) async => desk.checkIn
      .redeem(
        code: code ?? (await who.checkIn.issueCode()).code,
        locationId: gym,
        method: VerificationMethod.shortCode,
        attemptId: attempt ?? newId(),
      );

  setUpAll(() async {
    server = LocalServer.find();
    [member, limited, visitor, noConsent, desk, desk2] = await Future.wait([
      signUp('member'),
      signUp('limited'),
      signUp('visitor'),
      signUp('noconsent', consent: 'old-wording'),
      signUp('desk'),
      signUp('desk2'),
    ]);
    // Membership is given the way the payment webhook gives it.
    await localSql('''
do \$\$
declare
  partner uuid := gen_random_uuid();
begin
  insert into public.partners (id, legal_name, status) values (partner, 'App Gym $run', 'active');
  insert into public.gym_locations (id, partner_id, name, emirate, address, status) values
    ('$gym', partner, 'App Branch $run', 'Fujairah', '1 Test Street', 'approved'),
    ('$hiddenGym', partner, 'App Hidden $run', 'Fujairah', '2 Test Street', 'pending');
  insert into public.gym_staff (user_id, gym_location_id) values
    ('${desk.id}', '$gym'), ('${desk2.id}', '$gym');

  insert into public.plans (name, price, is_active, visit_limit, stripe_price_id) values
    ('App Unlimited $run', 300, false, null, 'price_u_$run'),
    ('App One Visit $run', 100, false, 1, 'price_l_$run');
  perform public.billing_link('${member.id}', 'cus_m_$run', null);
  perform public.billing_link('${limited.id}', 'cus_l_$run', null);
  perform public.billing_link('${noConsent.id}', 'cus_n_$run', null);
  perform public.billing_record_paid_period('cus_m_$run', 'sub_m_$run', 'in_m_$run', 'price_u_$run',
    now() - interval '1 minute', now() + interval '30 days', 300, 0);
  perform public.billing_record_paid_period('cus_l_$run', 'sub_l_$run', 'in_l_$run', 'price_l_$run',
    now() - interval '1 minute', now() + interval '30 days', 100, 0);
  perform public.billing_record_paid_period('cus_n_$run', 'sub_n_$run', 'in_n_$run', 'price_u_$run',
    now() - interval '1 minute', now() + interval '30 days', 300, 0);
  perform public.billing_set_status('cus_m_$run', 'sub_m_$run', 'active', false, now() + interval '30 days');

  insert into public.workouts (id, title, level, duration_min, category, status, source) values
    ('$workout', 'App Workout $run', 'beginner', 20, 'strength', 'approved', 'own'),
    ('$pendingWorkout', 'App Pending $run', 'beginner', 20, 'strength', 'pending', 'own');
  insert into public.workout_exercises (workout_id, position, name, sets, reps) values
    ('$workout', 2, 'Second', 2, '12'), ('$workout', 1, 'First', 3, '10');
  insert into public.programs (id, title, level, weeks, status, source)
    values ('$program', 'App Program $run', 'beginner', 1, 'pending', 'own');
  insert into public.program_workouts (program_id, week, position, workout_id)
    values ('$program', 1, 1, '$workout'), ('$program', 1, 2, '$workout');
  update public.programs set status = 'approved' where id = '$program';
end \$\$;
''');
  });

  // The analyzer allows this only under test/, and these tests must stay out of it.
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('accounts', () {
    test('sign-up saves the name, Emirate and consent', () async {
      final profile = await member.auth.loadOwnProfile();
      expect(profile!['full_name'], 'Test member');
      expect(profile['emirate_of_residence'], 'Dubai');
      final consent = await member.auth.consentStatus();
      expect(consent.needsConsent, isFalse);
      // The wording in the app and the version the database asks for agree.
      expect(consent.currentVersion, consentVersion);
    });

    test('a member corrects their own name', () async {
      await visitor.auth.updateOwnProfile(fullName: 'Test New Name', emirate: null);
      final profile = await visitor.auth.loadOwnProfile();
      expect(profile!['full_name'], 'Test New Name');
      expect(profile['emirate_of_residence'], isNull);
    });

    test('changing email needs the right password', () async {
      await expectLater(
        visitor.auth.changeEmail(
          newEmail: 'app-new-$run@example.test',
          currentPassword: 'not-the-password',
        ),
        throwsA(isA<ChangeEmailException>()
            .having((e) => e.problem, 'problem', ChangeEmailProblem.wrongPassword)),
      );
      expect(await visitor.auth.pendingEmail(), isNull);
    });

    test('changing to an email in use is refused', () async {
      await expectLater(
        visitor.auth.changeEmail(
          newEmail: 'app-member-$run@example.test',
          currentPassword: password,
        ),
        throwsA(isA<ChangeEmailException>()
            .having((e) => e.problem, 'problem', ChangeEmailProblem.emailTaken)),
      );
    });

    test('a wrong reset code and a reused password are told apart', () async {
      final phone = Person(server.phone());
      await expectLater(
        phone.auth.verifyPasswordResetCode(
          email: 'app-visitor-$run@example.test',
          code: '000000',
        ),
        throwsA(isA<PasswordResetException>()
            .having((e) => e.problem, 'problem', PasswordResetProblem.badCode)),
      );
      await expectLater(
        visitor.auth.setNewPassword(password: password),
        throwsA(isA<PasswordResetException>()
            .having((e) => e.problem, 'problem', PasswordResetProblem.samePassword)),
      );
      await expectLater(
        visitor.auth.setNewPassword(password: 'short'),
        throwsA(isA<PasswordResetException>()
            .having((e) => e.problem, 'problem', PasswordResetProblem.weakPassword)),
      );
    });
  });

  group('gyms', () {
    test('more gyms than one answer holds are all listed', () async {
      // The server cuts an answer at 1,000 rows without saying so. One name
      // for all, so the order must not depend on the name alone.
      await localSql('''
insert into public.gym_locations (id, partner_id, name, emirate, address, status)
select gen_random_uuid(), partner_id, 'Many $run', 'Fujairah', 'Street ' || g, 'approved'
from public.gym_locations, generate_series(1, 1005) g where id = '$gym';
''');
      final many = (await member.gyms.loadGyms(emirate: 'Fujairah'))
          .where((listed) => listed.name == 'Many $run');
      expect({for (final listed in many) listed.address}, hasLength(1005));
      // Hidden again, so other runs and the app are not filled with them.
      await localSql(
        "update public.gym_locations set status = 'suspended' where name = 'Many $run';",
      );
    });

    test('a member sees approved gyms only, by Emirate', () async {
      final names = [for (final g in await member.gyms.loadGyms(emirate: 'Fujairah')) g.name];
      expect(names, contains('App Branch $run'));
      expect(names, isNot(contains('App Hidden $run')));
      final dubai = [for (final g in await member.gyms.loadGyms(emirate: 'Dubai')) g.name];
      expect(dubai, isNot(contains('App Branch $run')));
    });
  });

  group('membership', () {
    test('a paid invoice makes a member', () async {
      final mine = await member.membership.load();
      expect(mine.isMember, isTrue);
      expect(mine.planName, 'App Unlimited $run');
      expect(mine.price, 300);
      expect(mine.visitLimit, isNull);
      expect(mine.validUntil!.isAfter(DateTime.now().add(const Duration(days: 29))), isTrue);
      expect(mine.billing!.status, BillingStatus.active);
      expect(mine.billing!.renewalOff, isFalse);
    });

    test('someone who never joined sees the plan on sale', () async {
      final mine = await visitor.membership.load();
      expect(mine.isMember, isFalse);
      expect(mine.billing, isNull);
      expect(mine.planName, isNotNull);
      expect(mine.price, isNotNull);
    });

    test('a cancelled renewal keeps the paid period', () async {
      await localSql("select public.billing_set_status('cus_m_$run', 'sub_m_$run', 'active', true, "
          "now() + interval '30 days');");
      final mine = await member.membership.load();
      expect(mine.isMember, isTrue);
      expect(mine.billing!.renewalOff, isTrue);
      expect((await member.checkIn.issueCode()).code, isNotEmpty);
    });
  });

  group('check-in', () {
    test('the desk admits a member once per code', () async {
      final issued = await member.checkIn.issueCode();
      expect(issued.validFor, lessThanOrEqualTo(codeLifetime));

      final first = await showCode(member, code: issued.code);
      expect(first.result, 'admitted');
      expect(first.memberName, 'Test member');

      final second = await showCode(member, code: issued.code);
      expect(second.result, 'already_used');
      expect(second.memberName, isNull);
    });

    test('a lost reply sent again does not count twice', () async {
      final before = (await member.auth.myData())['visits'] as List;
      final code = (await member.checkIn.issueCode()).code;
      final attempt = newId();
      expect((await showCode(member, code: code, attempt: attempt)).result, 'admitted');
      expect((await showCode(member, code: code, attempt: attempt)).result, 'admitted');
      final after = (await member.auth.myData())['visits'] as List;
      expect(after.length, before.length + 1);
    });

    test('an unknown code is refused', () async {
      expect((await showCode(member, code: 'ZZZZZZZZ')).result, 'invalid_code');
    });

    test('only staff of that gym can check anyone in', () async {
      final answer = await visitor.checkIn.redeem(
        code: (await member.checkIn.issueCode()).code,
        locationId: gym,
        method: VerificationMethod.qr,
        attemptId: newId(),
      );
      expect(answer.result, 'not_staff');
    });

    test('staff see their own gym, members see none', () async {
      final mine = await desk.checkIn.staffLocations();
      expect(mine.single.id, gym);
      expect(mine.single.name, 'App Branch $run');
      expect(await member.checkIn.staffLocations(), isEmpty);
    });

    test('no membership, no code', () async {
      await expectLater(visitor.checkIn.issueCode(), throwsA(isA<NoActiveSubscription>()));
    });

    test('old consent gives no code until the member agrees', () async {
      await expectLater(noConsent.checkIn.issueCode(), throwsA(isA<ConsentRequired>()));
      expect(await noConsent.workouts.loadWorkouts(), isEmpty);

      await noConsent.auth.giveConsent(consentVersion);
      expect((await noConsent.checkIn.issueCode()).code, isNotEmpty);
    });

    test('two desks checking one code together admit once', () async {
      for (var round = 0; round < 5; round++) {
        final code = (await member.checkIn.issueCode()).code;
        final answers = await Future.wait([
          for (final d in [desk, desk2])
            d.checkIn.redeemOffline(
              PendingVisit(
                id: newId(),
                code: code,
                locationId: gym,
                method: VerificationMethod.qr,
                seenAt: DateTime.now(),
              ),
              sentAt: DateTime.now(),
            ),
        ]);
        expect(answers, unorderedEquals(['admitted', 'already_used']));
      }
    });

    test('a one-visit plan stops at one visit, even at two desks together', () async {
      // One desk saw a code while offline. The member then shows a new code at
      // the other desk just as the first one sends what it saved.
      final old = await limited.checkIn.issueCode();
      final saved = PendingVisit(
        id: newId(),
        code: old.code,
        locationId: gym,
        method: VerificationMethod.qr,
        seenAt: DateTime.now(),
      );
      final fresh = await limited.checkIn.issueCode();
      final answers = await Future.wait([
        showCode(limited, code: fresh.code).then((r) => r.result),
        desk2.checkIn.redeemOffline(saved, sentAt: DateTime.now()),
      ]);
      expect(answers, unorderedEquals(['admitted', 'visit_limit_reached']));
      final mine = await limited.membership.load();
      expect((mine.visitLimit, mine.visitsUsed), (1, 1));
      await expectLater(limited.checkIn.issueCode(), throwsA(isA<VisitLimitReached>()));
    });

    test('a new code asked for during a desk check does not break either', () async {
      final code = (await member.checkIn.issueCode()).code;
      final marker = newId();
      // The desk's check, slowed down: it holds the code while the phone asks.
      final deskCheck = localSql('''
do \$\$
declare
  answer text;
begin
  perform 1 from public.access_tokens
    where token_hash = encode(sha256(convert_to('$code', 'utf8')), 'hex') for update;
  perform set_config('application_name', '$marker', false);
  perform pg_sleep(3);
  perform set_config('request.jwt.claims', '{"sub":"${desk.id}","role":"authenticated"}', true);
  select r.result into answer
    from public.redeem_access_token('$code', '$gym', 'qr', gen_random_uuid()) r;
  if answer <> 'admitted' then raise exception 'desk answer: %', answer; end if;
end \$\$;
''');
      // Ask only once the desk's check really holds the code.
      await localSql('''
do \$\$
begin
  for i in 1..200 loop
    perform pg_stat_clear_snapshot();
    exit when exists (select 1 from pg_stat_activity where application_name = '$marker');
    perform pg_sleep(0.05);
  end loop;
end \$\$;
''');
      final next = await member.checkIn.issueCode();
      await deskCheck;
      expect(next.code, isNot(code));
    });

    test('a visit saved offline is counted once when sent', () async {
      final before = (await member.auth.myData())['visits'] as List;
      final code = (await member.checkIn.issueCode()).code;
      final saved = OfflineDesk(desk.checkIn);
      final id = newId();
      final seenAt = DateTime.now();
      await saved.save(
        code: code,
        locationId: gym,
        method: VerificationMethod.qr,
        seenAt: seenAt,
        id: id,
      );
      expect(await saved.pendingCount(), 1);

      final summary = await saved.send();
      expect((summary.sent, summary.flagged, summary.refused), (1, 0, false));
      expect(await saved.pendingCount(), 0);

      // The reply was lost, so the phone sends the same visit again.
      final again = await desk.checkIn.redeemOffline(
        PendingVisit(
          id: id,
          code: code,
          locationId: gym,
          method: VerificationMethod.qr,
          seenAt: seenAt,
        ),
        sentAt: DateTime.now(),
      );
      expect(again, 'admitted');
      final after = (await member.auth.myData())['visits'] as List;
      expect(after.length, before.length + 1);
    });

    test('a made-up offline code is flagged, not counted', () async {
      final saved = OfflineDesk(desk.checkIn);
      await saved.save(
        code: 'YYYYYYYY',
        locationId: gym,
        method: VerificationMethod.shortCode,
        seenAt: DateTime.now(),
        id: newId(),
      );
      final summary = await saved.send();
      expect((summary.sent, summary.flagged), (1, 1));
      expect(await saved.pendingCount(), 0);
    });
  });

  group('workouts', () {
    test('members see approved workouts, exercises in order', () async {
      final titles = [for (final w in await member.workouts.loadWorkouts()) w.title];
      expect(titles, contains('App Workout $run'));
      expect(titles, isNot(contains('App Pending $run')));
      final exercises = await member.workouts.loadExercises(workout);
      expect([for (final e in exercises) e.name], ['First', 'Second']);
    });

    test('someone who never joined sees and logs none', () async {
      expect(await visitor.workouts.isMember(), isFalse);
      expect(await visitor.workouts.loadWorkouts(), isEmpty);
      await expectLater(
        visitor.workouts.logWorkout(workout, logId: newId()),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('logging a workout moves the program and the streak on', () async {
      expect(await member.workouts.isMember(), isTrue);
      expect([for (final p in await member.workouts.loadPrograms()) p.id], contains(program));
      final slots = await member.workouts.loadProgramWorkouts(program);
      expect([for (final s in slots) (s.week, s.position)], [(1, 1), (1, 2)]);
      expect(slots.first.workout.title, 'App Workout $run');

      expect(await member.workouts.loadMyProgram(), isNull);
      await member.workouts.startProgram(program);
      expect((await member.workouts.loadMyProgram())!.done, 0);
      final before = await member.workouts.loadProgress();
      // Sent twice, as after a lost reply. It must count once.
      final logId = newId();
      await member.workouts.logWorkout(workout, logId: logId);
      await member.workouts.logWorkout(workout, logId: logId);

      final mine = (await member.workouts.loadMyProgram())!;
      expect((mine.done, mine.total, mine.nextWeek, mine.finished), (1, 2, 1, false));
      final after = await member.workouts.loadProgress();
      expect(after.totalWorkouts, before.totalWorkouts + 1);
      expect(after.currentStreak, 1);
      expect((await member.workouts.loadHistory()).first.title, 'App Workout $run');

      await member.workouts.stopProgram();
      expect(await member.workouts.loadMyProgram(), isNull);
    });
  });

  group('member data', () {
    test('a member reports a wrong visit once', () async {
      expect((await showCode(member)).result, 'admitted');
      final visits = (await member.auth.myData())['visits'] as List;
      final id = (visits.first as Map)['id'] as String;
      await member.auth.reportRecord(kind: 'visit', recordId: id, note: 'I was not there.');
      expect((await member.auth.myReports()).single['status'], 'open');
      await expectLater(
        member.auth.reportRecord(kind: 'visit', recordId: id, note: 'Again.'),
        throwsA(isA<ReportException>()
            .having((e) => e.problem, 'problem', ReportProblem.alreadyReported)),
      );
      // Someone else's visit cannot be reported.
      await expectLater(
        visitor.auth.reportRecord(kind: 'visit', recordId: id, note: 'Not mine.'),
        throwsA(isA<ReportException>().having((e) => e.problem, 'problem', ReportProblem.failed)),
      );
    });

    test('asking for deletion can be undone', () async {
      await visitor.auth.requestAccountDeletion();
      expect((await visitor.auth.loadOwnProfile())!['deletion_requested_at'], isNotNull);
      await visitor.auth.cancelAccountDeletion();
      expect((await visitor.auth.loadOwnProfile())!['deletion_requested_at'], isNull);
    });

    test('signing out ends access', () async {
      final phone = Person(server.phone());
      await phone.auth.signIn(email: 'app-member-$run@example.test', password: password);
      expect(await phone.auth.loadOwnProfile(), isNotNull);
      await phone.auth.signOut();
      expect(await phone.auth.loadOwnProfile(), isNull);
      await expectLater(phone.checkIn.issueCode(), throwsA(isA<PostgrestException>()));
    });
  });
}

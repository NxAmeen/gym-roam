import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../checkin/checkin_service.dart';
import '../checkin/member_code_screen.dart';
import '../checkin/offline_desk.dart';
import '../checkin/staff_checkin_screen.dart';
import '../format.dart';
import '../membership/membership_screen.dart';
import '../membership/membership_service.dart';
import '../theme.dart';
import '../workouts/program_card.dart';
import '../workouts/program_screen.dart';
import '../workouts/workout_detail_screen.dart';
import '../workouts/workout_service.dart';

/// Longer tracks than this are too thin to read, so they are left out.
const _longestTrack = 12;

String _weeks(int count) => count == 1 ? '1 week' : '$count weeks';

/// The first tab: the streak, this week, check-in and the membership.
class HomeTab extends StatefulWidget {
  const HomeTab({
    super.key,
    required this.authService,
    required this.checkInService,
    required this.membershipService,
    required this.workoutService,
  });

  final AuthService authService;
  final CheckInService checkInService;
  final MembershipService membershipService;
  final WorkoutService workoutService;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  late Future<Map<String, dynamic>?> _profile = widget.authService
      .loadOwnProfile();

  // A failure only hides the streak and this week's counts.
  late Future<Progress?> _progress = _loadProgress();

  // A failure only hides the membership line.
  late Future<Membership?> _membership = _loadMembership();

  // A failure only hides the program card.
  late Future<MyProgram?> _myProgram = _loadMyProgram();

  // A failure here only hides the staff button; the member can still check in.
  // Without a connection, the gyms remembered from last time are used.
  late final _desk = OfflineDesk(widget.checkInService);
  late final Future<List<StaffLocation>> _staffLocations = _desk
      .staffLocations()
      .catchError((Object _) => const <StaffLocation>[]);

  /// Visits saved at the desk without a connection and not sent yet.
  int _unsent = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _sendSaved);
    _sendSaved();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Sends visits the desk saved, when the app opens or comes back to the
  /// front. A visit sent more than 24 hours late is not paid, so it must not
  /// depend on someone opening the desk screen again.
  Future<void> _sendSaved() async {
    try {
      if (await _desk.pendingCount() > 0) await _desk.send();
      final unsent = await _desk.pendingCount();
      if (mounted) setState(() => _unsent = unsent);
    } catch (_) {
      // Tried again next time. The desk screen shows any problem.
    }
  }

  Future<Progress?> _loadProgress() => widget.workoutService
      .loadProgress()
      .then<Progress?>((progress) => progress)
      .catchError((Object _) => null);

  Future<Membership?> _loadMembership() => widget.membershipService
      .load()
      .then<Membership?>((membership) => membership)
      .catchError((Object _) => null);

  Future<MyProgram?> _loadMyProgram() =>
      widget.workoutService.loadMyProgram().catchError((Object _) => null);

  /// A visit may have been recorded or the membership changed meanwhile.
  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (!mounted) return;
    setState(() {
      _progress = _loadProgress();
      _membership = _loadMembership();
      _myProgram = _loadMyProgram();
    });
    await _sendSaved();
  }

  /// One tap to the workout to do now. A finished or paused program, or a
  /// next workout that is no longer listed, opens the program page instead.
  Future<void> _openProgram(MyProgram current) async {
    final nextId = current.nextWorkoutId;
    Workout? next;
    if (!current.finished && current.available && nextId != null) {
      try {
        final workouts = await widget.workoutService.loadWorkouts();
        for (final workout in workouts) {
          if (workout.id == nextId) next = workout;
        }
      } catch (_) {
        // The program page still works; it loads what it needs.
      }
    }
    if (!mounted) return;
    await _open(
      next != null
          ? WorkoutDetailScreen(workoutService: widget.workoutService, workout: next)
          : ProgramScreen(
              workoutService: widget.workoutService,
              program: current.program,
              current: current,
            ),
    );
  }

  Widget _programCard() {
    return FutureBuilder<MyProgram?>(
      future: _myProgram,
      builder: (context, programSnapshot) {
        final current = programSnapshot.data;
        if (current == null) return const SizedBox.shrink();
        return FutureBuilder<Membership?>(
          future: _membership,
          builder: (context, membershipSnapshot) {
            // After a membership ends the workouts cannot be opened, so the
            // card only shows the progress kept.
            final member = membershipSnapshot.data?.isMember ?? false;
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: ProgramCard(
                current: current,
                onTap: member ? () => _openProgram(current) : null,
                finishedText: 'Finished. Choose another program in Workouts.',
              ),
            );
          },
        );
      },
    );
  }

  void _reloadProfile() {
    setState(() {
      _profile = widget.authService.loadOwnProfile();
    });
  }

  Future<void> _keepAccount() async {
    try {
      await widget.authService.cancelAccountDeletion();
      if (mounted) _reloadProfile();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not cancel. Try again.')),
      );
      return;
    }
    // Asking for deletion switched renewal off. Keeping the account does not
    // switch it back on, so say where to do that.
    final membership = await _loadMembership();
    if (!mounted || membership?.billing?.renewalOff != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Renewal is still off. Turn it back on in Manage or cancel.'),
      ),
    );
  }

  /// Shown only to gym staff.
  Widget _staffButton() {
    return FutureBuilder<List<StaffLocation>>(
      future: _staffLocations,
      builder: (context, staff) {
        final locations = staff.data ?? const <StaffLocation>[];
        if (locations.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.night,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () => _open(
                  StaffCheckInScreen(
                    checkInService: widget.checkInService,
                    locations: locations,
              ),
            ),
            label: const Text('Verify a member'),
              ),
              if (_unsent > 0) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.tangerine),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_unsent == 1 ? '1 visit' : '$_unsent visits'} not sent yet. '
                        'Connect to the internet today, or the gym is not paid for '
                        '${_unsent == 1 ? 'it' : 'them'}.',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// The notice shown while deletion is pending, or null if none is.
  Widget? _deletionNotice(Map<String, dynamic> profile) {
    final requested = DateTime.tryParse(
      (profile['deletion_requested_at'] as String?) ?? '',
    );
    if (requested == null) return null;
    final due = requested.add(const Duration(days: 10));
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Your account will be deleted on '
              '${formatDate(due)}.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _keepAccount,
              child: const Text('Keep my account'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(Map<String, dynamic> profile) {
    final name = (profile['full_name'] as String?)?.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.cobalt,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _staffButton(),
          ?_deletionNotice(profile),
          Text(
            (name == null || name.isEmpty) ? 'Welcome' : 'Hi $name',
            style: const TextStyle(color: Colors.white, fontSize: 18),
          ),
          FutureBuilder<Progress?>(
            future: _progress,
            builder: (context, snapshot) {
              final progress = snapshot.data;
              if (progress == null) return const SizedBox.shrink();
              return _streak(progress);
            },
          ),
        ],
      ),
    );
  }

  Widget _streak(Progress progress) {
    const headline = TextStyle(
      fontFamily: condensedFont,
      fontWeight: FontWeight.w700,
      fontSize: 30,
      height: 1.05,
      color: Colors.white,
    );
    const note = TextStyle(color: Colors.white, fontSize: 15);
    final current = progress.currentStreak;
    final longest = progress.longestStreak;

    if (current == 0) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Train this week to start a streak', style: headline),
            if (longest > 0) ...[
              const SizedBox(height: 8),
              Text('Your best is ${_weeks(longest)}.', style: note),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text('$current', style: headline.copyWith(fontSize: 120, height: 1)),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                current == 1 ? 'week\nin a row' : 'weeks\nin a row',
                style: headline,
              ),
            ),
          ],
        ),
        // One step past the best, so there is always something to fill.
        const SizedBox(height: 8),
        if (longest < _longestTrack) ...[
          StreakTrack(filled: current, total: longest + 1),
          const SizedBox(height: 12),
        ],
        Text(
          current >= longest
              ? 'This is your best run yet.'
              : 'Your best is ${_weeks(longest)}. '
                  '${longest + 1 - current} more to beat it.',
          style: note,
        ),
      ],
    );
  }

  Widget _weekCounts() {
    return FutureBuilder<Progress?>(
      future: _progress,
      builder: (context, snapshot) {
        final progress = snapshot.data;
        if (progress == null) return const SizedBox.shrink();
        final workouts = progress.weekWorkouts;
        final visits = progress.weekVisits;
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _count(
                  workouts,
                  workouts == 1 ? 'workout this week' : 'workouts this week',
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsetsDirectional.only(start: 20),
                  decoration: const BoxDecoration(
                    border: BorderDirectional(
                      start: BorderSide(color: AppColors.line),
                    ),
                  ),
                  child: _count(
                    visits,
                    visits == 1 ? 'gym visit this week' : 'gym visits this week',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _count(int value, String label) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: const TextStyle(
              fontFamily: condensedFont,
              fontWeight: FontWeight.w700,
              fontSize: 48,
              height: 1.1,
            ),
          ),
          Text(label, style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }

  Widget _checkInCard() {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: AppColors.tangerine,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _open(
              MemberCodeScreen(
                checkInService: widget.checkInService,
                authService: widget.authService,
                membershipService: widget.membershipService,
              ),
            ),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Check in',
                          style: TextStyle(
                            fontFamily: condensedFont,
                            fontWeight: FontWeight.w700,
                            fontSize: 34,
                            color: AppColors.night,
                          ),
                        ),
                        Text(
                          'Show your code at the desk',
                          style: TextStyle(color: AppColors.night),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  Icon(Icons.qr_code_2, size: 48, color: AppColors.night),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _membershipLine() {
    return FutureBuilder<Membership?>(
      future: _membership,
      builder: (context, snapshot) {
        final membership = snapshot.data;
        if (membership == null) return const SizedBox.shrink();
        final validUntil = membership.validUntil;
        final planName = membership.planName;
        final active = membership.isMember && validUntil != null;
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: InkWell(
            onTap: () => _open(
              MembershipScreen(membershipService: widget.membershipService),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (active && planName != null)
                            TextSpan(
                              text: '$planName. ',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          TextSpan(
                            text: active
                                ? 'Active until ${formatDate(validUntil)}.'
                                : 'No active membership',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Without a profile there is little to show, but staff must still reach the
  /// desk screen, also without a connection.
  Widget _noProfile(String message) {
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _staffButton(),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _profile,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) return _noProfile('Could not load your profile.');
        final profile = snapshot.data;
        if (profile == null) return _noProfile('No profile yet.');
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Column(
            children: [
              // Keeps the area behind the status bar blue while scrolling.
              Container(
                height: MediaQuery.paddingOf(context).top,
                color: AppColors.cobalt,
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _hero(profile),
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _weekCounts(),
                            _checkInCard(),
                            _programCard(),
                            _membershipLine(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A row of slanted steps: the weeks done, then the weeks left to beat the best.
/// The text beside it says the same, so screen readers skip it.
class StreakTrack extends StatelessWidget {
  const StreakTrack({super.key, required this.filled, required this.total});

  final int filled;
  final int total;

  @override
  Widget build(BuildContext context) {
    // The steps lean forward in the reading direction, so they mirror for Arabic.
    final lean = Directionality.of(context) == TextDirection.rtl ? 0.35 : -0.35;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var step = 0; step < total; step++)
            Expanded(
              child: Container(
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                transform: Matrix4.skewX(lean),
                color: step < filled ? AppColors.tangerine : Colors.white24,
              ),
            ),
        ],
      ),
    );
  }
}

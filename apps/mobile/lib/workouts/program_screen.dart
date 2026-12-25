import 'package:material_ui/material_ui.dart';

import '../load_failed.dart';
import '../theme.dart';
import 'workout_detail_screen.dart';
import 'workout_service.dart';

/// One program: its weeks and workouts, and the button to start or stop it.
/// Pops with true when the person started or stopped it.
class ProgramScreen extends StatefulWidget {
  const ProgramScreen({
    super.key,
    required this.workoutService,
    required this.program,
    this.current,
  });

  final WorkoutService workoutService;
  final Program program;

  /// The program the person follows now, if any.
  final MyProgram? current;

  @override
  State<ProgramScreen> createState() => _ProgramScreenState();
}

class _ProgramScreenState extends State<ProgramScreen> {
  late Future<List<ProgramSlot>> _slots = _load();

  Future<List<ProgramSlot>> _load() =>
      widget.workoutService.loadProgramWorkouts(widget.program.id);

  bool _busy = false;

  bool get _isCurrent => widget.current?.programId == widget.program.id;

  Future<void> _change(Future<void> Function() action, String failure) async {
    // Set before waiting, so a second tap cannot send it twice.
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure)));
      setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final current = widget.current;
    if (current != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Start ${widget.program.title} instead?'),
          content: Text('You will stop following ${current.title}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Start'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await _change(
      () => widget.workoutService.startProgram(widget.program.id),
      'Could not start the program. Try again.',
    );
  }

  void _openWorkout(Workout workout) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WorkoutDetailScreen(workoutService: widget.workoutService, workout: workout),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    return Scaffold(
      appBar: AppBar(title: Text(program.title)),
      body: FutureBuilder<List<ProgramSlot>>(
        future: _slots,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final slots = snapshot.data;
          if (slots == null) {
            return LoadFailed(
              'Could not load this program.',
              onRetry: () => setState(() {
                _slots = _load();
              }),
            );
          }
          final weeks = {for (final slot in slots) slot.week}.toList()..sort();
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                child: Text(
                  '${program.level}, ${weekWord(program.weeks)}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
              for (final week in weeks) ...[
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 4),
                  child: Text(
                    'Week $week',
                    style: const TextStyle(
                      fontFamily: condensedFont,
                      fontWeight: FontWeight.w700,
                      fontSize: 22,
                    ),
                  ),
                ),
                for (final slot in slots.where((slot) => slot.week == week))
                  ListTile(
                    title: Text(slot.workout.title),
                    subtitle: Text(
                      '${slot.workout.category}, ${slot.workout.durationMin} min',
                    ),
                    onTap: () => _openWorkout(slot.workout),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.all(16),
                child: _isCurrent
                    ? OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _change(
                                  widget.workoutService.stopProgram,
                                  'Could not stop the program. Try again.',
                                ),
                        child: const Text('Stop this program'),
                      )
                    : FilledButton(
                        onPressed: _busy ? null : _start,
                        child: Text(
                          widget.current == null ? 'Start program' : 'Start this instead',
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String weekWord(int weeks) => '$weeks ${weeks == 1 ? 'week' : 'weeks'}';

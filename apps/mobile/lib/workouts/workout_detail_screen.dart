import 'package:material_ui/material_ui.dart';

import '../load_failed.dart';
import '../new_id.dart';
import 'workout_service.dart';

/// One workout: its exercises and the button to record it.
class WorkoutDetailScreen extends StatefulWidget {
  const WorkoutDetailScreen({
    super.key,
    required this.workoutService,
    required this.workout,
  });

  final WorkoutService workoutService;
  final Workout workout;

  @override
  State<WorkoutDetailScreen> createState() => _WorkoutDetailScreenState();
}

class _WorkoutDetailScreenState extends State<WorkoutDetailScreen> {
  late Future<List<Exercise>> _exercises = _load();

  Future<List<Exercise>> _load() => widget.workoutService.loadExercises(widget.workout.id);

  /// The same for every try on this screen, so a lost reply is not logged twice.
  final _logId = newId();

  bool _saving = false;
  bool _saved = false;

  Future<void> _markDone() async {
    // Set before waiting, so a second tap cannot log it twice.
    setState(() => _saving = true);
    try {
      await widget.workoutService.logWorkout(widget.workout.id, logId: _logId);
      if (mounted) setState(() => _saved = true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.workout.title)),
      body: FutureBuilder<List<Exercise>>(
        future: _exercises,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final exercises = snapshot.data;
          if (exercises == null) {
            return LoadFailed(
              'Could not load this workout.',
              onRetry: () => setState(() {
                _exercises = _load();
              }),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'This is general information, not medical advice. Check '
                    'with a doctor before you start, and stop if you feel unwell.',
                  ),
                ),
              ),
              for (final exercise in exercises)
                ListTile(
                  title: Text(exercise.name),
                  subtitle: Text(
                    '${exercise.sets} ${exercise.sets == 1 ? 'set' : 'sets'} '
                    'of ${exercise.reps}',
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || _saved ? null : _markDone,
                child: Text(_saved ? 'Saved to your history' : 'Mark as done'),
              ),
            ],
          );
        },
      ),
    );
  }
}

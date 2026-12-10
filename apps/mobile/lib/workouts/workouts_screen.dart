import 'package:material_ui/material_ui.dart';

import 'history_screen.dart';
import 'workout_detail_screen.dart';
import 'workout_service.dart';

/// The workouts on offer to members.
class WorkoutsScreen extends StatefulWidget {
  const WorkoutsScreen({super.key, required this.workoutService});

  final WorkoutService workoutService;

  @override
  State<WorkoutsScreen> createState() => _WorkoutsScreenState();
}

class _WorkoutsScreenState extends State<WorkoutsScreen> {
  late final Future<(bool, List<Workout>)> _data = _load();

  Future<(bool, List<Workout>)> _load() async {
    final member = await widget.workoutService.isMember();
    if (!member) return (false, const <Workout>[]);
    return (true, await widget.workoutService.loadWorkouts());
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workouts'),
        actions: [
          // Open to everyone: history stays readable after a membership ends.
          TextButton(
            onPressed: () => _open(
              HistoryScreen(workoutService: widget.workoutService),
            ),
            child: const Text('History'),
          ),
        ],
      ),
      body: FutureBuilder<(bool, List<Workout>)>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null) {
            return const Center(child: Text('Could not load workouts.'));
          }
          final (member, workouts) = data;
          if (!member) {
            return const Center(child: Text('Workouts come with a membership.'));
          }
          if (workouts.isEmpty) {
            return const Center(child: Text('No workouts yet.'));
          }
          return ListView(
            children: [
              for (final workout in workouts)
                ListTile(
                  title: Text(workout.title),
                  subtitle: Text(
                    '${workout.category}, ${workout.level}, '
                    '${workout.durationMin} min',
                  ),
                  onTap: () => _open(
                    WorkoutDetailScreen(
                      workoutService: widget.workoutService,
                      workout: workout,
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

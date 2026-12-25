import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../load_failed.dart';
import 'workout_service.dart';

/// What the person has marked as done, newest first.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.workoutService});

  final WorkoutService workoutService;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<WorkoutRecord>> _history = widget.workoutService.loadHistory();

  // A failure only hides the figures; the list still shows.
  late Future<Progress?> _progress = _loadProgress();

  Future<Progress?> _loadProgress() => widget.workoutService
      .loadProgress()
      .then<Progress?>((progress) => progress)
      .catchError((Object _) => null);

  static String _count(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  Widget _figures() {
    return FutureBuilder<Progress?>(
      future: _progress,
      builder: (context, snapshot) {
        final p = snapshot.data;
        if (p == null) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.all(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This week: ${_count(p.weekWorkouts, 'workout', 'workouts')}, '
                  '${_count(p.weekVisits, 'gym visit', 'gym visits')}',
                ),
                const SizedBox(height: 8),
                Text(
                  'Streak: ${_count(p.currentStreak, 'week', 'weeks')}. '
                  'Longest: ${_count(p.longestStreak, 'week', 'weeks')}',
                ),
                const SizedBox(height: 8),
                Text(
                  'All time: ${_count(p.totalWorkouts, 'workout', 'workouts')} '
                  '(${p.totalMinutes} min), '
                  '${_count(p.totalVisits, 'gym visit', 'gym visits')}',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: FutureBuilder<List<WorkoutRecord>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final history = snapshot.data;
          if (history == null) {
            return LoadFailed(
              'Could not load your history.',
              onRetry: () => setState(() {
                _history = widget.workoutService.loadHistory();
                _progress = _loadProgress();
              }),
            );
          }
          return ListView(
            children: [
              _figures(),
              if (history.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: Text('Nothing logged yet.')),
                ),
              for (final record in history)
                ListTile(
                  title: Text(record.title),
                  subtitle: Text(
                    '${isolateLtr(formatDate(record.completedAt))}, '
                    '${record.durationMin} min',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

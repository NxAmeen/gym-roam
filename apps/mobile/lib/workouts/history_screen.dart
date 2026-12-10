import 'package:material_ui/material_ui.dart';

import '../format.dart';
import 'workout_service.dart';

/// What the person has marked as done, newest first.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.workoutService});

  final WorkoutService workoutService;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final Future<List<WorkoutRecord>> _history = widget.workoutService
      .loadHistory();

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
            return const Center(child: Text('Could not load your history.'));
          }
          if (history.isEmpty) {
            return const Center(child: Text('Nothing logged yet.'));
          }
          return ListView(
            children: [
              for (final record in history)
                ListTile(
                  title: Text(record.title),
                  subtitle: Text(
                    '${formatDate(record.completedAt)}, '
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

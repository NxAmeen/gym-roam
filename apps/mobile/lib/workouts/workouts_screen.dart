import 'package:material_ui/material_ui.dart';

import '../load_failed.dart';
import '../theme.dart';
import 'history_screen.dart';
import 'program_card.dart';
import 'program_screen.dart';
import 'workout_detail_screen.dart';
import 'workout_service.dart';

typedef _Data = ({
  bool member,
  MyProgram? current,
  List<Program> programs,
  List<Workout> workouts,
});

/// The programs and workouts on offer to members, and the program the person
/// is following.
class WorkoutsScreen extends StatefulWidget {
  const WorkoutsScreen({super.key, required this.workoutService});

  final WorkoutService workoutService;

  @override
  State<WorkoutsScreen> createState() => _WorkoutsScreenState();
}

class _WorkoutsScreenState extends State<WorkoutsScreen> {
  late Future<_Data> _data = _load();

  Future<_Data> _load() async {
    final service = widget.workoutService;
    final member = await service.isMember();
    // Progress stays readable after a membership ends.
    final current = await service.loadMyProgram();
    if (!member) {
      return (member: false, current: current, programs: const <Program>[], workouts: const <Workout>[]);
    }
    final programs = await service.loadPrograms();
    final workouts = await service.loadWorkouts();
    return (member: true, current: current, programs: programs, workouts: workouts);
  }

  // Whatever happened on the next screen (a logged workout, a start or stop)
  // shows when the person comes back.
  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<Object?>(builder: (_) => screen));
    if (!mounted) return;
    setState(() {
      _data = _load();
    });
  }

  void _openProgram(Program program, MyProgram? current) => _open(
        ProgramScreen(workoutService: widget.workoutService, program: program, current: current),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workouts'),
        actions: [
          // Open to everyone: history stays readable after a membership ends.
          TextButton(
            onPressed: () => _open(HistoryScreen(workoutService: widget.workoutService)),
            child: const Text('History'),
          ),
        ],
      ),
      body: FutureBuilder<_Data>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null) {
            return LoadFailed(
              'Could not load workouts.',
              onRetry: () => setState(() {
                _data = _load();
              }),
            );
          }
          final current = data.current;
          final card = current == null
              ? null
              : ProgramCard(
                  current: current,
                  onTap: data.member ? () => _openProgram(current.program, current) : null,
                );
          if (!data.member) {
            const message = Text('Workouts come with a membership.');
            if (card == null) return const Center(child: message);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [card, const SizedBox(height: 24), const Center(child: message)],
            );
          }
          if (card == null && data.programs.isEmpty && data.workouts.isEmpty) {
            return const Center(child: Text('No workouts yet.'));
          }
          return ListView(
            children: [
              if (card != null) Padding(padding: const EdgeInsets.all(16), child: card),
              if (data.programs.isNotEmpty) ...[
                const _Heading('Programs'),
                for (final program in data.programs)
                  ListTile(
                    title: Text(program.title),
                    subtitle: Text('${program.level}, ${weekWord(program.weeks)}'),
                    trailing: current?.programId == program.id
                        ? const Text('Following', style: TextStyle(color: AppColors.cobalt))
                        : null,
                    onTap: () => _openProgram(program, current),
                  ),
              ],
              if (data.workouts.isNotEmpty) ...[
                if (data.programs.isNotEmpty) const _Heading('All workouts'),
                for (final workout in data.workouts)
                  ListTile(
                    title: Text(workout.title),
                    subtitle: Text(
                      '${workout.category}, ${workout.level}, '
                      '${workout.durationMin} min',
                    ),
                    onTap: () => _open(
                      WorkoutDetailScreen(workoutService: widget.workoutService, workout: workout),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
      child: Text(
        text,
        style: const TextStyle(fontFamily: condensedFont, fontWeight: FontWeight.w700, fontSize: 22),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'history_screen.dart';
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
            return const Center(child: Text('Could not load workouts.'));
          }
          final current = data.current;
          final card = current == null
              ? null
              : _ProgramCard(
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

/// The program the person follows: what is next and how far they have got.
class _ProgramCard extends StatelessWidget {
  const _ProgramCard({required this.current, this.onTap});

  final MyProgram current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String status;
    if (current.finished) {
      status = 'Finished. Choose another program below.';
    } else if (!current.available) {
      status = 'This program is not available right now.';
    } else {
      status = 'Week ${current.nextWeek}, next: ${current.nextTitle}';
    }
    const onCard = Colors.white;
    return Material(
      color: AppColors.cobalt,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your program', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 4),
              Text(
                current.title,
                style: const TextStyle(
                  fontFamily: condensedFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 28,
                  color: onCard,
                ),
              ),
              const SizedBox(height: 8),
              Text(status, style: const TextStyle(color: onCard, fontSize: 16)),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: current.total == 0 ? 0 : current.done / current.total,
                  minHeight: 8,
                  color: AppColors.tangerine,
                  backgroundColor: Colors.white24,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${current.done} of ${current.total} done',
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

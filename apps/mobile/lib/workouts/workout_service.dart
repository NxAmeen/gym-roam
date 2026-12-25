import 'package:supabase_flutter/supabase_flutter.dart';

import '../paging.dart';

class Workout {
  const Workout({
    required this.id,
    required this.title,
    required this.level,
    required this.durationMin,
    required this.category,
  });

  final String id;
  final String title;
  final String level;
  final int durationMin;
  final String category;
}

class Exercise {
  const Exercise({required this.name, required this.sets, required this.reps});

  final String name;
  final int sets;
  final String reps;
}

/// One workout the person marked as done.
class WorkoutRecord {
  const WorkoutRecord({
    required this.title,
    required this.completedAt,
    required this.durationMin,
  });

  final String title;
  final DateTime completedAt;
  final int durationMin;
}

/// Weeks in a row with a workout or a gym visit, and totals. Worked out by
/// the server, which only answers about the person signed in.
class Progress {
  const Progress({
    required this.currentStreak,
    required this.longestStreak,
    required this.weekWorkouts,
    required this.weekVisits,
    required this.totalWorkouts,
    required this.totalMinutes,
    required this.totalVisits,
  });

  static const none = Progress(
    currentStreak: 0,
    longestStreak: 0,
    weekWorkouts: 0,
    weekVisits: 0,
    totalWorkouts: 0,
    totalMinutes: 0,
    totalVisits: 0,
  );

  final int currentStreak;
  final int longestStreak;
  final int weekWorkouts;
  final int weekVisits;
  final int totalWorkouts;
  final int totalMinutes;
  final int totalVisits;
}

/// A multi-week plan made of workouts.
class Program {
  const Program({
    required this.id,
    required this.title,
    required this.level,
    required this.weeks,
  });

  final String id;
  final String title;
  final String level;
  final int weeks;
}

/// One workout in a program: which week, and its place in that week.
class ProgramSlot {
  const ProgramSlot({required this.week, required this.position, required this.workout});

  final int week;
  final int position;
  final Workout workout;
}

/// The program the person is following and how far they have got. Worked out
/// by the server from their workout log.
class MyProgram {
  const MyProgram({
    required this.programId,
    required this.title,
    required this.level,
    required this.weeks,
    required this.done,
    required this.total,
    this.nextWeek,
    this.nextWorkoutId,
    this.nextTitle,
    required this.available,
  });

  final String programId;
  final String title;
  final String level;
  final int weeks;
  final int done;
  final int total;

  /// Null when every workout is done.
  final int? nextWeek;
  final String? nextWorkoutId;
  final String? nextTitle;

  /// False while the program is not approved or waits on a workout.
  final bool available;

  bool get finished => nextWeek == null;

  Program get program => Program(id: programId, title: title, level: level, weeks: weeks);
}

abstract class WorkoutService {
  Future<bool> isMember();
  Future<List<Workout>> loadWorkouts();
  Future<List<Exercise>> loadExercises(String workoutId);
  /// Records a finished workout. Sending the same [logId] again, after a reply
  /// was lost, does not count it twice.
  Future<void> logWorkout(String workoutId, {required String logId});
  Future<List<WorkoutRecord>> loadHistory();
  Future<Progress> loadProgress();
  Future<List<Program>> loadPrograms();
  Future<List<ProgramSlot>> loadProgramWorkouts(String programId);
  Future<MyProgram?> loadMyProgram();
  Future<void> startProgram(String programId);
  Future<void> stopProgram();
}

class SupabaseWorkoutService implements WorkoutService {
  SupabaseWorkoutService(this._client);

  final SupabaseClient _client;

  @override
  Future<bool> isMember() => _client.rpc<bool>('i_have_membership');

  @override
  Future<List<Workout>> loadWorkouts() async {
    // Row-level security returns approved workouts, and only to members.
    final rows = await _client
        .from('workouts')
        .select('id, title, level, duration_min, category')
        .order('title', ascending: true);
    return [
      for (final row in rows)
        Workout(
          id: row['id'] as String,
          title: row['title'] as String,
          level: row['level'] as String,
          durationMin: row['duration_min'] as int,
          category: row['category'] as String,
        ),
    ];
  }

  @override
  Future<List<Exercise>> loadExercises(String workoutId) async {
    final rows = await _client
        .from('workout_exercises')
        .select('name, sets, reps')
        .eq('workout_id', workoutId)
        .order('position', ascending: true);
    return [
      for (final row in rows)
        Exercise(
          name: row['name'] as String,
          sets: row['sets'] as int,
          reps: row['reps'] as String,
        ),
    ];
  }

  @override
  Future<void> logWorkout(String workoutId, {required String logId}) => _client.rpc<void>(
        'log_workout',
        params: {'p_workout': workoutId, 'p_log_id': logId},
      );

  @override
  Future<List<WorkoutRecord>> loadHistory() async {
    final rows = await loadAllRows(
      (from, to) async =>
          await _client.rpc<dynamic>('my_workout_history').range(from, to) as List<dynamic>,
    );
    return [
      for (final row in rows)
        WorkoutRecord(
          title: row['title'] as String,
          completedAt: DateTime.parse(row['completed_at'] as String),
          durationMin: row['duration_min'] as int,
        ),
    ];
  }

  @override
  Future<List<Program>> loadPrograms() async {
    // Row-level security returns approved, ready programs, and only to members.
    final rows = await _client
        .from('programs')
        .select('id, title, level, weeks')
        .order('title', ascending: true);
    return [
      for (final row in rows)
        Program(
          id: row['id'] as String,
          title: row['title'] as String,
          level: row['level'] as String,
          weeks: row['weeks'] as int,
        ),
    ];
  }

  @override
  Future<List<ProgramSlot>> loadProgramWorkouts(String programId) async {
    final rows = await _client
        .from('program_workouts')
        .select('week, position, workouts(id, title, level, duration_min, category)')
        .eq('program_id', programId)
        .order('week', ascending: true)
        .order('position', ascending: true);
    return [
      for (final row in rows)
        ProgramSlot(
          week: row['week'] as int,
          position: row['position'] as int,
          workout: _workoutFrom(row['workouts'] as Map<String, dynamic>),
        ),
    ];
  }

  static Workout _workoutFrom(Map<String, dynamic> row) => Workout(
        id: row['id'] as String,
        title: row['title'] as String,
        level: row['level'] as String,
        durationMin: row['duration_min'] as int,
        category: row['category'] as String,
      );

  @override
  Future<MyProgram?> loadMyProgram() async {
    final rows = await _client.rpc<List<dynamic>>('my_program');
    if (rows.isEmpty) return null;
    final row = rows.cast<Map<String, dynamic>>().single;
    return MyProgram(
      programId: row['program_id'] as String,
      title: row['title'] as String,
      level: row['level'] as String,
      weeks: row['weeks'] as int,
      done: row['done'] as int,
      total: row['total'] as int,
      nextWeek: row['next_week'] as int?,
      nextWorkoutId: row['next_workout_id'] as String?,
      nextTitle: row['next_title'] as String?,
      available: row['available'] as bool,
    );
  }

  @override
  Future<void> startProgram(String programId) =>
      _client.rpc<void>('start_program', params: {'p_program': programId});

  @override
  Future<void> stopProgram() => _client.rpc<void>('stop_program');

  @override
  Future<Progress> loadProgress() async {
    final rows = await _client.rpc<List<dynamic>>('my_progress');
    final row = rows.cast<Map<String, dynamic>>().single;
    return Progress(
      currentStreak: row['current_streak'] as int,
      longestStreak: row['longest_streak'] as int,
      weekWorkouts: row['week_workouts'] as int,
      weekVisits: row['week_visits'] as int,
      totalWorkouts: row['total_workouts'] as int,
      totalMinutes: row['total_minutes'] as int,
      totalVisits: row['total_visits'] as int,
    );
  }
}

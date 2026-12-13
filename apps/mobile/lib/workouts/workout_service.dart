import 'package:supabase_flutter/supabase_flutter.dart';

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

abstract class WorkoutService {
  Future<bool> isMember();
  Future<List<Workout>> loadWorkouts();
  Future<List<Exercise>> loadExercises(String workoutId);
  Future<void> logWorkout(String workoutId);
  Future<List<WorkoutRecord>> loadHistory();
  Future<Progress> loadProgress();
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
  Future<void> logWorkout(String workoutId) =>
      _client.rpc<void>('log_workout', params: {'p_workout': workoutId});

  @override
  Future<List<WorkoutRecord>> loadHistory() async {
    final rows = await _client.rpc<List<dynamic>>('my_workout_history');
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        WorkoutRecord(
          title: row['title'] as String,
          completedAt: DateTime.parse(row['completed_at'] as String),
          durationMin: row['duration_min'] as int,
        ),
    ];
  }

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

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The real services against a tiny server on this machine that, like the real
/// one, never gives more than 1,000 rows in one answer and does not say so.
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late int total;
  late int requests;

  setUp(() async {
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      final query = request.uri.queryParameters;
      final from = int.parse(query['offset'] ?? '0');
      final wanted = min(int.parse(query['limit'] ?? '1000'), 1000);
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode([
          for (var i = from; i < min(from + wanted, total); i++)
            {
              'name': 'Branch $i',
              'emirate': 'Dubai',
              'address': 'x',
              'title': 'Workout $i',
              'completed_at': '2026-01-01T00:00:00Z',
              'duration_min': 20,
            },
        ]));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  for (final (rows, expected) in [(3, 1), (1000, 2), (2300, 3)]) {
    test('all $rows gyms are listed, each once', () async {
      total = rows;
      final gyms = await SupabaseGymService(client).loadGyms(emirate: 'Dubai');
      expect({for (final gym in gyms) gym.name}, hasLength(rows));
      expect(gyms, hasLength(rows));
      expect(requests, expected);
    });
  }

  test('a long workout history is complete', () async {
    total = 1200;
    final history = await SupabaseWorkoutService(client).loadHistory();
    expect({for (final record in history) record.title}, hasLength(1200));
  });
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../paging.dart';

/// A gym location a member can visit.
class Gym {
  const Gym({required this.name, required this.emirate, required this.address});

  final String name;
  final String emirate;
  final String address;
}

abstract class GymService {
  /// Listed gym locations sorted by name, optionally for one Emirate.
  Future<List<Gym>> loadGyms({String? emirate});
}

class SupabaseGymService implements GymService {
  SupabaseGymService(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Gym>> loadGyms({String? emirate}) async {
    // Name the columns: members are not allowed to read all of them.
    // Row-level security already limits rows to listed locations.
    final rows = await loadAllRows((from, to) {
      var query = _client.from('gym_locations').select('name, emirate, address');
      if (emirate != null) query = query.eq('emirate', emirate);
      // The id settles the order of branches with the same name.
      return query
          .order('name', ascending: true)
          .order('id', ascending: true)
          .range(from, to);
    });
    return [
      for (final row in rows)
        Gym(
          name: row['name'] as String,
          emirate: row['emirate'] as String,
          address: row['address'] as String,
        ),
    ];
  }
}

import 'package:material_ui/material_ui.dart';

import '../emirates.dart';
import 'gym_service.dart';

const _allEmirates = 'All Emirates';

/// Lists participating gyms, with an Emirate filter.
class GymsScreen extends StatefulWidget {
  const GymsScreen({super.key, required this.gymService});

  final GymService gymService;

  @override
  State<GymsScreen> createState() => _GymsScreenState();
}

class _GymsScreenState extends State<GymsScreen> {
  String _choice = _allEmirates;
  late Future<List<Gym>> _gyms = _load();

  Future<List<Gym>> _load() => widget.gymService.loadGyms(
        emirate: _choice == _allEmirates ? null : _choice,
      );

  void _reload() {
    setState(() {
      _gyms = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gyms')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: DropdownButtonFormField<String>(
              initialValue: _choice,
              decoration: const InputDecoration(labelText: 'Emirate'),
              items: [
                for (final option in [_allEmirates, ...emirates])
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) {
                _choice = value ?? _allEmirates;
                _reload();
              },
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Gym>>(
              future: _gyms,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Could not load gyms.'),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _reload, child: const Text('Try again')),
                      ],
                    ),
                  );
                }
                final gyms = snapshot.data ?? const <Gym>[];
                if (gyms.isEmpty) {
                  return const Center(child: Text('No gyms here yet.'));
                }
                return ListView.builder(
                  itemCount: gyms.length,
                  itemBuilder: (context, index) {
                    final gym = gyms[index];
                    return ListTile(
                      title: Text(gym.name),
                      subtitle: Text('${gym.address}, ${gym.emirate}'),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../emirates.dart';
import '../theme.dart';
import 'gym_service.dart';

const _all = 'All';

/// Lists participating gyms, with an Emirate filter.
class GymsScreen extends StatefulWidget {
  const GymsScreen({super.key, required this.gymService});

  final GymService gymService;

  @override
  State<GymsScreen> createState() => _GymsScreenState();
}

class _GymsScreenState extends State<GymsScreen> {
  String _choice = _all;
  late Future<List<Gym>> _gyms = _load();

  Future<List<Gym>> _load() => widget.gymService.loadGyms(
        emirate: _choice == _all ? null : _choice,
      );

  void _reload() {
    setState(() {
      _gyms = _load();
    });
  }

  Widget _chip(String option) {
    final selected = option == _choice;
    return ChoiceChip(
      label: Text(option),
      selected: selected,
      showCheckmark: false,
      backgroundColor: Colors.white,
      selectedColor: AppColors.night,
      side: const BorderSide(color: AppColors.line),
      labelStyle: TextStyle(color: selected ? Colors.white : AppColors.night),
      onSelected: (_) {
        _choice = option;
        _reload();
      },
    );
  }

  Widget _message(Widget child) =>
      Padding(padding: const EdgeInsets.all(32), child: Center(child: child));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          const Text(
            'One pass, seven Emirates',
            style: TextStyle(
              fontFamily: condensedFont,
              fontWeight: FontWeight.w700,
              fontSize: 44,
              height: 1,
              color: AppColors.night,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [for (final option in [_all, ...emirates]) _chip(option)],
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Gym>>(
            future: _gyms,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return _message(const CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _message(
                  Column(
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
                return _message(const Text('No gyms here yet.'));
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      gyms.length == 1 ? '1 gym' : '${gyms.length} gyms',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                  for (final gym in gyms) _GymCard(gym: gym),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GymCard extends StatelessWidget {
  const _GymCard({required this.gym});

  final Gym gym;

  @override
  Widget build(BuildContext context) {
    final initial =
        gym.name.isEmpty ? '' : String.fromCharCode(gym.name.runes.first).toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          // Decoration only: a screen reader goes straight to the name.
          ExcludeSemantics(
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.cobalt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontFamily: condensedFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 30,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gym.name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${gym.address}, ${gym.emirate}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

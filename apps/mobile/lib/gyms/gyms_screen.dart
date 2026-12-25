import 'package:material_ui/material_ui.dart';

import '../emirates.dart';
import '../link_opener.dart';
import '../theme.dart';
import 'gym_service.dart';
import 'maps_link.dart';

const _all = 'All';

/// Lists participating gyms, with an Emirate filter.
class GymsScreen extends StatefulWidget {
  const GymsScreen({
    super.key,
    required this.gymService,
    this.linkOpener = const BrowserLinkOpener(),
  });

  final GymService gymService;

  /// Opens a gym on the map. Tests replace it so no browser is started.
  final LinkOpener linkOpener;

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

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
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
      ],
    );
  }

  /// What shows under the heading while there is no list of gyms.
  Widget? _status(AsyncSnapshot<List<Gym>> snapshot) {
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
    if (snapshot.data?.isEmpty ?? true) return _message(const Text('No gyms here yet.'));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<List<Gym>>(
        future: _gyms,
        builder: (context, snapshot) {
          final status = _status(snapshot);
          final gyms = status == null ? snapshot.data! : const <Gym>[];
          // Cards are built as they scroll into view: there can be thousands.
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            itemCount: 2 + gyms.length,
            itemBuilder: (context, index) {
              if (index == 0) return _header();
              if (index == 1) {
                return status ??
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        gyms.length == 1 ? '1 gym' : '${gyms.length} gyms',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    );
              }
              return _GymCard(gym: gyms[index - 2], linkOpener: widget.linkOpener);
            },
          );
        },
      ),
    );
  }
}

class _GymCard extends StatelessWidget {
  const _GymCard({required this.gym, required this.linkOpener});

  final Gym gym;
  final LinkOpener linkOpener;

  Future<void> _openMap(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await linkOpener.open(gymMapsLink(gym));
    } catch (_) {}
    if (!opened) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not open the map.')));
    }
  }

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
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: AlignmentDirectional.centerStart,
                  ),
                  onPressed: () => _openMap(context),
                  child: const Text('Open in Maps'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

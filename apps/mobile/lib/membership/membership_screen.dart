import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../theme.dart';
import 'membership_service.dart';

/// Shows whether the person is a member now, and the plan.
class MembershipScreen extends StatefulWidget {
  const MembershipScreen({super.key, required this.membershipService});

  final MembershipService membershipService;

  @override
  State<MembershipScreen> createState() => _MembershipScreenState();
}

class _MembershipScreenState extends State<MembershipScreen> {
  late final Future<Membership> _membership = widget.membershipService.load();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My membership')),
      body: FutureBuilder<Membership>(
        future: _membership,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final membership = snapshot.data;
          if (membership == null) {
            return const Center(child: Text('Could not load your membership.'));
          }
          return _details(context, membership);
        },
      ),
    );
  }

  Widget _details(BuildContext context, Membership membership) {
    if (!membership.isMember) return _join(context, membership);
    final validUntil = membership.validUntil;
    final price = membership.price;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          validUntil != null ? 'Active until ${formatDate(validUntil)}' : 'No active membership',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        if (membership.planName != null) Text(membership.planName!),
        if (price != null) Text(_priceText(membership.currency, price)),
        const SizedBox(height: 24),
        const Text('Payments are not open yet.'),
      ],
    );
  }

  /// The plan on offer, with Join switched off until payments open.
  Widget _join(BuildContext context, Membership membership) {
    final price = membership.price;
    const onHero = Colors.white;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.cobalt,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('No active membership', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              const Text(
                'One membership, every partner gym',
                style: TextStyle(
                  fontFamily: condensedFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 36,
                  height: 1.05,
                  color: onHero,
                ),
              ),
              if (price != null) ...[
                const SizedBox(height: 20),
                Text(
                  _priceText(membership.currency, price),
                  style: const TextStyle(
                    fontFamily: condensedFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 28,
                    color: onHero,
                  ),
                ),
              ],
              if (membership.planName != null)
                Text(membership.planName!, style: const TextStyle(color: Colors.white70)),
            ],
          ),
        ),
        const SizedBox(height: 24),
        for (final line in _included)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, end: 8, bottom: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.check_circle, color: AppColors.cobalt),
                const SizedBox(width: 12),
                Expanded(child: Text(line, style: const TextStyle(fontSize: 16))),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const FilledButton(onPressed: null, child: Text('Join')),
        const SizedBox(height: 12),
        const Text(
          'Payments are not open yet.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted),
        ),
      ],
    );
  }
}

const _included = [
  'Check in at any partner gym in all seven Emirates',
  'Show one code at the desk. No paper cards',
  'Workouts, history and weekly streaks',
];

String _priceText(String? currency, num price) =>
    '$currency '
    '${price == price.roundToDouble() ? price.toStringAsFixed(0) : price.toStringAsFixed(2)}'
    ' per month';

import 'package:material_ui/material_ui.dart';

import '../format.dart';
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
    final validUntil = membership.validUntil;
    final price = membership.price;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          membership.isMember && validUntil != null
              ? 'Active until ${formatDate(validUntil)}'
              : 'No active membership',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        if (membership.planName != null) Text(membership.planName!),
        if (price != null)
          Text(
            '${membership.currency} '
            '${price == price.roundToDouble() ? price.toStringAsFixed(0) : price.toStringAsFixed(2)}'
            ' per month',
          ),
        const SizedBox(height: 24),
        const Text('Payments are not open yet.'),
      ],
    );
  }
}

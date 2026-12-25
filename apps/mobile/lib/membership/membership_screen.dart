import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../load_failed.dart';
import '../link_opener.dart';
import '../theme.dart';
import 'membership_service.dart';

/// Shows whether the person is a member now, the plan, and their billing.
class MembershipScreen extends StatefulWidget {
  const MembershipScreen({
    super.key,
    required this.membershipService,
    this.linkOpener = const BrowserLinkOpener(),
  });

  final MembershipService membershipService;
  final LinkOpener linkOpener;

  @override
  State<MembershipScreen> createState() => _MembershipScreenState();
}

class _MembershipScreenState extends State<MembershipScreen> with WidgetsBindingObserver {
  late Future<Membership> _membership = widget.membershipService.load();

  /// True while a Stripe page is being prepared.
  bool _busy = false;

  /// Why the last Join or Manage tap did not open a page.
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Payment happens in the browser, so reload when the member comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    setState(() {
      _message = null;
      _membership = widget.membershipService.load();
    });
  }

  Future<void> _openPage(
    Future<Uri> Function() link, {
    required String failed,
    required String noBrowser,
    Map<String, String> refusals = const {},
  }) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      if (!await widget.linkOpener.open(await link())) message = noBrowser;
    } on BillingException catch (e) {
      message = refusals[e.code] ?? failed;
    } catch (_) {
      message = failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  void _startJoin() => _openPage(
        widget.membershipService.startCheckout,
        failed: 'Could not start payment. Try again.',
        noBrowser: 'Could not open the payment page.',
        refusals: const {
          'already_paying': 'You already have a membership.',
          'account_closing': 'Your account is being deleted. Keep your account to join.',
          'consent_required': 'Agree to the current terms first. Reopen the app to see them.',
          'not_on_sale': 'Membership is not on sale yet.',
        },
      );

  void _manage() => _openPage(
        widget.membershipService.billingPage,
        failed: 'Could not open the billing page. Try again.',
        noBrowser: 'Could not open the billing page. Try again.',
      );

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
            return LoadFailed(
              'Could not load your membership.',
              onRetry: () => setState(() {
                _membership = widget.membershipService.load();
              }),
            );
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
    final billing = membership.billing;
    final billingLine = billing == null ? null : _billingLine(billing);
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
        if (membership.visitLimit case final limit?)
          Text('${(limit - (membership.visitsUsed ?? 0)).clamp(0, limit)} of $limit '
              'visits left this period'),
        if (billingLine != null) ...[const SizedBox(height: 16), billingLine],
        if (billing != null) ...[const SizedBox(height: 24), _manageButton()],
        ?_messageText(),
      ],
    );
  }

  /// Renewal date, end date, or a failed payment. Null if there is nothing to say.
  Widget? _billingLine(Billing billing) {
    if (billing.status == BillingStatus.pastDue) return const _PaymentFailed();
    final periodEnd = billing.periodEnd;
    if (periodEnd == null) return null;
    if (billing.renewalOff) return Text('Ends on ${formatDate(periodEnd)}');
    if (billing.status == BillingStatus.active) {
      return Text('Renews on ${formatDate(periodEnd)}');
    }
    return null;
  }

  Widget _manageButton() => OutlinedButton(
        onPressed: _busy ? null : _manage,
        child: const Text('Manage or cancel'),
      );

  Widget? _messageText() {
    final message = _message;
    if (message == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(message, textAlign: TextAlign.center),
    );
  }

  /// The plan on offer and the Join button.
  Widget _join(BuildContext context, Membership membership) {
    final price = membership.price;
    // A failed renewal must be fixed on Stripe's page, not paid for twice.
    final paymentFailed = membership.billing?.status == BillingStatus.pastDue;
    const onHero = Colors.white;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (paymentFailed) ...[const _PaymentFailed(), const SizedBox(height: 16)],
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
        if (paymentFailed)
          _manageButton()
        else ...[
          FilledButton(onPressed: _busy ? null : _startJoin, child: const Text('Join')),
          const SizedBox(height: 12),
          const Text(
            'You pay on Stripe\'s page. It renews every month until you cancel.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
        ?_messageText(),
      ],
    );
  }
}

/// Orange marks what needs attention. The text stays dark so it is easy to read.
class _PaymentFailed extends StatelessWidget {
  const _PaymentFailed();

  @override
  Widget build(BuildContext context) {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.warning_amber_rounded, color: AppColors.tangerine),
        SizedBox(width: 12),
        Expanded(child: Text('Payment failed. Update your card in Manage or cancel.')),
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

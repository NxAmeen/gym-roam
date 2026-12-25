import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../auth/auth_service.dart';
import '../membership/membership_service.dart';
import '../theme.dart';
import 'checkin_service.dart';

/// How many times an expired code is replaced without the member asking.
/// This stops a screen left open from creating codes all day.
const _automaticRefreshes = 5;

/// The dashed line across the pass, with a notch at each end.
class _TearLine extends StatelessWidget {
  const _TearLine();

  Widget _notch(double dx) => Transform.translate(
        offset: Offset(dx, 0),
        child: const DecoratedBox(
          decoration: BoxDecoration(color: AppColors.cobalt, shape: BoxShape.circle),
          child: SizedBox.square(dimension: 24),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _notch(-12),
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < 24; i++)
                Expanded(
                  child: Container(
                    height: 3,
                    color: i.isEven ? AppColors.line : Colors.white,
                  ),
                ),
            ],
          ),
        ),
        _notch(12),
      ],
    );
  }
}

/// Shows the member's check-in code and replaces it as it expires.
class MemberCodeScreen extends StatefulWidget {
  const MemberCodeScreen({
    super.key,
    required this.checkInService,
    required this.authService,
    required this.membershipService,
  });

  final CheckInService checkInService;
  final AuthService authService;
  final MembershipService membershipService;

  @override
  State<MemberCodeScreen> createState() => _MemberCodeScreenState();
}

class _MemberCodeScreenState extends State<MemberCodeScreen> {
  Timer? _timer;
  String? _code;
  String? _error;
  int _secondsLeft = 0;
  int _secondsTotal = 1;
  int _refreshes = 0;
  bool _loading = true;
  late final AppLifecycleListener _lifecycle;

  // Shown on the pass. A failure leaves them off; the code matters most.
  String? _memberName;
  String? _planName;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _refreshAfterReturn);
    _fetch();
    _loadName();
    _loadPlan();
  }

  Future<void> _loadName() async {
    try {
      final profile = await widget.authService.loadOwnProfile();
      final name = (profile?['full_name'] as String?)?.trim();
      if (mounted) setState(() => _memberName = name);
    } catch (_) {}
  }

  Future<void> _loadPlan() async {
    try {
      final membership = await widget.membershipService.load();
      if (mounted && membership.isMember) {
        setState(() => _planName = membership.planName);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final issued = await widget.checkInService.issueCode();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _code = issued.code;
        _secondsLeft = issued.validFor.inSeconds;
        _secondsTotal = _secondsLeft > 0 ? _secondsLeft : 1;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } on NoActiveSubscription {
      _fail("You don't have an active membership.");
    } on ConsentRequired {
      _fail('Agree to the current terms first. Reopen the app to see them.');
    } on VisitLimitReached {
      _fail("You've used all your visits for this period.");
    } catch (_) {
      _fail('Could not get a code. Try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _code = null;
      _error = message;
    });
  }

  void _tick() {
    setState(() => _secondsLeft--);
    if (_secondsLeft > 0) return;
    _timer?.cancel();
    if (_refreshes < _automaticRefreshes) {
      _refreshes++;
      _fetch();
    }
  }

  /// The phone may stop the countdown while it is locked or in another app, so
  /// the code on screen can be older than it says. A new one replaces it.
  void _refreshAfterReturn() {
    if (_showingCode) _askForNew();
  }

  void _askForNew() {
    _refreshes = 0;
    _fetch();
  }

  bool get _showingCode => !_loading && _error == null && _secondsLeft > 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cobalt,
      appBar: AppBar(
        backgroundColor: AppColors.cobalt,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Show this at the desk',
                style: TextStyle(
                  fontFamily: condensedFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 40,
                  height: 1.05,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Works at any partner gym in the UAE',
                style: TextStyle(fontSize: 16, color: Color(0xFFD6D9FF)),
              ),
              const SizedBox(height: 24),
              _pass(context),
              if (_showingCode) _countdown(),
              const SizedBox(height: 32),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white70, width: 2),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The white card, like a ticket: who, then the code or what went wrong.
  Widget _pass(BuildContext context) {
    final name = _memberName;
    final plan = _planName;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          if ((name != null && name.isNotEmpty) || plan != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      name ?? '',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (plan != null) ...[
                    const SizedBox(width: 12),
                    Flexible(child: Text(plan, textAlign: TextAlign.end)),
                  ],
                ],
              ),
            ),
          _body(context),
        ],
      ),
    );
  }

  Widget _countdown() {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The text below says the same; the bar alone reads as a bare number.
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: _secondsLeft / _secondsTotal,
              minHeight: 10,
              borderRadius: BorderRadius.circular(5),
              color: AppColors.tangerine,
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Valid for $_secondsLeft s',
            style: const TextStyle(fontSize: 16, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const CircularProgressIndicator();

    final error = _error;
    if (error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(error, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _askForNew, child: const Text('Try again')),
        ],
      );
    }

    if (_secondsLeft <= 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Code expired'),
          const SizedBox(height: 16),
          FilledButton(onPressed: _askForNew, child: const Text('Get new code')),
        ],
      );
    }

    final code = _code!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // White behind the code in any theme, so cameras can read it.
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(12),
          child: SizedBox.square(
            dimension: 220,
            child: PrettyQrView.data(key: ValueKey('qr-$code'), data: code),
          ),
        ),
        const SizedBox(height: 12),
        const _TearLine(),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          // Shrinks rather than wraps, so the code is always read as one.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${code.substring(0, 4)} ${code.substring(4)}',
              // Always read left-to-right, so the desk types it in the same order.
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontFamily: condensedFont,
                fontWeight: FontWeight.w700,
                fontSize: 52,
                letterSpacing: 4,
                color: AppColors.night,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

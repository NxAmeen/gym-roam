import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import 'checkin_service.dart';

/// How many times an expired code is replaced without the member asking.
/// This stops a screen left open from creating codes all day.
const _automaticRefreshes = 5;

/// Shows the member's check-in code and replaces it as it expires.
class MemberCodeScreen extends StatefulWidget {
  const MemberCodeScreen({super.key, required this.checkInService});

  final CheckInService checkInService;

  @override
  State<MemberCodeScreen> createState() => _MemberCodeScreenState();
}

class _MemberCodeScreenState extends State<MemberCodeScreen> {
  Timer? _timer;
  String? _code;
  String? _error;
  int _secondsLeft = 0;
  int _refreshes = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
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
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } on NoActiveSubscription {
      _fail("You don't have an active subscription.");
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

  void _askForNew() {
    _refreshes = 0;
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Check in')),
      body: Center(
        child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: _body(context)),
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
        const Text('Show this to the gym staff'),
        const SizedBox(height: 16),
        // White behind the code in any theme, so cameras can read it.
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(16),
          child: SizedBox.square(
            dimension: 220,
            child: PrettyQrView.data(key: ValueKey('qr-$code'), data: code),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${code.substring(0, 4)} ${code.substring(4)}',
          style: Theme.of(context).textTheme.displaySmall,
        ),
        const SizedBox(height: 16),
        Text('Valid for $_secondsLeft s'),
      ],
    );
  }
}

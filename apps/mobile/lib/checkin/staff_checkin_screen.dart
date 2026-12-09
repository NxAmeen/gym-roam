import 'package:material_ui/material_ui.dart';

import 'checkin_service.dart';
import 'qr_scan_screen.dart';

/// The shape of a check-in code. Other QR codes are not sent to the server, so
/// they cannot use up the wrong-code limit.
final _codePattern = RegExp(r'^[A-HJKMNP-Z2-9]{8}$');

const _refusals = {
  'invalid_code': 'Code not recognised.',
  'expired': 'Code has expired. Ask for a new one.',
  'already_used': 'Code was already used.',
  'no_active_subscription': 'No active subscription.',
  'own_code': 'You cannot check yourself in.',
  'too_many_attempts': 'Too many wrong codes. Wait a minute.',
  'location_unavailable': 'This gym cannot admit members right now.',
  'not_staff': 'You are not staff at this gym.',
};

/// Where gym staff type a member's code to admit them.
class StaffCheckInScreen extends StatefulWidget {
  const StaffCheckInScreen({
    super.key,
    required this.checkInService,
    required this.locations,
    this.scanCode = scanQrCode,
  }) : assert(locations.length > 0);

  final CheckInService checkInService;
  final List<StaffLocation> locations;

  /// Reads a QR code with the camera. Replaced in tests.
  final Future<String?> Function(BuildContext context) scanCode;

  @override
  State<StaffCheckInScreen> createState() => _StaffCheckInScreenState();
}

class _StaffCheckInScreenState extends State<StaffCheckInScreen> {
  final _codeController = TextEditingController();
  late String _locationId = widget.locations.first.id;
  String? _message;
  bool _admitted = false;
  bool _busy = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    await _redeem(code, VerificationMethod.shortCode);
  }

  Future<void> _scan() async {
    final scanned = await widget.scanCode(context);
    if (scanned == null || !mounted) return;
    if (!_codePattern.hasMatch(scanned)) {
      setState(() {
        _admitted = false;
        _message = 'That is not a check-in code.';
      });
      return;
    }
    await _redeem(scanned, VerificationMethod.qr);
  }

  Future<void> _redeem(String code, VerificationMethod method) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _admitted = false;
    });

    var admitted = false;
    String message;
    try {
      final answer = await widget.checkInService.redeem(
        code: code,
        locationId: _locationId,
        method: method,
      );
      // Only the server's explicit "admitted" lets anyone in.
      admitted = answer.result == 'admitted';
      message = admitted
          ? 'Admitted: ${answer.memberName ?? 'name not set'}'
          : _refusals[answer.result] ?? 'Not admitted.';
    } catch (_) {
      message = 'Could not check the code. Try again.';
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _admitted = admitted;
      _message = message;
      if (admitted) _codeController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify a member')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (widget.locations.length == 1)
            Text(widget.locations.first.name)
          else
            DropdownButtonFormField<String>(
              initialValue: _locationId,
              decoration: const InputDecoration(labelText: 'Gym'),
              items: [
                for (final location in widget.locations)
                  DropdownMenuItem(value: location.id, child: Text(location.name)),
              ],
              onChanged: (value) => _locationId = value ?? _locationId,
            ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: _busy ? null : _scan,
            child: const Text('Scan QR'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _codeController,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Member code'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _busy ? null : _submit, child: const Text('Check in')),
          const SizedBox(height: 24),
          if (_message != null)
            Text(
              _message!,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: _admitted ? colors.primary : colors.error),
            ),
        ],
      ),
    );
  }
}

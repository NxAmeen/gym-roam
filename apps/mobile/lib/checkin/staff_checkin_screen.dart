import 'package:material_ui/material_ui.dart';

import '../new_id.dart';
import 'checkin_service.dart';
import 'offline_desk.dart';
import 'qr_scan_screen.dart';

/// The shape of a check-in code. Other QR codes are not sent to the server, so
/// they cannot use up the wrong-code limit.
final _codePattern = RegExp(r'^[A-HJKMNP-Z2-9]{8}$');

const _refusals = {
  'invalid_code': 'Code not recognised.',
  'expired': 'Code has expired. Ask for a new one.',
  'already_used': 'Code was already used.',
  'no_active_subscription': 'No active membership.',
  'own_code': 'You cannot check yourself in.',
  'too_many_attempts': 'Too many wrong codes. Wait a minute.',
  'location_unavailable': 'This gym cannot admit members right now.',
  'not_staff': 'You are not staff at this gym.',
  'visit_limit_reached': 'Visit limit reached for this period.',
};

enum _Outcome { admitted, saved, refused }

/// Where gym staff type a member's code to admit them.
class StaffCheckInScreen extends StatefulWidget {
  const StaffCheckInScreen({
    super.key,
    required this.checkInService,
    required this.locations,
    this.scanCode = scanQrCode,
    this.now = DateTime.now,
  }) : assert(locations.length > 0);

  final CheckInService checkInService;
  final List<StaffLocation> locations;

  /// Reads a QR code with the camera. Replaced in tests.
  final Future<String?> Function(BuildContext context) scanCode;

  /// The phone's clock. Replaced in tests.
  final DateTime Function() now;

  @override
  State<StaffCheckInScreen> createState() => _StaffCheckInScreenState();
}

class _StaffCheckInScreenState extends State<StaffCheckInScreen> {
  final _codeController = TextEditingController();
  late String _locationId = widget.locations.first.id;
  String? _message;
  _Outcome _outcome = _Outcome.refused;
  bool _busy = false;
  late final _desk = OfflineDesk(widget.checkInService, now: widget.now);
  int _waiting = 0;
  String? _sendMessage;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _send(quiet: true);
  }

  Future<void> _refreshWaiting() async {
    try {
      final waiting = await _desk.pendingCount();
      if (mounted) setState(() => _waiting = waiting);
    } catch (_) {
      // Phone storage is unavailable; saving reports that when it matters.
    }
  }

  /// Sends saved visits. When [quiet], says nothing if none could be sent.
  Future<void> _send({bool quiet = false}) async {
    if (_sending) return;
    _sending = true;
    if (!quiet) {
      setState(() {
        _sendMessage = null;
        // "Not yet confirmed" would be out of date once it has been sent.
        if (_outcome == _Outcome.saved) _message = null;
      });
    }
    String? message;
    try {
      final summary = await _desk.send();
      if (summary.sent > 0) {
        message = summary.flagged > 0
            ? 'Sent ${summary.sent}. ${summary.flagged} flagged for review.'
            : 'Sent ${summary.sent}.';
      } else if (!quiet && summary.noConnection) {
        message = 'Still no connection.';
      } else if (!quiet && summary.refused) {
        message = 'Could not send yet. Try again later.';
      }
    } catch (_) {
      if (!quiet) message = 'Could not send yet. Try again later.';
    }
    _sending = false;
    if (!mounted) return;
    setState(() => _sendMessage = message);
    await _refreshWaiting();
  }

  /// Keeps a code to send later. Only a server check shows "Admitted".
  Future<(_Outcome, String)> _saveForLater(
    String code,
    String locationId,
    VerificationMethod method,
    DateTime seenAt,
    String attemptId,
  ) async {
    final clean = code.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    if (!_codePattern.hasMatch(clean)) {
      return (_Outcome.refused, 'That is not a check-in code.');
    }
    try {
      await _desk.save(
        code: clean,
        locationId: locationId,
        method: method,
        seenAt: seenAt,
        id: attemptId,
      );
    } on CodeAlreadySaved {
      return (_Outcome.refused, 'This code is already saved. Ask for a new one.');
    } catch (_) {
      return (_Outcome.refused, 'No connection, and the code could not be saved.');
    }
    return (_Outcome.saved, 'Saved, not yet confirmed. Let them in.');
  }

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
        _outcome = _Outcome.refused;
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
      _sendMessage = null;
    });

    // Taken now: a request with no connection can take a while to give up.
    final seenAt = widget.now();
    // Also kept: the gym may be changed on screen while the request waits.
    final locationId = _locationId;
    // Sent with the online attempt and kept if it has to be saved.
    final attemptId = newId();
    var outcome = _Outcome.refused;
    String message;
    try {
      final answer = await widget.checkInService.redeem(
        code: code,
        locationId: locationId,
        method: method,
        attemptId: attemptId,
      );
      // Only the server's explicit "admitted" lets anyone in.
      if (answer.result == 'admitted') outcome = _Outcome.admitted;
      message = outcome == _Outcome.admitted
          ? 'Admitted: ${answer.memberName ?? 'name not set'}'
          : _refusals[answer.result] ?? 'Not admitted.';
    } on NoConnection {
      (outcome, message) = await _saveForLater(code, locationId, method, seenAt, attemptId);
    } catch (_) {
      message = 'Could not check the code. Try again.';
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
      _message = message;
      if (outcome != _Outcome.refused) _codeController.clear();
    });
    if (outcome == _Outcome.saved) await _refreshWaiting();
    // The connection works, so this is a good time to send what is waiting.
    if (outcome == _Outcome.admitted) await _send(quiet: true);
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
            // Codes are Latin letters and digits, typed left-to-right in any language.
            textDirection: TextDirection.ltr,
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
                  ?.copyWith(
                    color: switch (_outcome) {
                      _Outcome.admitted => colors.primary,
                      _Outcome.saved => colors.tertiary,
                      _Outcome.refused => colors.error,
                    },
                  ),
            ),
          if (_waiting > 0) ...[
            const SizedBox(height: 24),
            Text('$_waiting waiting to send', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _send, child: const Text('Send now')),
          ],
          if (_sendMessage != null) ...[
            const SizedBox(height: 12),
            Text(_sendMessage!, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

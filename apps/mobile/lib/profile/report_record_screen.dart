import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';

/// Lets a member say what is wrong with one visit or membership. An
/// administrator answers in My data. Pops with true once the report is sent.
class ReportRecordScreen extends StatefulWidget {
  const ReportRecordScreen({
    super.key,
    required this.authService,
    required this.kind,
    required this.recordId,
    required this.title,
    required this.detail,
  });

  final AuthService authService;

  /// 'visit' or 'membership'.
  final String kind;
  final String recordId;

  /// How the record reads in My data, so the member sees which one it is.
  final String title;
  final String detail;

  @override
  State<ReportRecordScreen> createState() => _ReportRecordScreenState();
}

class _ReportRecordScreenState extends State<ReportRecordScreen> {
  final _note = TextEditingController();
  String? _noteError;
  String? _problem;
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final note = _note.text.trim();
    setState(() {
      _noteError = note.isEmpty ? 'Write what is wrong.' : null;
      _problem = null;
    });
    if (note.isEmpty) return;

    setState(() => _sending = true);
    try {
      await widget.authService.reportRecord(
        kind: widget.kind,
        recordId: widget.recordId,
        note: note,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ReportException catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _problem = switch (error.problem) {
          ReportProblem.alreadyReported =>
            'You already reported this. The reply will show in My data.',
          ReportProblem.tooManyOpen =>
            'You have 5 reports waiting. Send more once one is answered.',
          ReportProblem.failed => 'Could not send your report. Try again.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final what = widget.kind == 'visit' ? 'visit' : 'membership';
    return Scaffold(
      appBar: AppBar(title: const Text('Report a problem')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('This $what', style: Theme.of(context).textTheme.titleMedium),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.title),
            subtitle: Text(widget.detail),
          ),
          const Text(
            'Tell us what looks wrong. An administrator will check it and reply '
            'in My data. Your record stays as it is while they check.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: 500,
            maxLines: 5,
            minLines: 3,
            decoration: InputDecoration(
              labelText: 'What is wrong?',
              errorText: _noteError,
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 8),
            Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: const Text('Send report'),
          ),
        ],
      ),
    );
  }
}

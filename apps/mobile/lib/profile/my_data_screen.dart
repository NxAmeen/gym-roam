import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../format.dart';
import 'report_record_screen.dart';

/// Shows a member everything the platform holds about them, and copies it.
class MyDataScreen extends StatefulWidget {
  const MyDataScreen({super.key, required this.authService});

  final AuthService authService;

  @override
  State<MyDataScreen> createState() => _MyDataScreenState();
}

class _MyDataScreenState extends State<MyDataScreen> {
  late Future<Map<String, dynamic>> _data = widget.authService.myData();
  late Future<List<Map<String, dynamic>>> _reports = widget.authService.myReports();

  Future<void> _report(String kind, Map<String, dynamic> row, (String, String) text) async {
    final messenger = ScaffoldMessenger.of(context);
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ReportRecordScreen(
        authService: widget.authService,
        kind: kind,
        recordId: row['id'] as String,
        title: text.$1,
        detail: text.$2,
      ),
    ));
    if (sent != true || !mounted) return;
    setState(() {
      _reports = widget.authService.myReports();
    });
    messenger.showSnackBar(
      const SnackBar(content: Text('Report sent. The reply will show here.')),
    );
  }

  void _retry() {
    setState(() {
      _data = widget.authService.myData();
      _reports = widget.authService.myReports();
    });
  }

  Future<void> _copy(Map<String, dynamic> data) async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
      );
      message = 'Copied.';
    } catch (_) {
      message = 'Could not copy. Try again.';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My data')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (snapshot.hasError || data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load your data.'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(onPressed: _retry, child: const Text('Try again')),
                ],
              ),
            );
          }
          return FutureBuilder<List<Map<String, dynamic>>>(
            future: _reports,
            builder: (context, reports) => _content(context, data, reports),
          );
        },
      ),
    );
  }

  (String, String) _membershipText(Map<String, dynamic> row) {
    final price = row['price_aed'] as num?;
    return (
      [row['plan'] ?? 'Membership', if (price != null) 'AED ${price.toStringAsFixed(2)}']
          .join(', '),
      '${_isolated(_date(row['period_start']))} to '
          '${_isolated(_date(row['period_end']))}, ${row['status']}',
    );
  }

  (String, String) _visitText(Map<String, dynamic> row) {
    final method = row['method'] == 'qr' ? 'QR code' : 'Short code';
    return (
      '${row['gym']}, ${row['emirate']}',
      '${_isolated(_dateTime(row['checked_in_at']))}, $method',
    );
  }

  Widget _content(
    BuildContext context,
    Map<String, dynamic> data,
    AsyncSnapshot<List<Map<String, dynamic>>> reports,
  ) {
    final profile = data['profile'] as Map<String, dynamic>;
    final reportsReady = reports.connectionState == ConnectionState.done;
    final reportList = reports.data ?? const <Map<String, dynamic>>[];
    final openIds = {
      for (final r in reportList)
        if (r['status'] == 'open') r['record_id'] as String?,
    };
    Widget? reportAction(String kind, Map<String, dynamic> row, (String, String) text) {
      final id = row['id'];
      if (id is! String || !reportsReady) return null;
      if (openIds.contains(id)) return const Text('Reported');
      return TextButton(
        onPressed: () => _report(kind, row, text),
        child: const Text('Report a problem'),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        FilledButton(onPressed: () => _copy(data), child: const Text('Copy all')),
        const SizedBox(height: 8),
        const Text(
          'The copy stays on your clipboard until you copy something else. '
          'Other apps may be able to read it, so paste it somewhere private.',
        ),
        _heading(context, 'Profile'),
        for (final (label, value) in [
          ('Name', profile['full_name']),
          ('Email', profile['email']),
          ('Phone', profile['phone']),
          ('Emirate', profile['emirate_of_residence']),
          ('Joined', _date(profile['created_at'])),
          ('Consent version', profile['consent_version']),
          ('Consent given', _date(profile['consented_at'])),
          ('Deletion asked for', _date(profile['deletion_requested_at'])),
        ])
          Text('$label: ${value ?? 'Not given'}'),
        ..._section(context, 'Memberships', data['memberships'], _membershipText,
            action: (row, text) => reportAction('membership', row, text)),
        ..._section(context, 'Visits', data['visits'], _visitText,
            action: (row, text) => reportAction('visit', row, text)),
        ..._section(context, 'Workouts', data['workouts'], (row) {
          return (
            '${row['title']}',
            '${_isolated(_dateTime(row['completed_at']))}, ${row['duration_min']} minutes',
          );
        }),
        ..._reportsSection(context, data, reports),
      ],
    );
  }

  List<Widget> _reportsSection(
    BuildContext context,
    Map<String, dynamic> data,
    AsyncSnapshot<List<Map<String, dynamic>>> reports,
  ) {
    if (reports.connectionState != ConnectionState.done) {
      return [
        _heading(context, 'Your reports'),
        const Center(child: CircularProgressIndicator()),
      ];
    }
    if (reports.hasError) {
      return [
        _heading(context, 'Your reports'),
        const Text('Could not load your reports.'),
      ];
    }
    final list = reports.data ?? const <Map<String, dynamic>>[];
    (String, String)? find(String key, Object? id, (String, String) Function(Map<String, dynamic>) describe) {
      for (final row in (data[key] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>()) {
        if (row['id'] == id) return describe(row);
      }
      return null;
    }

    return [
      _heading(context, 'Your reports (${list.length})'),
      if (list.isEmpty) const Text('No reports.'),
      for (final report in list)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            (report['kind'] == 'visit'
                        ? find('visits', report['record_id'], _visitText)
                        : find('memberships', report['record_id'], _membershipText))
                    ?.$1 ??
                (report['kind'] == 'visit' ? 'A visit' : 'A membership'),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(switch (report['status']) {
                'fixed' => 'Fixed: ${report['reply']}',
                'not_a_mistake' => 'Not a mistake: ${report['reply']}',
                _ => 'Waiting for a reply',
              }),
              Text('You wrote: ${report['note']}'),
            ],
          ),
        ),
    ];
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );

  List<Widget> _section(
    BuildContext context,
    String title,
    Object? rows,
    (String, String) Function(Map<String, dynamic>) describe, {
    Widget? Function(Map<String, dynamic> row, (String, String) text)? action,
  }) {
    final list = (rows as List<dynamic>).cast<Map<String, dynamic>>();
    return [
      _heading(context, '$title (${list.length})'),
      if (list.isEmpty) const Text('None yet.'),
      for (final row in list)
        if (describe(row) case final text)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(text.$1),
            subtitle: Text(text.$2),
            trailing: action?.call(row, text),
          ),
    ];
  }

  // A date that starts a line stays left-to-right in an Arabic layout.
  String? _isolated(String? text) => text == null ? null : isolateLtr(text);

  String? _date(Object? value) {
    final moment = DateTime.tryParse((value as String?) ?? '');
    return moment == null ? null : formatDate(moment);
  }

  String? _dateTime(Object? value) {
    final moment = DateTime.tryParse((value as String?) ?? '');
    return moment == null ? null : formatDateTime(moment);
  }
}

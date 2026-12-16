import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../format.dart';

/// Shows a member everything the platform holds about them, and copies it.
class MyDataScreen extends StatefulWidget {
  const MyDataScreen({super.key, required this.authService});

  final AuthService authService;

  @override
  State<MyDataScreen> createState() => _MyDataScreenState();
}

class _MyDataScreenState extends State<MyDataScreen> {
  late Future<Map<String, dynamic>> _data = widget.authService.myData();

  void _retry() {
    setState(() {
      _data = widget.authService.myData();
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
          return _content(context, data);
        },
      ),
    );
  }

  Widget _content(BuildContext context, Map<String, dynamic> data) {
    final profile = data['profile'] as Map<String, dynamic>;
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
        ..._section(context, 'Memberships', data['memberships'], (row) {
          final price = row['price_aed'] as num?;
          return (
            [row['plan'] ?? 'Membership', if (price != null) 'AED ${price.toStringAsFixed(2)}']
                .join(', '),
            '${_isolated(_date(row['period_start']))} to '
                '${_isolated(_date(row['period_end']))}, ${row['status']}',
          );
        }),
        ..._section(context, 'Visits', data['visits'], (row) {
          final method = row['method'] == 'qr' ? 'QR code' : 'Short code';
          return (
            '${row['gym']}, ${row['emirate']}',
            '${_isolated(_dateTime(row['checked_in_at']))}, $method',
          );
        }),
        ..._section(context, 'Workouts', data['workouts'], (row) {
          return (
            '${row['title']}',
            '${_isolated(_dateTime(row['completed_at']))}, ${row['duration_min']} minutes',
          );
        }),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );

  List<Widget> _section(
    BuildContext context,
    String title,
    Object? rows,
    (String, String) Function(Map<String, dynamic>) describe,
  ) {
    final list = (rows as List<dynamic>).cast<Map<String, dynamic>>();
    return [
      _heading(context, '$title (${list.length})'),
      if (list.isEmpty) const Text('None yet.'),
      for (final (main, detail) in list.map(describe))
        ListTile(contentPadding: EdgeInsets.zero, title: Text(main), subtitle: Text(detail)),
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

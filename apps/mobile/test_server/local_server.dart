import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

// These tests run against the LOCAL Supabase stack only.

/// CI installs the CLI as `supabase`; locally it is the project's dev dependency.
final _cli = (Platform.environment['SUPABASE_CLI'] ?? 'npx supabase').split(' ');
final _repoRoot = Directory.current.parent.parent.path;

const _env = {'SUPABASE_EXPERIMENTAL_STACK': '1'};

String _status() {
  final result = Process.runSync(
    _cli.first,
    [..._cli.skip(1), 'status', '--output-format', 'json'],
    workingDirectory: _repoRoot,
    environment: _env,
    runInShell: true,
    stdoutEncoding: utf8,
  );
  // The output is left out of the message: it holds the local keys.
  if (result.exitCode != 0) {
    throw StateError('supabase status failed. Is the local stack running?');
  }
  return result.stdout as String;
}

/// The local API address and browser key. Never printed.
class LocalServer {
  LocalServer._(this._url, this._key);

  factory LocalServer.find() {
    final out = _status();
    final values = <String, dynamic>{};
    // The CLI prints JSON in some places and KEY="value" lines in others (CI).
    final start = out.indexOf('{');
    final end = out.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final json = jsonDecode(out.substring(start, end + 1)) as Map<String, dynamic>;
        values.addAll((json['env'] as Map<String, dynamic>?) ?? json);
      } on FormatException {
        // Read as lines below.
      }
    }
    for (final m in RegExp(r'^([A-Z_]+)="?([^"\r\n]*)"?\s*$', multiLine: true).allMatches(out)) {
      values.putIfAbsent(m[1]!, () => m[2]);
    }
    final url = values['API_URL'];
    final key = values['PUBLISHABLE_KEY'];
    if (url is! String || key is! String || url.isEmpty || key.isEmpty) {
      throw StateError('Local Supabase is not running. Start it with `supabase start`.');
    }
    if (!RegExp(r'^http://(127\.0\.0\.1|localhost):').hasMatch(url)) {
      throw StateError('Refusing to run these tests against a non-local database.');
    }
    return LocalServer._(url, key);
  }

  final String _url;
  final String _key;

  /// A separate phone: its own client and its own sign-in.
  SupabaseClient phone() => SupabaseClient(
        _url,
        _key,
        authOptions: AuthClientOptions(
          autoRefreshToken: false,
          pkceAsyncStorage: _MemoryStorage(),
        ),
      );
}

/// Runs SQL as the database owner, for what the app cannot do itself: gyms,
/// desk staff, and the calls the payment webhook makes.
Future<void> localSql(String sql) async {
  final dir = Directory.systemTemp.createTempSync('app-server-sql-');
  try {
    final file = File('${dir.path}${Platform.pathSeparator}setup.sql')..writeAsStringSync(sql);
    final result = await Process.run(
      _cli.first,
      [..._cli.skip(1), 'db', 'query', '--output-format', 'json', '-f', file.path],
      workingDirectory: _repoRoot,
      environment: _env,
      runInShell: true,
    );
    if (result.exitCode != 0) {
      throw StateError('db query failed.\n${result.stdout}${result.stderr}');
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}

class _MemoryStorage extends GotrueAsyncStorage {
  final _items = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _items[key];

  @override
  Future<void> removeItem({required String key}) async => _items.remove(key);

  @override
  Future<void> setItem({required String key, required String value}) async => _items[key] = value;
}

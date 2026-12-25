/// The most rows the server gives in one answer (`max_rows` in Supabase). It
/// cuts a longer list without saying so.
const _pageSize = 1000;

/// Every row of a list that can grow past one answer. [load] is given the
/// first and last row wanted, and must sort the same way each time.
Future<List<Map<String, dynamic>>> loadAllRows(
  Future<List<dynamic>> Function(int from, int to) load,
) async {
  final all = <Map<String, dynamic>>[];
  while (true) {
    final page = await load(all.length, all.length + _pageSize - 1);
    all.addAll(page.cast<Map<String, dynamic>>());
    if (page.length < _pageSize) return all;
  }
}

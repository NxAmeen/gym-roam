const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December', //
];

/// A date in the device's time zone, for example "9 January 2027".
String formatDate(DateTime moment) {
  final local = moment.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

/// A date and time in the device's time zone, for example "9 January 2027, 18:05".
String formatDateTime(DateTime moment) {
  final local = moment.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${formatDate(local)}, ${two(local.hour)}:${two(local.minute)}';
}

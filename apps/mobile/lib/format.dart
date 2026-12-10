const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December', //
];

/// A date in the device's time zone, for example "9 January 2027".
String formatDate(DateTime moment) {
  final local = moment.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

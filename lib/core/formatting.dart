/// Date/time presentation styles selectable in Settings → General.
enum DateFormatStyle {
  usLong('MMM dd, yyyy  hh:mm a'),
  dayFirst('dd/MM/yyyy  HH:mm'),
  iso('yyyy-MM-dd  HH:mm');

  const DateFormatStyle(this.label);
  final String label;

  static DateFormatStyle byName(String? name) => DateFormatStyle.values
      .firstWhere((s) => s.name == name, orElse: () => DateFormatStyle.usLong);
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _two(int v) => v.toString().padLeft(2, '0');

String _clock12(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$hour:${_two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Short time of day, e.g. `9:57 PM` or `21:57` for 24-hour styles.
String formatClock(DateTime value, DateFormatStyle style) {
  final t = value.toLocal();
  return style == DateFormatStyle.usLong
      ? _clock12(t)
      : '${_two(t.hour)}:${_two(t.minute)}';
}

/// Calendar date only.
String formatDate(DateTime value, DateFormatStyle style) {
  final t = value.toLocal();
  return switch (style) {
    DateFormatStyle.usLong => '${_months[t.month - 1]} ${t.day}, ${t.year}',
    DateFormatStyle.dayFirst => '${_two(t.day)}/${_two(t.month)}/${t.year}',
    DateFormatStyle.iso => '${t.year}-${_two(t.month)}-${_two(t.day)}',
  };
}

/// Date and time in the selected style, e.g. `Nov 23, 2026 9:45 PM`.
String formatDateTime(DateTime value, DateFormatStyle style) =>
    '${formatDate(value, style)} ${formatClock(value, style)}';

/// Compact axis label such as `Nov 23` used on multi-day charts.
String formatMonthDay(DateTime value) {
  final t = value.toLocal();
  return '${_months[t.month - 1]} ${t.day}';
}

/// Hour label for chart axes, e.g. `3:00 PM`.
String formatHourLabel(DateTime value, DateFormatStyle style) {
  final t = value.toLocal();
  if (style != DateFormatStyle.usLong) return '${_two(t.hour)}:00';
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$hour:00 ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Human readable age such as `Just now`, `5 min ago`, `2 h ago`.
String formatAge(DateTime value, [DateTime? now]) {
  final diff = (now ?? DateTime.now()).toUtc().difference(value.toUtc());
  if (diff.isNegative || diff.inSeconds < 45) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 48) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// First letter for avatar badges.
String initialOf(String? text) {
  final value = (text ?? '').trim();
  return value.isEmpty ? '?' : value.substring(0, 1).toUpperCase();
}

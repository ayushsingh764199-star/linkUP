/// Small text helpers: money, times, dates.
String rupees(int paise, {bool sign = false}) {
  final neg = paise < 0;
  final p = paise.abs();
  final whole = (p ~/ 100).toString();
  // Indian grouping: 1,23,456
  String grouped;
  if (whole.length <= 3) {
    grouped = whole;
  } else {
    final last3 = whole.substring(whole.length - 3);
    var rest = whole.substring(0, whole.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  final dec = p % 100 == 0 ? '' : '.${(p % 100).toString().padLeft(2, '0')}';
  return '${neg ? '-' : (sign ? '+' : '')}₹$grouped$dec';
}

/// "₹250.5" typed by the user → 25050 paise. Returns null if it isn't a number.
int? parsePaise(String text) {
  final v = double.tryParse(text.replaceAll(',', '').replaceAll('₹', '').trim());
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

DateTime? parseTime(dynamic iso) => iso == null ? null : DateTime.tryParse(iso as String)?.toLocal();

String timeAgo(dynamic iso) {
  final t = parseTime(iso);
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return shortDate(t);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String shortDate(DateTime t) => '${_months[t.month - 1]} ${t.day}';
String weekday(DateTime t) => _days[t.weekday - 1];
String monthShort(DateTime t) => _months[t.month - 1];

String clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'am' : 'pm'}';
}

String whenLabel(DateTime t) => '${weekday(t)}, ${shortDate(t)} · ${clock(t)}';

/// "in 3h", "in 2 days", "now", "ended".
String countdown(DateTime t) {
  final d = t.difference(DateTime.now());
  if (d.isNegative) return d.inHours > -6 ? 'happening now' : 'ended';
  if (d.inMinutes < 60) return 'in ${d.inMinutes}m';
  if (d.inHours < 24) return 'in ${d.inHours}h';
  return 'in ${d.inDays} ${d.inDays == 1 ? 'day' : 'days'}';
}

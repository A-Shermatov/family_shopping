import 'package:intl/intl.dart';

final _money = NumberFormat.decimalPatternDigits(locale: 'ru', decimalDigits: 2);
final _money0 = NumberFormat.decimalPatternDigits(locale: 'ru', decimalDigits: 0);

/// "1234.5" -> "1 234,50"; whole amounts without kopecks when [compact].
String formatMoney(Object? value, {bool compact = false}) {
  final n = parseMoney(value);
  if (n == null) return '';
  if (compact && n == n.roundToDouble()) return _money0.format(n);
  return _money.format(n);
}

double? parseMoney(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  final s = value.toString().replaceAll(' ', '').replaceAll(' ', '').replaceAll(',', '.');
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

/// User input "24,5" -> "24.50" for the API; null when empty or invalid.
/// The amount keypad of the expense and income sheets: digits, one comma, two decimals,
/// at most 9 characters; 'del' erases the last one.
String applyAmountKey(String amount, String key) {
  if (key == 'del') return amount.length > 1 ? amount.substring(0, amount.length - 1) : '0';
  if (key == ',') return amount.contains(',') ? amount : '$amount,';
  if (amount.contains(',') && amount.split(',')[1].length >= 2) return amount;
  return amount == '0' ? key : (amount.length < 9 ? amount + key : amount);
}

String? moneyForApi(String input) {
  final n = parseMoney(input);
  if (n == null || n < 0) return null;
  return n.toStringAsFixed(2);
}

String currencyLabel(String code) => switch (code) {
      'TJS' => 'смн',
      'RUB' => '₽',
      'USD' => r'$',
      'EUR' => '€',
      _ => code,
    };

DateTime? parseDate(Object? value) => value == null ? null : DateTime.parse(value as String).toLocal();

String formatDay(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final time = DateFormat.Hm('ru').format(d);
  if (day == today) return 'сегодня $time';
  if (day == today.subtract(const Duration(days: 1))) return 'вчера $time';
  return '${DateFormat('d MMM', 'ru').format(d)}, $time';
}

String formatDate(DateTime d) => DateFormat('d MMMM y', 'ru').format(d);

/// Shows a quantity like 2, 0.5, 400 without trailing zeros.
String formatQuantity(Object? q) {
  final n = parseMoney(q);
  if (n == null) return '';
  if (n == n.roundToDouble()) return n.toInt().toString();
  return n.toString().replaceAll('.', ',');
}

/// "+992901234567" -> "+992 90 123 45 67"
String formatPhone(String phone) {
  if (phone.startsWith('+992') && phone.length == 13) {
    final p = phone.substring(4);
    return '+992 ${p.substring(0, 2)} ${p.substring(2, 5)} ${p.substring(5, 7)} ${p.substring(7)}';
  }
  return phone;
}

String formatMonth(DateTime d) {
  final s = DateFormat('LLLL y', 'ru').format(d);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Russian plural form: plural(5, 'позиция', 'позиции', 'позиций') -> 'позиций'.
String plural(int n, String one, String few, String many) {
  final m100 = n % 100;
  final m10 = n % 10;
  if (m100 >= 11 && m100 <= 14) return many;
  if (m10 == 1) return one;
  if (m10 >= 2 && m10 <= 4) return few;
  return many;
}

/// Date picked for a new expense or income. `null` means «now» (the server sets it).
/// A past day keeps the current time of day, so the record sits on that local day
/// and in a natural place in the feed.
DateTime? recordDateFromPick(DateTime picked, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(picked.year, picked.month, picked.day);
  if (!day.isBefore(today)) return null;
  return DateTime(day.year, day.month, day.day, now.hour, now.minute);
}

/// Label on the date chip: «Сегодня», «Вчера» or «22 дек.».
String recordDateLabel(DateTime? d, DateTime now) {
  if (d == null) return 'Сегодня';
  final yesterday = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  if (DateTime(d.year, d.month, d.day) == yesterday) return 'Вчера';
  return DateFormat('d MMM', 'ru').format(d);
}

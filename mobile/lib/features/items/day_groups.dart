import 'package:intl/intl.dart';

import '../../core/models.dart';

/// Items added on one day (in the phone's time zone).
class DayGroup {
  const DayGroup(this.day, this.items);

  /// Midnight of that day.
  final DateTime day;
  final List<Item> items;
}

DateTime _midnight(DateTime d) => DateTime(d.year, d.month, d.day);

/// By the time added, the newest on top (equal times: the later id first).
int byNewest(Item a, Item b) {
  final byTime = b.createdAt.compareTo(a.createdAt);
  return byTime != 0 ? byTime : b.id.compareTo(a.id);
}

/// A copy of [items] sorted [byNewest] — one order for every list and filter.
List<Item> newestFirst(Iterable<Item> items) => items.toList()..sort(byNewest);

/// Groups the list by the day the items were added: only days on which something
/// was added, newest day first. Inside a day: by the time added, the newest on top
/// (urgent ones keep their «Срочно» mark but don't jump ahead).
List<DayGroup> groupByDay(List<Item> items) {
  final byDay = <DateTime, List<Item>>{};
  for (final i in items) {
    byDay.putIfAbsent(_midnight(i.createdAt), () => []).add(i);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in days)
      DayGroup(
        d,
        byDay[d]!..sort(byNewest),
      ),
  ];
}

/// «Сегодня», «Вчера», «Пн, 15 декабря», and the year when it is not this year.
String dayTitle(DateTime day, {DateTime? now}) {
  final today = _midnight(now ?? DateTime.now());
  final d = _midnight(day);
  if (d == today) return 'Сегодня';
  if (d == today.subtract(const Duration(days: 1))) return 'Вчера';
  final short = DateFormat.E('ru').format(d).replaceAll('.', '');
  final weekday = short.isEmpty ? short : short[0].toUpperCase() + short.substring(1);
  final date = DateFormat(d.year == today.year ? 'd MMMM' : 'd MMMM y', 'ru').format(d);
  return '$weekday, $date';
}

/// How many of these were added today.
int addedToday(Iterable<Item> items, {DateTime? now}) {
  final today = _midnight(now ?? DateTime.now());
  return items.where((i) => _midnight(i.createdAt) == today).length;
}

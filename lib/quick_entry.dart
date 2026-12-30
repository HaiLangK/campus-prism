part of 'main.dart';

class QuickTask {
  const QuickTask(
    this.title,
    this.start,
    this.timed,
    this.end,
    this.deadline,
    this.place,
  );
  final String title, place;
  final DateTime start;
  final bool timed, deadline;
  final DateTime? end;

  String get preview => [
    ymd(start),
    if (timed) hm(start) else '全天',
    if (end != null)
      '至 ${difference(end!, start) == 0 ? '' : '次日 '}${hm(end!)}',
    if (deadline) '截止',
    if (place.isNotEmpty) '· $place',
  ].join(' ');
}

// Recognize a schedule prefix only. Never silently edit a title on save.
final _quickDay = RegExp(
  r'^(今天|明天|后天|大后天|(?:本|这|下)?(?:周|星期)[一二三四五六日天]|(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号])',
);
final _quickTime = RegExp(
  r'^(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上)?\s*(?:(\d{1,2})[:：](\d{2})(?!\d)|(\d{1,2}|[一二两三四五六七八九十]{1,3})[点时](半|\d{1,2}分?)?)',
);
const _hours = [
  '零',
  '一',
  '二',
  '三',
  '四',
  '五',
  '六',
  '七',
  '八',
  '九',
  '十',
  '十一',
  '十二',
];

DateTime? _quickClock(RegExpMatch match, DateTime day, String period) {
  final raw = match[4] ?? match[2]!;
  var hour = int.tryParse(raw) ?? _hours.indexOf(raw.replaceAll('两', '二'));
  final min = match[3] ?? match[5] ?? '0';
  final minute = min == '半' ? 30 : int.parse(min.replaceAll('分', ''));
  if (hour < 0 || hour > 23 || minute > 59) return null;
  if (['下午', '傍晚', '晚上'].contains(period) && hour > 0 && hour < 12) hour += 12;
  if (period == '中午' && hour >= 1 && hour <= 6) hour += 12;
  if (period == '晚上' && hour == 12) return null;
  if (period == '凌晨' && hour == 12) hour = 0;
  return DateTime(day.year, day.month, day.day, hour, minute);
}

QuickTask? parseQuickTask(String input, DateTime today, {DateTime? selected}) {
  if (input.length > 240) return null;
  var text = input.trim().replaceFirstMapped(
    RegExp(r'^(今|明|后)(早|晚)(?=[一二两三四五六七八九十0-9\s])'),
    (m) => '${m[1]}天${m[2] == '早' ? '早上' : '晚上'}',
  );
  final date = _quickDay.firstMatch(text);
  var day = selected ?? today;
  if (date != null) {
    final name = date[1]!;
    text = text.substring(date.end).trimLeft();
    final relative = ['今天', '明天', '后天', '大后天'].indexOf(name);
    if (relative >= 0) {
      day = DateTime(today.year, today.month, today.day + relative);
    } else if (date[3] != null) {
      final month = int.parse(date[3]!), number = int.parse(date[4]!);
      var year = int.tryParse(date[2] ?? '') ?? today.year;
      if (date[2] == null &&
          (month < today.month || month == today.month && number < today.day))
        year++;
      day = DateTime(year, month, number);
      if (day.month != month || day.day != number) return null;
    } else {
      final weekday =
          '一二三四五六日'.indexOf(
            name.replaceAll('天', '日').substring(name.length - 1),
          ) +
          1;
      var delta = weekday - today.weekday;
      if (name.startsWith('下') ||
          delta < 0 && !name.startsWith('本') && !name.startsWith('这'))
        delta += 7;
      day = DateTime(today.year, today.month, today.day + delta);
    }
  }
  if (!_isScheduleDateInRange(day)) return null;
  final time = _quickTime.firstMatch(text);
  if (time == null && date == null) return null;
  if (time != null &&
      time[0]!.endsWith('点') &&
      text.substring(time.end).startsWith('钟')) {
    text = text.replaceRange(time.end, time.end + 1, '');
  }
  DateTime? end;
  var start = DateTime(day.year, day.month, day.day);
  if (time != null) {
    final first = _quickClock(time, day, time[1] ?? '');
    if (first == null) return null;
    start = first;
    text = text.substring(time.end).trimLeft();
    final sep = RegExp(r'^(到|至|[-–—~～])\s*(次日|第二天)?\s*').firstMatch(text);
    if (sep != null) {
      final rest = text.substring(sep.end);
      final second = _quickTime.firstMatch(rest);
      if (second != null) {
        final next = sep[2] != null;
        final endDay = DateTime(day.year, day.month, day.day + (next ? 1 : 0));
        end = _quickClock(
          second,
          endDay,
          second[1] ??
              (next || second[2]?.startsWith('0') == true ? '' : time[1] ?? ''),
        );
        if (end == null ||
            !_isScheduleDateInRange(endDay) ||
            !end.isAfter(start))
          return null;
        text = rest.substring(second.end).trimLeft();
      } else if (sep[1] != '到' || RegExp(r'^[0-9]').hasMatch(rest)) {
        return null;
      }
    }
  } else if (RegExp(r'^(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|\d+[:：点时])').hasMatch(text)) {
    return null;
  }
  var place = '';
  final at = RegExp(r'\s+[@＠]([^@＠\s].*)$').firstMatch(text);
  if (at != null) {
    place = at[1]!.trim();
    text = text.substring(0, at.start).trimRight();
  }
  final location = RegExp(r'^在([^\s，,]+)[\s，,]+(.+)$').firstMatch(text);
  if (location != null && place.isEmpty) {
    place = location[1]!;
    text = location[2]!.trim();
  }
  final due = RegExp(r'^(截止|之前|前(?=\s|提交|交|完成|上传|报名))\s*|截止$');
  final deadline = due.hasMatch(text);
  if (deadline && end != null) return null;
  text = text.replaceAll(due, '').trim();
  if (text.isEmpty) return null;
  return QuickTask(text, start, time != null, end, deadline, place);
}

extension QuickEntry on _Home {
  Widget quickSuggestion() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: fields['name']!,
    builder: (_, input, child) {
      if (input.composing.isValid && !input.composing.isCollapsed) {
        return const SizedBox.shrink();
      }
      final parsed = parseQuickTask(
        input.text,
        now,
        selected: parseScheduleDate(value('date')),
      );
      if (parsed == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          key: const ValueKey('quick_schedule'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: blue.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt(parsed.title, 15, weight: 6),
              const SizedBox(height: 4),
              txt(parsed.preview, 13, color: blue, weight: 6),
              const SizedBox(height: 8),
              action('应用识别结果', () {
                PrismFeedback.selectionClick();
                refresh(() {
                  fields['name']!.text = parsed.title;
                  fields['date']!.text = ymd(parsed.start);
                  fields['time']!.text = parsed.timed ? hm(parsed.start) : '';
                  rangeMode = endEdited = parsed.end != null;
                  fields['endDate']!.text = rangeMode ? ymd(parsed.end!) : '';
                  fields['endTime']!.text = rangeMode ? hm(parsed.end!) : '';
                  draft['timeKind'] = parsed.deadline ? 'deadline' : 'event';
                  if (parsed.place.isNotEmpty)
                    fields['place']!.text = parsed.place;
                });
              }, enabled: !busy),
            ],
          ),
        ),
      );
    },
  );
}

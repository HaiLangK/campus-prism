part of 'main.dart';

const int _kScheduleMinYear = 1971;
const int _kScheduleMaxYear = 9999;
const int _kScheduleTotalMonths =
    (_kScheduleMaxYear - _kScheduleMinYear + 1) * 12;
bool _isScheduleDateInRange(DateTime date) =>
    date.year >= _kScheduleMinYear && date.year <= _kScheduleMaxYear;

({int year, int month}) _calendarYearMonthForPage(int page) {
  final clamped = page.clamp(0, _kScheduleTotalMonths - 1);
  return (year: _kScheduleMinYear + clamped ~/ 12, month: clamped % 12 + 1);
}

/// A single day cell in a Monday-first 6x7 calendar month grid.
class CalendarDayCell {
  final DateTime date;
  final bool inMonth;

  const CalendarDayCell({required this.date, required this.inMonth});
}

/// Staged or confirmed time choice returned by the time picker sheet.
class ScheduleTimeSelection {
  final bool allDay;
  final int hour;
  final int minute;

  const ScheduleTimeSelection({
    required this.allDay,
    required this.hour,
    required this.minute,
  });

  String get formatted => allDay ? '' : '${two(hour)}:${two(minute)}';
}

/// Strictly parses `YYYY-MM-DD`, rejecting calendar rollovers like `2026-02-30`.
DateTime? parseScheduleDate(String raw) {
  final s = raw.trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
  final parsed = DateTime.tryParse('$s 00:00');
  if (parsed == null || !_isScheduleDateInRange(parsed) || ymd(parsed) != s)
    return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// Strictly parses 24-hour `HH:mm` (`00:00`..`23:59`).
({int hour, int minute})? parseScheduleTime(String raw) {
  final s = raw.trim();
  if (!RegExp(r'^\d{2}:\d{2}$').hasMatch(s)) return null;
  final h = int.tryParse(s.substring(0, 2));
  final m = int.tryParse(s.substring(3, 5));
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return (hour: h, minute: m);
}

/// Shifts `(year, month)` by [deltaMonths], rolling across year boundaries.
DateTime shiftCalendarMonth(int year, int month, int deltaMonths) =>
    DateTime(year, month + deltaMonths, 1);

/// Builds a Monday-first 42-cell (6x7) month grid using calendar arithmetic.
List<CalendarDayCell> buildCalendarMonthGrid(int year, int month) {
  final first = DateTime(year, month, 1);
  final leading = first.weekday - DateTime.monday;
  return [
    for (int i = 0; i < 42; i++)
      (() {
        final d = DateTime(year, month, 1 - leading + i);
        return CalendarDayCell(
          date: d,
          inMonth: d.year == year && d.month == month,
        );
      })(),
  ];
}

/// Concise Chinese relative day label compared to [ref].
String scheduleDateRelativeLabel(DateTime date, DateTime ref) {
  final diff = difference(date, ref);
  if (diff == 0) return '今天';
  if (diff == 1) return '明天';
  if (diff == 2) return '后天';
  if (diff == -1) return '昨天';
  if (diff == -2) return '前天';
  if (diff > 2 && diff <= 30) return '$diff 天后';
  if (diff < -2 && diff >= -30) return '${-diff} 天前';
  return '';
}

/// Concise Chinese period label for a 24-hour [hour].
String scheduleTimePeriodLabel(int hour) {
  if (hour < 5) return '凌晨';
  if (hour < 12) return '上午';
  if (hour < 14) return '中午';
  if (hour < 18) return '下午';
  return '晚上';
}

/// Compact Chinese date display; includes year only when it differs from [ref].
String formatScheduleDateShort(DateTime date, DateTime ref) =>
    date.year == ref.year
    ? '${date.month}月${date.day}日'
    : '${date.year}年${date.month}月${date.day}日';

/// Full Chinese date + weekday preview label.
String formatScheduleDateFull(DateTime date) =>
    '${date.year}年${date.month}月${date.day}日 周${week[date.weekday - 1]}';

/// Only format complete digit strings. Partial edits and pasted ISO text
/// remain untouched so deleting a digit cannot change the other fields.
class ScheduleDigitsFormatter extends TextInputFormatter {
  final bool date;

  const ScheduleDigitsFormatter({required this.date});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (!newValue.composing.isCollapsed ||
        raw.length != (date ? 8 : 4) ||
        !RegExp(r'^\d+$').hasMatch(raw)) {
      return newValue;
    }
    final formatted = date
        ? '${raw.substring(0, 4)}-${raw.substring(4, 6)}-${raw.substring(6)}'
        : '${raw.substring(0, 2)}:${raw.substring(2)}';
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// A future task with every configured trigger already in the past will be
/// saved without an alarm. Offer a choice without changing the user's defaults.
List<int>? missedReminderLeads(
  Data item,
  Data config,
  String date,
  String time,
  DateTime now,
) {
  if (config['remindEnabled'] == false ||
      item['done'] == true ||
      item['cancelled'] == true)
    return null;
  final d = parseScheduleDate(date);
  final t = parseScheduleTime(time);
  if (d == null || t == null) return null;
  final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
  if (!at.isAfter(now)) return null;
  final leads =
      effectiveRemindLeads(item) ?? effectiveRemindLeads(config) ?? const [30];
  if (leads.isEmpty ||
      leads.any(
        (minutes) => at.subtract(Duration(minutes: minutes)).isAfter(now),
      ))
    return null;
  return leads;
}

extension ScheduleEditor on _Home {
  Widget reminderTimeHint() => ListenableBuilder(
    listenable: Listenable.merge([fields['date']!, fields['time']!]),
    builder: (context, _) {
      final leads = missedReminderLeads(
        draft,
        config,
        value('date'),
        value('time'),
        now,
      );
      if (leads == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt('提前提醒的时间已过，这次将不会收到提醒。', 13, color: coral),
            const SizedBox(height: 8),
            action(
              '加上准时提醒',
              () => refresh(() {
                draft['remindLeads'] = [0, ...leads];
                draft['remindMinutes'] = 0;
              }),
            ),
          ],
        ),
      );
    },
  );

  Widget scheduleEditor() => SchedulePickerSection(
    dateController: fields['date']!,
    timeController: fields['time']!,
    referenceNow: now,
    onChanged: () => refresh(suggestEnd),
  );
}

/// Flat Prism Chinese date & time selector backed by existing text controllers,
/// with custom modal sheets and an explicit inline keyboard fallback.
class SchedulePickerSection extends StatefulWidget {
  const SchedulePickerSection({
    super.key,
    required this.dateController,
    required this.timeController,
    this.referenceNow,
    this.onChanged,
  });

  final TextEditingController dateController;
  final TextEditingController timeController;
  final DateTime? referenceNow;
  final VoidCallback? onChanged;

  @override
  State<SchedulePickerSection> createState() => _SchedulePickerSectionState();
}

class _SchedulePickerSectionState extends State<SchedulePickerSection> {
  bool _showKeyboardInput = false;

  DateTime get _refNow => widget.referenceNow ?? DateTime.now();

  DateTime get _today {
    final n = _refNow;
    return DateTime(n.year, n.month, n.day);
  }

  List<double> _sheetDetents(BuildContext context, double baseHeight) {
    final h = MediaQuery.sizeOf(context).height;
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final wanted = baseHeight + (scale - 1.0).clamp(0.0, 0.8) * 90.0;
    final first = h > 0 ? (wanted / h).clamp(0.56, 0.88) : 0.72;
    return first >= 0.85 ? const [0.92] : [first, 0.92];
  }

  Future<void> _openDateSheet() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final today = _today;
    final initial = parseScheduleDate(widget.dateController.text) ?? today;
    final picked = await showFormSheet<DateTime>(
      context: context,
      props: SheetProps(detents: _sheetDetents(context, 575.0)),
      builder: (sheetCtx) => _ScheduleDateSheet(
        sheetContext: sheetCtx,
        initialDate: initial,
        today: today,
      ),
    );
    if (picked != null && mounted) {
      widget.dateController.text = ymd(picked);
      widget.onChanged?.call();
    }
  }

  Future<void> _openTimeSheet() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final raw = widget.timeController.text.trim();
    final parsed = parseScheduleTime(raw);
    final initialAllDay = raw.isEmpty;
    final initialHour = parsed?.hour ?? 9;
    final initialMinute = parsed?.minute ?? 0;
    final picked = await showFormSheet<ScheduleTimeSelection>(
      context: context,
      props: SheetProps(detents: _sheetDetents(context, 575.0)),
      builder: (sheetCtx) => _ScheduleTimeSheet(
        sheetContext: sheetCtx,
        initialAllDay: initialAllDay,
        initialHour: initialHour,
        initialMinute: initialMinute,
      ),
    );
    if (picked != null && mounted) {
      widget.timeController.text = picked.formatted;
      widget.onChanged?.call();
    }
  }

  Widget _fallbackField(
    BuildContext context, {
    required String fieldKey,
    required String label,
    required String hint,
    required TextEditingController controller,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: SurfaceLevel.block.colorOf(cs),
              borderRadius: BorderRadius.circular(12),
            ),
            child: TextField(
              key: ValueKey(fieldKey),
              controller: controller,
              onChanged: (_) => widget.onChanged?.call(),
              autocorrect: false,
              keyboardType: TextInputType.number,
              inputFormatters: [
                ScheduleDigitsFormatter(date: fieldKey == 'date'),
              ],
              style: TextStyle(color: cs.onSurface, fontSize: 15),
              decoration: InputDecoration(
                hintText: hint,
                border: const NoInputBorder(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _triggerCard({
    required Key cardKey,
    required String semanticsLabel,
    required String caption,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required Color fill,
    required Color border,
    required Color ink,
    required Color muted,
    required Color subtitleColor,
    required bool dark,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    label: semanticsLabel,
    child: ElasticPress(
      child: GestureDetector(
        key: cardKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: 0.75),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: dark ? .20 : .11),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Icon(icon, size: 13, color: accent),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                  ),
                  GlyphIcon(Glyphs.chevronForward, size: 14, color: muted),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final ink = cs.onSurface;
    final muted = cs.onSurfaceVariant;
    final blue = cs.primary;
    final coral = cs.error;
    final fill = SurfaceLevel.block.colorOf(cs);
    final hairline = cs.outlineVariant.withValues(alpha: dark ? .42 : .55);

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.dateController,
        widget.timeController,
      ]),
      builder: (ctx, _) {
        final today = _today;
        final rawDate = widget.dateController.text.trim();
        final parsedDate = parseScheduleDate(rawDate);
        final dateInvalid = rawDate.isNotEmpty && parsedDate == null;

        final String dateValue;
        final String dateSub;
        if (parsedDate != null) {
          dateValue = formatScheduleDateShort(parsedDate, today);
          final rel = scheduleDateRelativeLabel(parsedDate, today);
          final weekdayLabel = '周${week[parsedDate.weekday - 1]}';
          dateSub = rel.isNotEmpty ? '$weekdayLabel · $rel' : weekdayLabel;
        } else if (dateInvalid) {
          dateValue = rawDate;
          dateSub = '格式有误，点此重选';
        } else {
          dateValue = '选择日期';
          dateSub = '点按选择';
        }

        final rawTime = widget.timeController.text.trim();
        final parsedTime = parseScheduleTime(rawTime);
        final isAllDay = rawTime.isEmpty;
        final timeInvalid = rawTime.isNotEmpty && parsedTime == null;

        final String timeValue;
        final String timeSub;
        if (isAllDay) {
          timeValue = '全天';
          timeSub = '不限时刻';
        } else if (parsedTime != null) {
          timeValue = '${two(parsedTime.hour)}:${two(parsedTime.minute)}';
          timeSub = scheduleTimePeriodLabel(parsedTime.hour);
        } else {
          timeValue = rawTime;
          timeSub = '格式有误，点此重选';
        }

        final dateAccent = dateInvalid ? coral : blue;
        final timeAccent = timeInvalid
            ? coral
            : isAllDay
            ? muted
            : blue;

        final dateCard = _triggerCard(
          cardKey: const ValueKey('schedule_date_trigger'),
          semanticsLabel: '日期：$dateValue $dateSub',
          caption: '日期',
          value: dateValue,
          subtitle: dateSub,
          icon: Icons.calendar_today_rounded,
          accent: dateAccent,
          fill: dateInvalid ? coral.withValues(alpha: dark ? .14 : .08) : fill,
          border: dateInvalid ? coral.withValues(alpha: .42) : hairline,
          ink: dateInvalid ? coral : ink,
          muted: muted,
          subtitleColor: dateInvalid
              ? coral
              : parsedDate != null && difference(parsedDate, today) == 0
              ? blue
              : muted,
          dark: dark,
          onTap: _openDateSheet,
        );

        final timeCard = _triggerCard(
          cardKey: const ValueKey('schedule_time_trigger'),
          semanticsLabel: '时间：$timeValue $timeSub',
          caption: '时间 / 全天',
          value: timeValue,
          subtitle: timeSub,
          icon: isAllDay ? Icons.wb_sunny_outlined : Icons.schedule_rounded,
          accent: timeAccent,
          fill: timeInvalid ? coral.withValues(alpha: dark ? .14 : .08) : fill,
          border: timeInvalid ? coral.withValues(alpha: .42) : hairline,
          ink: timeInvalid ? coral : ink,
          muted: muted,
          subtitleColor: timeInvalid
              ? coral
              : !isAllDay
              ? blue
              : muted,
          dark: dark,
          onTap: _openTimeSheet,
        );

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: LayoutBuilder(
            builder: (layoutCtx, box) {
              final scale = MediaQuery.textScalerOf(layoutCtx).scale(1.0);
              final stackTargets =
                  box.maxWidth < 290 || (box.maxWidth / scale) < 245;

              final dateFieldWidget = _showKeyboardInput
                  ? _fallbackField(
                      layoutCtx,
                      fieldKey: 'date',
                      label: '日期',
                      hint: 'YYYY-MM-DD',
                      controller: widget.dateController,
                    )
                  : const SizedBox.shrink();
              final timeFieldWidget = _showKeyboardInput
                  ? _fallbackField(
                      layoutCtx,
                      fieldKey: 'time',
                      label: '时间',
                      hint: '全天',
                      controller: widget.timeController,
                    )
                  : const SizedBox.shrink();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (stackTargets) ...[
                    dateCard,
                    const SizedBox(height: 8),
                    timeCard,
                  ] else
                    Row(
                      children: [
                        Expanded(flex: 11, child: dateCard),
                        const SizedBox(width: 10),
                        Expanded(flex: 9, child: timeCard),
                      ],
                    ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      label: _showKeyboardInput ? '收起手动输入' : '手动输入日期与时间',
                      child: GestureDetector(
                        key: const ValueKey('schedule_keyboard_toggle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _showKeyboardInput = !_showKeyboardInput,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showKeyboardInput
                                    ? Icons.keyboard_hide_rounded
                                    : Icons.keyboard_rounded,
                                size: 15,
                                color: _showKeyboardInput ? blue : muted,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _showKeyboardInput ? '收起手动输入' : '手动输入日期/时间',
                                style: TextStyle(
                                  color: _showKeyboardInput ? blue : muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  _expandSurface(
                    context,
                    child: _showKeyboardInput
                        ? Padding(
                            key: const ValueKey('schedule_keyboard_fallback'),
                            padding: const EdgeInsets.only(top: 6),
                            child: stackTargets
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      dateFieldWidget,
                                      timeFieldWidget,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(flex: 3, child: dateFieldWidget),
                                      const SizedBox(width: 10),
                                      Expanded(flex: 2, child: timeFieldWidget),
                                    ],
                                  ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

Widget _scheduleSheetAction({
  required Key buttonKey,
  required String label,
  required ColorScheme scheme,
  required VoidCallback onTap,
  bool primary = false,
}) => Semantics(
  button: true,
  label: label,
  child: ElasticPress(
    child: GestureDetector(
      key: buttonKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
        decoration: BoxDecoration(
          color: primary
              ? scheme.primary
              : scheme.primary.withValues(alpha: .075),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: primary ? scheme.onPrimary : scheme.primary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
      ),
    ),
  ),
);

Widget _scheduleSheetHeader({
  required String title,
  required Key closeKey,
  required ColorScheme scheme,
  required VoidCallback onClose,
}) {
  final dark = scheme.brightness == Brightness.dark;
  final hairline = scheme.outlineVariant.withValues(alpha: dark ? .42 : .55);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: SheetDragHandle()),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ),
            Semantics(
              label: '关闭',
              button: true,
              child: GestureDetector(
                key: closeKey,
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .075),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    color: scheme.onSurfaceVariant,
                    size: 18,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      Container(height: 0.75, color: hairline),
    ],
  );
}

class _ScheduleDateSheet extends StatefulWidget {
  const _ScheduleDateSheet({
    required this.sheetContext,
    required this.initialDate,
    required this.today,
  });

  final BuildContext sheetContext;
  final DateTime initialDate;
  final DateTime today;

  @override
  State<_ScheduleDateSheet> createState() => _ScheduleDateSheetState();
}

class _ScheduleDateSheetState extends State<_ScheduleDateSheet> {
  late DateTime _selected;
  static const _pageCount = _kScheduleTotalMonths;
  late final PageController _pages;
  late int _page;
  final ScrollController _scrollController = ScrollController();

  int _pageOf(DateTime date) =>
      (date.year - _kScheduleMinYear) * 12 + date.month - 1;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialDate;
    _page = _pageOf(_selected);
    _pages = PageController(initialPage: _page, keepPage: false);
  }

  @override
  void dispose() {
    _pages.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _shiftMonth(int delta) {
    final target = _page + delta;
    if (target < 0 || target >= _pageCount) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(target);
      return;
    }
    _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 230),
      curve: Curves.easeOutCubic,
    );
  }

  void _selectDate(DateTime d) {
    final target = _pageOf(d);
    if (target < 0 || target >= _pageCount) return;
    _pages.jumpToPage(target);
    setState(() {
      _selected = d;
      _page = target;
    });
  }

  void _cancel() => Navigator.of(widget.sheetContext).pop<DateTime?>(null);

  void _confirm() => Navigator.of(widget.sheetContext).pop<DateTime>(_selected);

  Widget _buildMonthGridPage({
    required int pageIndex,
    required ColorScheme cs,
    required double cellHeight,
    required bool dark,
    required Color ink,
    required Color muted,
    required Color blue,
  }) {
    final ym = _calendarYearMonthForPage(pageIndex);
    final cells = buildCalendarMonthGrid(ym.year, ym.month);
    final isActivePage = pageIndex == _page;

    return Column(
      key: ValueKey('calendar_month_${ym.year}_${two(ym.month)}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int row = 0; row < 6; row++)
          Padding(
            padding: EdgeInsets.only(bottom: row < 5 ? 3 : 0),
            child: Row(
              children: [
                for (int col = 0; col < 7; col++)
                  Expanded(
                    child: (() {
                      final cell = cells[row * 7 + col];
                      final inRange = _isScheduleDateInRange(cell.date);
                      final isSelected =
                          inRange && difference(cell.date, _selected) == 0;
                      final isToday =
                          inRange && difference(cell.date, widget.today) == 0;
                      final dateId = ymd(cell.date);
                      final cellKey = isActivePage
                          ? ValueKey('calendar_day_$dateId')
                          : ValueKey('calendar_page_${pageIndex}_day_$dateId');
                      return Semantics(
                        button: true,
                        enabled: inRange,
                        selected: isSelected,
                        label:
                            '${cell.date.year}年${cell.date.month}月${cell.date.day}日${isToday ? " 今天" : ""}',
                        child: GestureDetector(
                          key: cellKey,
                          behavior: HitTestBehavior.opaque,
                          onTap: inRange ? () => _selectDate(cell.date) : null,
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            height: cellHeight,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? blue
                                  : isToday
                                  ? blue.withValues(alpha: dark ? .20 : .11)
                                  : null,
                              borderRadius: BorderRadius.circular(11),
                              border: !isSelected && isToday
                                  ? Border.all(color: blue, width: 1.25)
                                  : null,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${cell.date.day}',
                                    style: TextStyle(
                                      color: !inRange
                                          ? muted.withValues(alpha: .20)
                                          : isSelected
                                          ? cs.onPrimary
                                          : isToday
                                          ? blue
                                          : cell.inMonth
                                          ? ink
                                          : muted.withValues(alpha: .42),
                                      fontSize: 14,
                                      fontWeight: (isSelected || isToday)
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                                if (isToday) ...[
                                  const SizedBox(height: 2),
                                  Container(
                                    key: isActivePage
                                        ? const ValueKey('calendar_today_dot')
                                        : ValueKey(
                                            'calendar_page_${pageIndex}_today_dot',
                                          ),
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSelected ? cs.onPrimary : blue,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    })(),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final ink = cs.onSurface;
    final muted = cs.onSurfaceVariant;
    final blue = cs.primary;
    final fill = SurfaceLevel.block.colorOf(cs);
    final hairline = cs.outlineVariant.withValues(alpha: dark ? .42 : .55);
    final pad = MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final cellHeight = (36.0 + (textScale - 1.0).clamp(0.0, 0.8) * 10.0).clamp(
      36.0,
      46.0,
    );
    final rel = scheduleDateRelativeLabel(_selected, widget.today);
    final viewYear = _page ~/ 12 + _kScheduleMinYear;
    final viewMonth = _page % 12 + 1;

    final shortcuts = <(int, String, Key)>[
      (0, '今天', const ValueKey('date_shortcut_today')),
      (1, '明天', const ValueKey('date_shortcut_tomorrow')),
      (2, '后天', const ValueKey('date_shortcut_day_after')),
    ];

    return DefaultTextStyle(
      style: TextStyle(color: ink, fontSize: 15),
      child: Column(
        key: const ValueKey('schedule_date_sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _scheduleSheetHeader(
            title: '选择日期',
            closeKey: const ValueKey('date_sheet_close'),
            scheme: cs,
            onClose: _cancel,
          ),
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('date_sheet_scroll'),
              controller: _scrollController,
              primary: false,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('date_sheet_preview'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: hairline, width: 0.75),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatScheduleDateFull(_selected),
                          style: TextStyle(
                            color: ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                        if (rel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: blue.withValues(alpha: dark ? .20 : .12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              rel,
                              style: TextStyle(
                                color: blue,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (int i = 0; i < shortcuts.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: (() {
                            final (offset, label, key) = shortcuts[i];
                            final target = DateTime(
                              widget.today.year,
                              widget.today.month,
                              widget.today.day + offset,
                            );
                            final active = difference(_selected, target) == 0;
                            return Semantics(
                              button: true,
                              selected: active,
                              label: label,
                              child: ElasticPress(
                                child: GestureDetector(
                                  key: key,
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _selectDate(target),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? blue
                                          : blue.withValues(
                                              alpha: dark ? .14 : .075,
                                            ),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          label,
                                          style: TextStyle(
                                            color: active ? cs.onPrimary : ink,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          })(),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: '上个月',
                        child: ElasticPress(
                          child: GestureDetector(
                            key: const ValueKey('date_prev_month'),
                            behavior: HitTestBehavior.opaque,
                            onTap: _page == 0 ? null : () => _shiftMonth(-1),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: fill,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.chevron_left_rounded,
                                color: ink,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$viewYear年$viewMonth月',
                              key: const ValueKey('date_month_label'),
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: '下个月',
                        child: ElasticPress(
                          child: GestureDetector(
                            key: const ValueKey('date_next_month'),
                            behavior: HitTestBehavior.opaque,
                            onTap: _page == _pageCount - 1
                                ? null
                                : () => _shiftMonth(1),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: fill,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                color: ink,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (int i = 0; i < 7; i++)
                        Expanded(
                          child: Center(
                            child: Text(
                              week[i],
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: cellHeight * 6 + 15,
                    child: PageView.builder(
                      key: const ValueKey('date_calendar_pager'),
                      controller: _pages,
                      itemCount: _pageCount,
                      onPageChanged: (index) => setState(() => _page = index),
                      itemBuilder: (_, index) => _buildMonthGridPage(
                        pageIndex: index,
                        cs: cs,
                        cellHeight: cellHeight,
                        dark: dark,
                        ink: ink,
                        muted: muted,
                        blue: blue,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: hairline, width: 0.75)),
            ),
            padding: EdgeInsets.fromLTRB(16, 10, 16, pad.bottom + 14),
            child: Row(
              children: [
                Expanded(
                  child: _scheduleSheetAction(
                    buttonKey: const ValueKey('date_sheet_cancel'),
                    label: '取消',
                    scheme: cs,
                    onTap: _cancel,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _scheduleSheetAction(
                    buttonKey: const ValueKey('date_sheet_confirm'),
                    label: '确定',
                    scheme: cs,
                    primary: true,
                    onTap: _confirm,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The scroll position can be negative. Only expose normalized indices
/// to accessibility services, and build just the visible rows.
class _CyclicWheelItems extends ListWheelChildDelegate {
  final int count;
  final IndexedWidgetBuilder builder;
  _CyclicWheelItems(this.count, this.builder);
  @override
  int? get estimatedChildCount => null;
  @override
  int trueIndexOf(int index) => index % count;
  @override
  Widget build(BuildContext context, int index) => IndexedSemantics(
    index: trueIndexOf(index),
    child: builder(context, index),
  );
  @override
  bool shouldRebuild(covariant _CyclicWheelItems oldDelegate) =>
      count != oldDelegate.count || builder != oldDelegate.builder;
}

class _ScheduleTimeSheet extends StatefulWidget {
  const _ScheduleTimeSheet({
    required this.sheetContext,
    required this.initialAllDay,
    required this.initialHour,
    required this.initialMinute,
  });

  final BuildContext sheetContext;
  final bool initialAllDay;
  final int initialHour;
  final int initialMinute;

  @override
  State<_ScheduleTimeSheet> createState() => _ScheduleTimeSheetState();
}

class _ScheduleTimeSheetState extends State<_ScheduleTimeSheet> {
  static const _quickMinutes = [0, 15, 30, 45];
  late bool _allDay;
  late int _hour;
  late int _minute;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _allDay = widget.initialAllDay;
    _hour = widget.initialHour.clamp(0, 23);
    _minute = widget.initialMinute.clamp(0, 59);
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _setAllDay(bool value) {
    // Stop the ballistic simulation before the mode changes.
    for (final c in [_hourController, _minuteController]) {
      if (c.hasClients) c.jumpToItem(c.selectedItem);
    }
    setState(() => _allDay = value);
  }

  void _quickMinute(int value) {
    if (_minuteController.hasClients) {
      final index = _minuteController.selectedItem;
      _minuteController.jumpToItem(index - index % 60 + value);
    }
    _onMinuteChanged(value);
  }

  void _onHourChanged(int index) {
    final next = index.clamp(0, 23);
    if (_hour != next || _allDay) {
      PrismFeedback.selectionClick();
      setState(() {
        _hour = next;
        _allDay = false;
      });
    }
  }

  void _onMinuteChanged(int index) {
    final next = index.clamp(0, 59);
    if (_minute != next || _allDay) {
      PrismFeedback.selectionClick();
      setState(() {
        _minute = next;
        _allDay = false;
      });
    }
  }

  void _cancel() =>
      Navigator.of(widget.sheetContext).pop<ScheduleTimeSelection?>(null);

  void _confirm() => Navigator.of(
    widget.sheetContext,
  ).pop(ScheduleTimeSelection(allDay: _allDay, hour: _hour, minute: _minute));

  Widget _buildWheel({
    required Key wheelKey,
    required String semanticsLabel,
    required FixedExtentScrollController controller,
    required int count,
    required int selectedValue,
    required double itemExtent,
    required ValueChanged<int> onSelectedItemChanged,
    required Color accent,
    required Color ink,
    required Color muted,
    required bool dimmed,
  }) => Semantics(
    label: semanticsLabel,
    child: ListWheelScrollView.useDelegate(
      key: wheelKey,
      controller: controller,
      itemExtent: itemExtent,
      diameterRatio: 1.55,
      perspective: 0.0025,
      squeeze: 1.06,
      overAndUnderCenterOpacity: 0.52,
      physics: const FixedExtentScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      ),
      onSelectedItemChanged: onSelectedItemChanged,
      childDelegate: _CyclicWheelItems(count, (_, rawIndex) {
        final index = rawIndex % count;
        final isSelected = index == selectedValue;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (controller.hasClients) controller.jumpToItem(rawIndex);
            onSelectedItemChanged(index);
          },
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                two(index),
                style: TextStyle(
                  color: isSelected ? (dimmed ? ink : accent) : muted,
                  fontSize: isSelected ? 21 : 17,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  height: 1.1,
                ),
              ),
            ),
          ),
        );
      }),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final ink = cs.onSurface;
    final muted = cs.onSurfaceVariant;
    final blue = cs.primary;
    final fill = SurfaceLevel.block.colorOf(cs);
    final hairline = cs.outlineVariant.withValues(alpha: dark ? .42 : .55);
    final pad = MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final itemExtent = (42.0 + (textScale - 1.0).clamp(0.0, 0.8) * 8.0).clamp(
      42.0,
      48.0,
    );
    final wheelHeight = itemExtent * 4.2;

    return DefaultTextStyle(
      style: TextStyle(color: ink, fontSize: 15),
      child: Column(
        key: const ValueKey('schedule_time_sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _scheduleSheetHeader(
            title: '选择时间',
            closeKey: const ValueKey('time_sheet_close'),
            scheme: cs,
            onClose: _cancel,
          ),
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('time_sheet_scroll'),
              controller: _scrollController,
              primary: false,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('time_sheet_preview'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: hairline, width: 0.75),
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _allDay ? '全天' : '${two(_hour)}:${two(_minute)}',
                          style: TextStyle(
                            color: _allDay ? ink : blue,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: _allDay ? 0 : 0.6,
                            height: 1.25,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (_allDay ? muted : blue).withValues(
                              alpha: dark ? .20 : .11,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _allDay
                                ? '滑动或点选指定时刻'
                                : '${scheduleTimePeriodLabel(_hour)} · 24小时制',
                            style: TextStyle(
                              color: _allDay ? muted : blue,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentedControl<bool>(
                    key: const ValueKey('time_mode_selector'),
                    segments: const [(false, '指定时刻'), (true, '全天')],
                    value: _allDay,
                    onChanged: _setAllDay,
                  ),
                  const SizedBox(height: 12),
                  // Isolate wheel drags from the parent SnapSheetRoute dismiss gesture.
                  NotificationListener<ScrollNotification>(
                    onNotification: (_) => true,
                    child: GestureDetector(
                      key: const ValueKey('time_wheels_area'),
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (_) {},
                      onVerticalDragUpdate: (_) {},
                      onVerticalDragEnd: (_) {},
                      child: AnimatedOpacity(
                        duration: motionTime(context, 180),
                        opacity: _allDay ? 0.74 : 1.0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: hairline, width: 0.75),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '时 (00–23)',
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  Expanded(
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '分 (00–59)',
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: wheelHeight,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    IgnorePointer(
                                      child: Container(
                                        height: itemExtent,
                                        decoration: BoxDecoration(
                                          color: blue.withValues(
                                            alpha: dark ? .18 : .10,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: blue.withValues(
                                              alpha: dark ? .32 : .20,
                                            ),
                                            width: 0.75,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _buildWheel(
                                            wheelKey: const ValueKey(
                                              'time_wheel_hour',
                                            ),
                                            semanticsLabel: '小时滚轮',
                                            controller: _hourController,
                                            count: 24,
                                            selectedValue: _hour,
                                            itemExtent: itemExtent,
                                            onSelectedItemChanged:
                                                _onHourChanged,
                                            accent: blue,
                                            ink: ink,
                                            muted: muted,
                                            dimmed: _allDay,
                                          ),
                                        ),
                                        SizedBox(
                                          width: 24,
                                          child: Center(
                                            child: Text(
                                              ':',
                                              style: TextStyle(
                                                color: _allDay ? muted : blue,
                                                fontSize: 22,
                                                fontWeight: FontWeight.w700,
                                                height: 1.0,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: _buildWheel(
                                            wheelKey: const ValueKey(
                                              'time_wheel_minute',
                                            ),
                                            semanticsLabel: '分钟滚轮',
                                            controller: _minuteController,
                                            count: 60,
                                            selectedValue: _minute,
                                            itemExtent: itemExtent,
                                            onSelectedItemChanged:
                                                _onMinuteChanged,
                                            accent: blue,
                                            ink: ink,
                                            muted: muted,
                                            dimmed: _allDay,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      top: 0,
                                      height: itemExtent * 0.85,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                fill,
                                                fill.withValues(alpha: 0),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      height: itemExtent * 0.85,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.bottomCenter,
                                              end: Alignment.topCenter,
                                              colors: [
                                                fill,
                                                fill.withValues(alpha: 0),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    key: const ValueKey('time_quick_minutes'),
                    children: [
                      Text(
                        '分钟',
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (int i = 0; i < _quickMinutes.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: (() {
                            final m = _quickMinutes[i];
                            final label = two(m);
                            final active = !_allDay && _minute == m;
                            return Semantics(
                              button: true,
                              selected: active,
                              label: '$label 分',
                              child: ElasticPress(
                                child: GestureDetector(
                                  key: ValueKey('time_quick_$label'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _quickMinute(m),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 40,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 7,
                                      horizontal: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? blue
                                          : blue.withValues(
                                              alpha: dark ? .14 : .075,
                                            ),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          label,
                                          style: TextStyle(
                                            color: active ? cs.onPrimary : ink,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          })(),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: hairline, width: 0.75)),
            ),
            padding: EdgeInsets.fromLTRB(16, 10, 16, pad.bottom + 14),
            child: Row(
              children: [
                Expanded(
                  child: _scheduleSheetAction(
                    buttonKey: const ValueKey('time_sheet_cancel'),
                    label: '取消',
                    scheme: cs,
                    onTap: _cancel,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _scheduleSheetAction(
                    buttonKey: const ValueKey('time_sheet_confirm'),
                    label: '确定',
                    scheme: cs,
                    primary: true,
                    onTap: _confirm,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

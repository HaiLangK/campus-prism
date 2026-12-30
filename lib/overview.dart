part of 'main.dart';

const double _kPi = 3.1415926535897932;
const double _kTwoPi = 6.2831853071795865;

class DayDensity {
  final int pending;
  final int overdue;
  final int done;

  const DayDensity({this.pending = 0, this.overdue = 0, this.done = 0});

  int get total => pending + done;
  bool get hasItems => total > 0;

  /// Density level for calendar indicator dots:
  /// 0 = empty, 1 = 1 pending (or completed-only), 2 = 2..3 pending, 3 = 4+ pending.
  int get level => pending == 0
      ? (done > 0 ? 1 : 0)
      : pending == 1
      ? 1
      : pending <= 3
      ? 2
      : 3;
}

enum TimeBucket { morning, afternoon, evening, allDay }

TimeBucket bucketForTask(Task t) {
  if (!t.timed) return TimeBucket.allDay;
  final h = t.at.hour;
  if (h < 12) return TimeBucket.morning;
  if (h < 18) return TimeBucket.afternoon;
  return TimeBucket.evening;
}

TimeBucket bucketForHour(int hour) {
  if (hour < 12) return TimeBucket.morning;
  if (hour < 18) return TimeBucket.afternoon;
  return TimeBucket.evening;
}

String bucketLabel(TimeBucket bucket) => switch (bucket) {
  TimeBucket.morning => '上午',
  TimeBucket.afternoon => '下午',
  TimeBucket.evening => '晚上',
  TimeBucket.allDay => '全天',
};

String bucketRangeHint(TimeBucket bucket) => switch (bucket) {
  TimeBucket.morning => '00:00–12:00',
  TimeBucket.afternoon => '12:00–18:00',
  TimeBucket.evening => '18:00–24:00',
  TimeBucket.allDay => '不限时刻',
};

sealed class TimelineEntry {
  const TimelineEntry();
}

class TimelineHeader extends TimelineEntry {
  final TimeBucket bucket;
  final int count;
  final int pendingCount;

  const TimelineHeader(this.bucket, this.count, this.pendingCount);
}

class TimelineTask extends TimelineEntry {
  final Task task;
  final TimeBucket bucket;
  final bool isFirstInBucket;
  final bool isLastInBucket;

  const TimelineTask(
    this.task, {
    required this.bucket,
    required this.isFirstInBucket,
    required this.isLastInBucket,
  });
}

List<TimelineEntry> buildTimelineEntries(List<Task> tasks) {
  final grouped = <TimeBucket, List<Task>>{
    TimeBucket.morning: [],
    TimeBucket.afternoon: [],
    TimeBucket.evening: [],
    TimeBucket.allDay: [],
  };
  for (final t in tasks) {
    grouped[bucketForTask(t)]!.add(t);
  }
  final out = <TimelineEntry>[];
  for (final bucket in TimeBucket.values) {
    final list = grouped[bucket]!;
    if (list.isEmpty) continue;
    final pending = list.where((t) => !t.done).length;
    out.add(TimelineHeader(bucket, list.length, pending));
    for (var i = 0; i < list.length; i++) {
      out.add(
        TimelineTask(
          list[i],
          bucket: bucket,
          isFirstInBucket: i == 0,
          isLastInBucket: i == list.length - 1,
        ),
      );
    }
  }
  return out;
}

String greetingForHour(int hour) {
  if (hour < 5) return '夜深了';
  if (hour < 9) return '早上好';
  if (hour < 12) return '上午好';
  if (hour < 14) return '中午好';
  if (hour < 18) return '下午好';
  return '晚上好';
}

String todaySummaryLine({
  required int todayDue,
  required int todayDone,
  required int soonDue,
  required int overdue,
}) {
  if (todayDue > 0) {
    final parts = ['今日 $todayDue 项待办'];
    if (overdue > 0) {
      parts.add('$overdue 项逾期');
    } else if (todayDone > 0) {
      parts.add('已完成 $todayDone 项');
    }
    return parts.join(' · ');
  }
  if (todayDone > 0) {
    return overdue > 0
        ? '今日 $todayDone 项已完成 · $overdue 项逾期'
        : '今日 $todayDone 项已全部完成';
  }
  if (overdue > 0) {
    return '今日暂无新安排 · $overdue 项逾期待处理';
  }
  if (soonDue > 0) {
    return '今日暂无待办 · 7 天内有 $soonDue 项';
  }
  return '今日暂无安排，轻松一下';
}

/// Floor-divided Monday-aligned week index relative to [ref]'s week (0 = this week).
int weekIndexForDay(int dayOffset, DateTime ref) {
  final shifted = dayOffset + (ref.weekday - 1);
  return shifted >= 0 ? shifted ~/ 7 : -((-shifted + 6) ~/ 7);
}

/// Day offset of Monday for [weekIndex] relative to [ref].
int weekStartDayOffset(int weekIndex, DateTime ref) =>
    weekIndex * 7 - (ref.weekday - 1);

/// Month index relative to [ref]'s year/month (0 = ref's month).
int monthIndexForDate(DateTime date, DateTime ref) =>
    (date.year - ref.year) * 12 + (date.month - ref.month);

/// First day of the month at [monthIndex] relative to [ref].
DateTime monthStartForIndex(int monthIndex, DateTime ref) =>
    DateTime(ref.year, ref.month + monthIndex, 1);

class MonthCellInfo {
  final int dayOffset;
  final DateTime date;
  final bool inMonth;

  const MonthCellInfo({
    required this.dayOffset,
    required this.date,
    required this.inMonth,
  });
}

/// Builds a Monday-aligned calendar grid (4, 5, or 6 rows of 7 days) for [monthIndex].
List<MonthCellInfo> buildMonthGrid(int monthIndex, DateTime ref) {
  final first = monthStartForIndex(monthIndex, ref);
  final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
  final leading = first.weekday - 1;
  final totalCells = ((leading + daysInMonth + 6) ~/ 7) * 7;
  final startOffset = difference(first, ref) - leading;
  final cells = <MonthCellInfo>[];
  for (var i = 0; i < totalCells; i++) {
    final offset = startOffset + i;
    final dt = DateTime(ref.year, ref.month, ref.day + offset);
    cells.add(
      MonthCellInfo(
        dayOffset: offset,
        date: dt,
        inMonth: dt.year == first.year && dt.month == first.month,
      ),
    );
  }
  return cells;
}

/// True when [t] is an active, unfinished, timed task starting/due within [window] from [now].
bool isImminentTask(
  Task t,
  DateTime now, {
  Duration window = const Duration(minutes: 60),
}) {
  if (!t.active || t.done || !t.timed) return false;
  final diff = t.at.difference(now);
  return !diff.isNegative && diff <= window;
}

/// Picks the next upcoming unfinished task scheduled for today relative to [now].
/// Prefers the earliest timed task with `at >= now`, falling back to today's first unfinished all-day task.
Task? nextUpcomingTodayTask(Iterable<Task> activeTasks, DateTime now) {
  Task? earliestTimed;
  Task? firstAllDay;
  for (final t in activeTasks) {
    if (!t.active || t.done) continue;
    if (difference(t.at, now) != 0) continue;
    if (t.timed) {
      if (t.at.isBefore(now)) continue;
      if (earliestTimed == null ||
          t.at.isBefore(earliestTimed.at) ||
          (t.at.isAtSameMomentAs(earliestTimed.at) &&
              t.timeKind == 'deadline' &&
              earliestTimed.timeKind != 'deadline')) {
        earliestTimed = t;
      }
    } else if (firstAllDay == null) {
      firstAllDay = t;
    }
  }
  return earliestTimed ?? firstAllDay;
}

String formatRelativeCountdown(DateTime target, DateTime now) {
  final secs = target.difference(now).inSeconds;
  if (secs <= 0) return '现在';
  final mins = (secs + 59) ~/ 60;
  if (mins < 60) return '$mins分钟后';
  final hours = mins ~/ 60;
  final rem = mins % 60;
  return rem == 0 ? '$hours小时后' : '$hours小时$rem分后';
}

String nextUpcomingTodaySummary(Task task, DateTime now) {
  if (!task.timed) return '下一项 · 全天 ${task.name}';
  final prefix = isImminentTask(task, now) ? '即将' : '下一项';
  return '$prefix · ${task.time} ${task.name} · ${formatRelativeCountdown(task.at, now)}';
}

enum CurrentTimeAnchorKind { beforeHeader, beforeTask, afterTask }

class CurrentTimePlacement {
  final CurrentTimeAnchorKind kind;
  final TimeBucket? bucket;
  final String? taskId;
  final DateTime time;

  const CurrentTimePlacement._({
    required this.kind,
    required this.time,
    this.bucket,
    this.taskId,
  });

  const CurrentTimePlacement.beforeHeader(TimeBucket bucket, DateTime time)
    : this._(
        kind: CurrentTimeAnchorKind.beforeHeader,
        bucket: bucket,
        time: time,
      );

  const CurrentTimePlacement.beforeTask(String taskId, DateTime time)
    : this._(
        kind: CurrentTimeAnchorKind.beforeTask,
        taskId: taskId,
        time: time,
      );

  const CurrentTimePlacement.afterTask(String taskId, DateTime time)
    : this._(kind: CurrentTimeAnchorKind.afterTask, taskId: taskId, time: time);
}

/// Computes the exact anchor for the current-time line within today's visible timeline tasks.
CurrentTimePlacement? resolveCurrentTimePlacement(
  List<Task> visible,
  DateTime now,
) {
  if (visible.isEmpty) return null;
  final grouped = <TimeBucket, List<Task>>{
    TimeBucket.morning: [],
    TimeBucket.afternoon: [],
    TimeBucket.evening: [],
    TimeBucket.allDay: [],
  };
  for (final t in visible) {
    grouped[bucketForTask(t)]!.add(t);
  }

  final nowBucket = bucketForHour(now.hour);
  final inCurrent = grouped[nowBucket]!;
  if (inCurrent.isNotEmpty) {
    Task? lastPastPending;
    for (final t in inCurrent) {
      if (!t.done) {
        if (!t.at.isBefore(now)) {
          return CurrentTimePlacement.beforeTask(t.id, now);
        }
        lastPastPending = t;
      }
    }
    if (lastPastPending != null) {
      return CurrentTimePlacement.afterTask(lastPastPending.id, now);
    }
    for (final t in inCurrent) {
      if (!t.at.isBefore(now)) {
        return CurrentTimePlacement.beforeTask(t.id, now);
      }
    }
    return CurrentTimePlacement.afterTask(inCurrent.last.id, now);
  }

  // Current bucket is empty: anchor before the first later timed bucket, else before allDay, else after last earlier timed task.
  final timedOrder = const [
    TimeBucket.morning,
    TimeBucket.afternoon,
    TimeBucket.evening,
  ];
  final nowIdx = timedOrder.indexOf(nowBucket);
  for (var i = nowIdx + 1; i < timedOrder.length; i++) {
    if (grouped[timedOrder[i]]!.isNotEmpty) {
      return CurrentTimePlacement.beforeHeader(timedOrder[i], now);
    }
  }
  if (grouped[TimeBucket.allDay]!.isNotEmpty) {
    return CurrentTimePlacement.beforeHeader(TimeBucket.allDay, now);
  }
  for (var i = nowIdx - 1; i >= 0; i--) {
    final list = grouped[timedOrder[i]]!;
    if (list.isNotEmpty) {
      return CurrentTimePlacement.afterTask(list.last.id, now);
    }
  }
  return CurrentTimePlacement.afterTask(visible.last.id, now);
}

class TaskSubtask {
  final String title;
  final bool done;

  const TaskSubtask({required this.title, required this.done});
}

class TaskRowMeta {
  final String? repeat;
  final String? repeatLabel;
  final List<TaskSubtask> subtasks;
  final int? tagColor;
  final String? tagIcon;

  const TaskRowMeta({
    this.repeat,
    this.repeatLabel,
    this.subtasks = const [],
    this.tagColor,
    this.tagIcon,
  });

  int get subtasksDone {
    var count = 0;
    for (final s in subtasks) {
      if (s.done) count++;
    }
    return count;
  }

  int get subtasksTotal => subtasks.length;

  TaskSubtask? get nextPendingSubtask {
    for (final s in subtasks) {
      if (!s.done) return s;
    }
    return null;
  }

  bool get hasMetadata =>
      repeatLabel != null ||
      subtasks.isNotEmpty ||
      tagColor != null ||
      tagIcon != null;
}

String? repeatRuleLabel(Object? raw) {
  if (raw is! String) return null;
  return switch (raw.trim().toLowerCase()) {
    'daily' => '每天',
    'weekly' => '每周',
    'monthly' => '每月',
    'custom' => '自定义重复',
    _ => null,
  };
}

TaskRowMeta parseTaskRowMeta(Task t) {
  final rawRepeat = t.data['repeat'];
  final normRepeat = rawRepeat is String
      ? rawRepeat.trim().toLowerCase()
      : null;
  final repLabel = repeatRuleLabel(normRepeat);

  final rawSubtasks = t.data['subtasks'];
  final subs = <TaskSubtask>[];
  if (rawSubtasks is List) {
    for (final item in rawSubtasks) {
      if (item is Map) {
        final title = (item['title'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        subs.add(TaskSubtask(title: title, done: item['done'] == true));
      }
    }
  }

  final rawColor = t.data['tagColor'];
  final colorInt = rawColor is int ? rawColor : null;

  final rawIcon = t.data['tagIcon'];
  final iconStr = rawIcon is String && rawIcon.trim().isNotEmpty
      ? rawIcon.trim()
      : null;

  return TaskRowMeta(
    repeat: repLabel != null ? normRepeat : null,
    repeatLabel: repLabel,
    subtasks: subs,
    tagColor: colorInt,
    tagIcon: iconStr,
  );
}

class _ProgressRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  const _ProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0) return;

    final sweep = _kTwoPi * clamped;
    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -_kPi / 2,
      sweep,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _AnimatedProgressRing extends StatelessWidget {
  final double progress;
  final int percent;
  final bool empty;
  final double size;
  final double strokeWidth;
  final Color accent;
  final Color trackColor;
  final Color fillColor;
  final Color muted;
  final String semanticLabel;

  const _AnimatedProgressRing({
    super.key,
    required this.progress,
    required this.percent,
    required this.empty,
    required this.size,
    required this.strokeWidth,
    required this.accent,
    required this.trackColor,
    required this.fillColor,
    required this.muted,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: fillColor),
      child: SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          duration: motionTime(context, 340),
          curve: Curves.easeOutCubic,
          tween: Tween(end: progress.clamp(0.0, 1.0)),
          builder: (_, value, child) => CustomPaint(
            painter: _ProgressRingPainter(
              progress: value,
              trackColor: trackColor,
              progressColor: accent,
              strokeWidth: strokeWidth,
            ),
            child: child,
          ),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(strokeWidth + 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  empty ? '—' : '$percent%',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    color: empty ? muted : accent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ExpandableCalendar extends StatefulWidget {
  final int selectedDay;
  final DateTime refDate;
  final DayDensity Function(int) densityAt;
  final bool hideCompleted;
  final bool compact;
  final ValueChanged<int> onSelectDay;
  final VoidCallback onJumpToday;
  final VoidCallback onToggleHide;
  final bool dark;
  final bool hasWall;
  final bool monochrome;
  final ColorScheme scheme;
  final Color blue;
  final Color ink;
  final Color muted;
  final Color coral;
  final Color green;
  final Color base;

  const _ExpandableCalendar({
    required this.selectedDay,
    required this.refDate,
    required this.densityAt,
    required this.hideCompleted,
    required this.compact,
    required this.onSelectDay,
    required this.onJumpToday,
    required this.onToggleHide,
    required this.dark,
    required this.hasWall,
    required this.monochrome,
    required this.scheme,
    required this.blue,
    required this.ink,
    required this.muted,
    required this.coral,
    required this.green,
    required this.base,
  });

  @override
  State<_ExpandableCalendar> createState() => _ExpandableCalendarState();
}

class _ExpandableCalendarState extends State<_ExpandableCalendar> {
  // The parent tab stores vertical pixels in PageStorage. Never restore those
  // as week/month indices. The selected date determines each initial page.
  static const int _centerPage = 1000;
  bool _expanded = false;
  PageController? _weekController;
  PageController? _monthController;
  late int _currentWeekPage;
  late int _currentMonthPage;
  int? _weekProgrammaticTarget;
  int? _monthProgrammaticTarget;
  Offset? _pointerDownPos;
  bool _dragTriggered = false;
  double _handleDragDy = 0;

  DateTime get _selectedDate => DateTime(
    widget.refDate.year,
    widget.refDate.month,
    widget.refDate.day + widget.selectedDay,
  );

  int get _viewedMonthIndex => _currentMonthPage - _centerPage;

  @override
  void initState() {
    super.initState();
    _currentWeekPage =
        _centerPage + weekIndexForDay(widget.selectedDay, widget.refDate);
    _currentMonthPage =
        _centerPage + monthIndexForDate(_selectedDate, widget.refDate);
    _weekController = PageController(
      keepPage: false,
      initialPage: _currentWeekPage,
    );
  }

  @override
  void didUpdateWidget(covariant _ExpandableCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wantedWeekPage =
        _centerPage + weekIndexForDay(widget.selectedDay, widget.refDate);
    if (wantedWeekPage != _currentWeekPage) {
      _currentWeekPage = wantedWeekPage;
      final ctrl = _weekController;
      if (!_expanded && ctrl != null && ctrl.hasClients) {
        final livePage = ctrl.page?.round() ?? wantedWeekPage;
        if (MediaQuery.disableAnimationsOf(context) ||
            (wantedWeekPage - livePage).abs() > 4) {
          _weekProgrammaticTarget = null;
          ctrl.jumpToPage(wantedWeekPage);
        } else {
          _weekProgrammaticTarget = wantedWeekPage;
          ctrl
              .animateToPage(
                wantedWeekPage,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
              )
              .whenComplete(() {
                if (mounted && _weekProgrammaticTarget == wantedWeekPage) {
                  _weekProgrammaticTarget = null;
                }
              });
        }
      }
    }

    if (oldWidget.selectedDay != widget.selectedDay ||
        difference(oldWidget.refDate, widget.refDate) != 0) {
      final wantedMonthPage =
          _centerPage + monthIndexForDate(_selectedDate, widget.refDate);
      if (wantedMonthPage != _currentMonthPage) {
        _animateMonthTo(wantedMonthPage);
      }
    }
  }

  @override
  void dispose() {
    _weekController?.dispose();
    _monthController?.dispose();
    super.dispose();
  }

  void _animateMonthTo(int targetPage) {
    _currentMonthPage = targetPage;
    final ctrl = _monthController;
    if (!_expanded || ctrl == null || !ctrl.hasClients) return;
    final livePage = ctrl.page?.round() ?? targetPage;
    if (MediaQuery.disableAnimationsOf(context) ||
        (targetPage - livePage).abs() > 3) {
      _monthProgrammaticTarget = null;
      ctrl.jumpToPage(targetPage);
    } else {
      _monthProgrammaticTarget = targetPage;
      ctrl
          .animateToPage(
            targetPage,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (mounted && _monthProgrammaticTarget == targetPage) {
              _monthProgrammaticTarget = null;
            }
          });
    }
  }

  void _setExpanded(bool next) {
    if (_expanded == next) return;
    PrismFeedback.selectionClick();
    setState(() {
      _expanded = next;
      if (next) {
        _currentMonthPage =
            _centerPage + monthIndexForDate(_selectedDate, widget.refDate);
        _monthProgrammaticTarget = null;
        _monthController?.dispose();
        _monthController = PageController(
          keepPage: false,
          initialPage: _currentMonthPage,
        );
      } else {
        _currentWeekPage =
            _centerPage + weekIndexForDay(widget.selectedDay, widget.refDate);
        _weekProgrammaticTarget = null;
        _weekController?.dispose();
        _weekController = PageController(
          keepPage: false,
          initialPage: _currentWeekPage,
        );
      }
    });
  }

  void _onWeekPageChanged(int page) {
    if (_weekProgrammaticTarget != null) {
      if (page == _weekProgrammaticTarget) {
        _weekProgrammaticTarget = null;
      }
      return;
    }
    if (page == _currentWeekPage) return;
    final deltaWeeks = page - _currentWeekPage;
    _currentWeekPage = page;
    widget.onSelectDay(widget.selectedDay + deltaWeeks * 7);
  }

  void _onMonthPageChanged(int page) {
    if (_monthProgrammaticTarget != null) {
      if (page == _monthProgrammaticTarget) {
        _monthProgrammaticTarget = null;
      }
      return;
    }
    if (page == _currentMonthPage) return;
    setState(() => _currentMonthPage = page);
  }

  void _stepPrev() {
    if (_expanded) {
      final next = _currentMonthPage - 1;
      setState(() => _animateMonthTo(next));
    } else {
      widget.onSelectDay(widget.selectedDay - 7);
    }
  }

  void _stepNext() {
    if (_expanded) {
      final next = _currentMonthPage + 1;
      setState(() => _animateMonthTo(next));
    } else {
      widget.onSelectDay(widget.selectedDay + 7);
    }
  }

  void _handleJumpToday() {
    if (_expanded && _viewedMonthIndex != 0) {
      setState(() => _animateMonthTo(_centerPage));
    }
    widget.onJumpToday();
  }

  Widget _densityDots(
    DayDensity density,
    bool selected, {
    bool mutedCell = false,
  }) {
    final level = density.level;
    if (level == 0) return const SizedBox.shrink();
    final Color baseColor;
    if (selected) {
      baseColor = widget.scheme.onPrimary.withValues(
        alpha: density.pending > 0 ? .95 : .65,
      );
    } else if (density.overdue > 0) {
      baseColor = widget.coral;
    } else if (density.pending > 0) {
      baseColor = widget.blue;
    } else {
      baseColor = widget.monochrome
          ? widget.muted
          : widget.green.withValues(alpha: .78);
    }
    final dotColor = mutedCell && !selected
        ? baseColor.withValues(alpha: .42)
        : baseColor;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < level; i++) ...[
          if (i > 0) const SizedBox(width: 2.2),
          Container(
            width: 4.0,
            height: 4.0,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
          ),
        ],
      ],
    );
  }

  Widget _buildWeekDayCell(int offset) {
    final dt = DateTime(
      widget.refDate.year,
      widget.refDate.month,
      widget.refDate.day + offset,
    );
    final selected = offset == widget.selectedDay;
    final isToday = offset == 0;
    final density = widget.densityAt(offset);
    final semanticLabel =
        '${isToday ? "今天，" : ""}${dt.month}月${dt.day}日，周${week[dt.weekday - 1]}，'
        '${density.pending > 0
            ? "${density.pending}项待办"
            : density.done > 0
            ? "已完成${density.done}项"
            : "无待办"}';
    return Semantics(
      label: semanticLabel,
      button: true,
      selected: selected,
      child: GestureDetector(
        key: ValueKey('cal_day_$offset'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelectDay(offset),
        child: AnimatedContainer(
          duration: motionTime(context, 190),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: selected
                ? widget.blue
                : isToday
                ? widget.blue.withValues(alpha: widget.dark ? .14 : .085)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: !selected && isToday
                ? Border.all(
                    color: widget.blue.withValues(alpha: .42),
                    width: 1.1,
                  )
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isToday ? '今' : week[dt.weekday - 1],
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.2,
                  fontWeight: selected || isToday
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: selected
                      ? widget.scheme.onPrimary
                      : isToday
                      ? widget.blue
                      : widget.muted,
                ),
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${dt.day}',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? widget.scheme.onPrimary
                        : isToday
                        ? widget.blue
                        : widget.ink,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 5,
                child: Center(child: _densityDots(density, selected)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMonthCell(MonthCellInfo cell) {
    final offset = cell.dayOffset;
    final selected = offset == widget.selectedDay;
    final isToday = offset == 0;
    final density = widget.densityAt(offset);
    final semanticLabel =
        '${isToday ? "今天，" : ""}${cell.date.month}月${cell.date.day}日，周${week[cell.date.weekday - 1]}，'
        '${density.pending > 0
            ? "${density.pending}项待办"
            : density.done > 0
            ? "已完成${density.done}项"
            : "无待办"}';
    return Semantics(
      label: semanticLabel,
      button: true,
      selected: selected,
      child: GestureDetector(
        key: ValueKey(
          cell.inMonth ? 'cal_day_$offset' : 'month_spill_day_$offset',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelectDay(offset),
        child: AnimatedContainer(
          duration: motionTime(context, 170),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.all(1.5),
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
          decoration: BoxDecoration(
            color: selected
                ? widget.blue
                : isToday
                ? widget.blue.withValues(alpha: widget.dark ? .14 : .085)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            border: !selected && isToday
                ? Border.all(
                    color: widget.blue.withValues(alpha: .42),
                    width: 1.0,
                  )
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${cell.date.day}',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.1,
                      fontWeight: selected || isToday
                          ? FontWeight.w700
                          : cell.inMonth
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: selected
                          ? widget.scheme.onPrimary
                          : isToday
                          ? widget.blue
                          : cell.inMonth
                          ? widget.ink
                          : widget.muted.withValues(alpha: .45),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2.5),
              SizedBox(
                height: 5,
                child: Center(
                  child: _densityDots(
                    density,
                    selected,
                    mutedCell: !cell.inMonth,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final stripHeight = (38.0 + 30.0 * scale).clamp(68.0, 98.0);
    final monthCellHeight = (23.0 + 16.0 * scale).clamp(39.0, 49.0);
    final viewedMonthDate = _expanded
        ? monthStartForIndex(_viewedMonthIndex, widget.refDate)
        : _selectedDate;
    final headerDateLabel = viewedMonthDate.year == widget.refDate.year
        ? '${viewedMonthDate.month}月'
        : widget.compact
        ? '${viewedMonthDate.year % 100}年${viewedMonthDate.month}月'
        : '${viewedMonthDate.year}年${viewedMonthDate.month}月';
    final awayFromToday =
        widget.selectedDay != 0 || (_expanded && _viewedMonthIndex != 0);
    final monthPagerHeight = 6 * monthCellHeight + 6.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        headerDateLabel,
                        key: const ValueKey('calendar_month_label'),
                        maxLines: 1,
                        style: TextStyle(
                          color: widget.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Semantics(
                    label: _expanded ? '上一月' : '上一周',
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('week_prev_btn'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _stepPrev,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: widget.compact ? 1 : 2,
                        ),
                        child: Icon(
                          Icons.chevron_left,
                          color: widget.blue,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    label: awayFromToday ? '回到今天' : '今天',
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('jump_today_btn'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _handleJumpToday,
                      child: AnimatedContainer(
                        duration: motionTime(context, 180),
                        padding: EdgeInsets.symmetric(
                          horizontal: awayFromToday
                              ? (widget.compact ? 6 : 8)
                              : 4,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: awayFromToday
                              ? widget.blue.withValues(
                                  alpha: widget.dark ? .18 : .11,
                                )
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (awayFromToday && !widget.compact) ...[
                              Icon(
                                Icons.today_rounded,
                                size: 13,
                                color: widget.blue,
                              ),
                              const SizedBox(width: 3),
                            ],
                            Text(
                              awayFromToday ? '回今天' : '今天',
                              maxLines: 1,
                              style: TextStyle(
                                color: widget.blue,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    label: _expanded ? '下一月' : '下一周',
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('week_next_btn'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _stepNext,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: widget.compact ? 1 : 2,
                        ),
                        child: Icon(
                          Icons.chevron_right,
                          color: widget.blue,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    label: _expanded ? '收起月历' : '展开月历',
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('calendar_expand_btn'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _setExpanded(!_expanded),
                      child: Container(
                        margin: const EdgeInsets.only(left: 2),
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.compact ? 4 : 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _expanded
                              ? widget.blue.withValues(
                                  alpha: widget.dark ? .20 : .12,
                                )
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: AnimatedRotation(
                          turns: _expanded ? .5 : 0,
                          duration: motionTime(context, 210),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 18,
                            color: widget.blue,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              key: const ValueKey('toggle_hide_completed'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onToggleHide,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
                child: Text(
                  widget.hideCompleted ? '显示已完成' : '隐藏已完成',
                  maxLines: 1,
                  style: TextStyle(
                    color: widget.blue,
                    fontSize: widget.compact ? 12 : 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            _pointerDownPos = e.position;
            _dragTriggered = false;
          },
          onPointerMove: (e) {
            final start = _pointerDownPos;
            if (start == null || _dragTriggered) return;
            final dx = (e.position.dx - start.dx).abs();
            final dy = e.position.dy - start.dy;
            if (!_expanded && dy > 36 && dy > dx * 1.3) {
              _dragTriggered = true;
              _setExpanded(true);
            }
          },
          onPointerUp: (_) {
            _pointerDownPos = null;
            _dragTriggered = false;
          },
          onPointerCancel: (_) {
            _pointerDownPos = null;
            _dragTriggered = false;
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: widget.hasWall
                  ? widget.base.withValues(alpha: widget.dark ? .84 : .90)
                  : widget.blue.withValues(alpha: widget.dark ? .095 : .048),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _expandSurface(
                  context,
                  child: _expanded
                      ? Column(
                          key: const ValueKey('calendar_month_view'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(6, 7, 6, 2),
                              child: Row(
                                children: [
                                  for (var i = 0; i < 7; i++)
                                    Expanded(
                                      child: Center(
                                        child: Text(
                                          week[i],
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: widget.muted,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(
                              height: monthPagerHeight,
                              child: PageView.builder(
                                key: const ValueKey('month_calendar_pager'),
                                controller: _monthController,
                                physics: const BouncingScrollPhysics(),
                                onPageChanged: _onMonthPageChanged,
                                itemBuilder: (_, pageIdx) {
                                  final mIdx = pageIdx - _centerPage;
                                  final cells = buildMonthGrid(
                                    mIdx,
                                    widget.refDate,
                                  );
                                  final rows = cells.length ~/ 7;
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Column(
                                      children: [
                                        for (var r = 0; r < rows; r++)
                                          SizedBox(
                                            height: monthCellHeight,
                                            child: Row(
                                              children: [
                                                for (var c = 0; c < 7; c++)
                                                  Expanded(
                                                    child: _buildMonthCell(
                                                      cells[r * 7 + c],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        )
                      : SizedBox(
                          key: const ValueKey('calendar_week_view'),
                          height: stripHeight,
                          child: PageView.builder(
                            key: const ValueKey('week_calendar_pager'),
                            controller: _weekController,
                            physics: const BouncingScrollPhysics(),
                            onPageChanged: _onWeekPageChanged,
                            itemBuilder: (_, pageIdx) {
                              final weekIdx = pageIdx - _centerPage;
                              final mondayOffset = weekStartDayOffset(
                                weekIdx,
                                widget.refDate,
                              );
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
                                child: Row(
                                  children: [
                                    for (var col = 0; col < 7; col++)
                                      Expanded(
                                        child: _buildWeekDayCell(
                                          mondayOffset + col,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                ),
                Semantics(
                  label: _expanded ? '向上滑动或点击收起月历' : '下拉或点击展开月历',
                  button: true,
                  child: GestureDetector(
                    key: const ValueKey('calendar_drag_handle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _setExpanded(!_expanded),
                    onVerticalDragStart: (_) => _handleDragDy = 0,
                    onVerticalDragUpdate: (d) => _handleDragDy += d.delta.dy,
                    onVerticalDragEnd: (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (!_expanded && (v > 80 || _handleDragDy > 24)) {
                        _setExpanded(true);
                      } else if (_expanded &&
                          (v < -80 || _handleDragDy < -24)) {
                        _setExpanded(false);
                      }
                      _handleDragDy = 0;
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 3.2,
                          decoration: BoxDecoration(
                            color: widget.muted.withValues(
                              alpha: widget.dark ? .38 : .28,
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

extension HomeOverview on _Home {
  void jumpToToday() => refresh(() {
    todoView = 0;
    day = 0;
  });

  void openQuickAddSheet() {
    if (!mounted || busy) return;
    PrismFeedback.mediumImpact();
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => quickAddSheet(sheetCtx),
    );
  }

  void _selectTaskFromOverview(Task t, List<Task> visible) {
    if (busy) return;
    if (selectedIds.isEmpty) {
      searchFocus.unfocus();
      PrismFeedback.selectionClick();
      selectionScope = visible.map((v) => v.id).toSet();
    }
    refresh(() {
      revealedId = null;
      selectionScope.add(t.id);
      if (!selectedIds.add(t.id)) selectedIds.remove(t.id);
    });
  }

  Widget _quickActionRow({
    required Key itemKey,
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool showDivider = true,
  }) => Semantics(
    button: true,
    label: '$title，$subtitle',
    child: tap(
      onTap,
      Container(
        key: itemKey,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: showDivider
            ? BoxDecoration(
                border: Border(bottom: BorderSide(color: hairline, width: 0.5)),
              )
            : null,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: dark ? .18 : .10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  txt(title, 15, weight: 6),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 12.5, height: 1.3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GlyphIcon(Glyphs.chevronForward, size: 15, color: muted),
          ],
        ),
      ),
    ),
  );

  Widget quickAddSheet(BuildContext sheetCtx) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final monochrome = widget.colorStyle == ColorStyle.monochrome;
      final pad = MediaQuery.paddingOf(ctx);
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 15),
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 6, 18, pad.bottom + 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: SheetDragHandle()),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt('快捷操作', 18, weight: 7),
                        txt('${when(day)} · 选择添加或跳转方式', 12.5, color: muted),
                      ],
                    ),
                  ),
                  Semantics(
                    label: '关闭',
                    button: true,
                    child: tap(
                      () => Navigator.of(sheetCtx).maybePop(),
                      Container(
                        key: const ValueKey('quick_sheet_close'),
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: .075),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: muted,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(height: 0.75, color: hairline),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _quickActionRow(
                        itemKey: const ValueKey('quick_action_create'),
                        icon: Icons.add_rounded,
                        accent: blue,
                        title: '新建待办',
                        subtitle: '在${when(day)}手动创建一条待办',
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          add();
                        },
                      ),
                      _quickActionRow(
                        itemKey: const ValueKey('quick_action_paste'),
                        icon: Icons.content_paste_rounded,
                        accent: monochrome ? ink : amber,
                        title: '粘贴通知提炼',
                        subtitle: '粘贴群通知原文，本地或 AI 解析待办',
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          showForm('paste', {});
                        },
                      ),
                      _quickActionRow(
                        itemKey: const ValueKey('quick_action_inbox'),
                        icon: Icons.inbox_outlined,
                        accent: monochrome ? ink : blue,
                        title: '前往通知箱',
                        subtitle: _pending > 0
                            ? '当前有 $_pending 条通知待确认'
                            : '查看或整理群通知记录',
                        showDivider: day != 0,
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          switchPage(1);
                        },
                      ),
                      if (day != 0)
                        _quickActionRow(
                          itemKey: const ValueKey('quick_action_today'),
                          icon: Icons.today_rounded,
                          accent: monochrome ? ink : green,
                          title: '回到今天',
                          subtitle: '切换日程视图回到今天',
                          showDivider: false,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            jumpToToday();
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _overviewMetricCell({
    required Key cellKey,
    required IconData icon,
    required String label,
    required int count,
    required Color accent,
    required bool active,
    required bool compact,
    required String semanticsHint,
    required VoidCallback onTap,
  }) => Expanded(
    child: Semantics(
      button: true,
      selected: active,
      label: '$label $count 项，$semanticsHint',
      child: ElasticPress(
        child: tap(
          () {
            if (!active) PrismFeedback.selectionClick();
            onTap();
          },
          AnimatedContainer(
            key: cellKey,
            duration: motionTime(context, 180),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 7 : 8,
            ),
            decoration: BoxDecoration(
              color: active
                  ? blue.withValues(alpha: dark ? .18 : .10)
                  : hasWall
                  ? base.withValues(alpha: dark ? .82 : .90)
                  : subtleFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active
                    ? blue.withValues(alpha: dark ? .45 : .30)
                    : hairline.withValues(alpha: hasWall ? .7 : .45),
                width: active ? 1.0 : 0.6,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedSwitcher(
                          duration: motionTime(context, 180),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, .15),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey(count),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '$count',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: compact ? 18 : 20,
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                  color: count > 0 ? accent : ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!compact)
                      Icon(
                        icon,
                        size: 17,
                        color: accent.withValues(alpha: active ? .95 : .68),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11.5 : 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    height: 1.2,
                    color: active ? blue : muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _nextUpcomingCard(Task task, DateTime ref, List<Task> visible) {
    final monochrome = widget.colorStyle == ColorStyle.monochrome;
    final imminent = isImminentTask(task, ref);
    final accent = imminent ? (monochrome ? ink : amber) : blue;
    final prefix = imminent ? '即将' : '下一项';
    final headline = '$prefix · ${task.timed ? task.time : "全天"} ${task.name}';
    final countdown = task.timed ? formatRelativeCountdown(task.at, ref) : null;

    return Semantics(
      button: true,
      label: nextUpcomingTodaySummary(task, ref),
      child: GestureDetector(
        key: const ValueKey('home_next_upcoming'),
        behavior: HitTestBehavior.opaque,
        onTap: () => openDetail(task),
        onLongPress: () => _selectTaskFromOverview(task, visible),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: imminent
                ? accent.withValues(alpha: dark ? .16 : .095)
                : hasWall
                ? base.withValues(alpha: dark ? .84 : .92)
                : subtleFill,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: imminent
                  ? accent.withValues(alpha: dark ? .45 : .32)
                  : hairline.withValues(alpha: hasWall ? .7 : .5),
              width: imminent ? 0.9 : 0.6,
            ),
          ),
          child: Row(
            children: [
              Icon(
                imminent ? Icons.bolt_rounded : Icons.schedule_rounded,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
              if (countdown != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: dark ? .20 : .12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    countdown,
                    maxLines: 1,
                    style: TextStyle(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              GlyphIcon(Glyphs.chevronForward, size: 13, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _collapsedCompletedBanner({
    required int doneCount,
    required bool allDone,
  }) {
    final accent = widget.colorStyle == ColorStyle.monochrome ? ink : green;
    return Semantics(
      button: true,
      label: '已折叠 $doneCount 项已完成待办，点击展开',
      child: tap(
        () => refresh(() => hide = false),
        Container(
          key: const ValueKey('collapsed_completed_banner'),
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: hasWall
                ? base.withValues(alpha: dark ? .82 : .90)
                : subtleFill,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: hairline.withValues(alpha: hasWall ? .7 : .45),
              width: 0.6,
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 16, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (allDone) txt('当前待办已全部完成', 14, weight: 6),
                    Text(
                      '已折叠 $doneCount 项已完成',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              txt('展开 ›', 12.5, color: blue, weight: 6),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> homeOverviewHeader({
    required DateTime ref,
    required List<Task> entries,
    required List<Task> visibleToday,
    required int left,
    required bool compact,
  }) {
    final d = date(day);
    final monochrome = widget.colorStyle == ColorStyle.monochrome;
    final carry = todoView == 0
        ? _byDay.continuations(day, searchQuery)
        : const <Task>[];
    final doneInView = entries.length - left;
    final total = entries.length + carry.length;
    final progress = total == 0 ? 0.0 : doneInView / total;
    final donePct = (progress * 100).round();
    final ringAccent = total > 0 && doneInView == total
        ? (monochrome ? ink : green)
        : blue;
    final contextLabel = todoView == 0
        ? '${d.month}月${d.day}日 周${week[d.weekday - 1]}'
        : todoView == 1
        ? '未来 7 天'
        : todoView == 2
        ? '逾期待处理'
        : '全部待办';
    final summaryText = todoView == 0 && day == 0
        ? carry.isNotEmpty
              ? '跨天进行中 ${carry.length} 项 · 今天开始 ${_todayDue + _todayDone} 项'
              : todaySummaryLine(
                  todayDue: _todayDue,
                  todayDone: _todayDone,
                  soonDue: _soonDue,
                  overdue: _overdue,
                )
        : todoView == 0
        ? '${when(day)} · 待办 ${left + carry.length} · 已完成 $doneInView'
        : '待办 $left · 已完成 $doneInView';

    final nextUpcoming = todoView == 0 && day == 0 && searchQuery.isEmpty
        ? nextUpcomingTodayTask(entries, ref)
        : null;

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    txt(
                      greetingForHour(ref.hour),
                      compact ? 17 : 20,
                      weight: 7,
                    ),
                    Text(
                      contextLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: muted,
                        fontSize: compact ? 12.5 : 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  summaryText,
                  key: const ValueKey('home_greeting_summary'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: muted,
                    fontSize: compact ? 12.5 : 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _AnimatedProgressRing(
            key: const ValueKey('home_progress_ring'),
            progress: progress,
            percent: donePct,
            empty: total == 0,
            size: compact ? 44 : 52,
            strokeWidth: compact ? 4.0 : 4.5,
            accent: ringAccent,
            trackColor: ringAccent.withValues(alpha: dark ? .20 : .12),
            fillColor: hasWall
                ? base.withValues(alpha: dark ? .84 : .92)
                : Colors.transparent,
            muted: muted,
            semanticLabel: total == 0
                ? '当前列表暂无待办'
                : '当前列表完成度 $donePct%，已完成 $doneInView 项，共 $total 项',
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          _overviewMetricCell(
            cellKey: const ValueKey('overview_metric_today'),
            label: '今日待办',
            icon: Icons.today_rounded,
            count: _todayDue + _byDay.continuationCount(0),
            accent: blue,
            active: todoView == 0 && day == 0,
            compact: compact,
            semanticsHint: '点击查看今日日程',
            onTap: jumpToToday,
          ),
          SizedBox(width: compact ? 6 : 8),
          _overviewMetricCell(
            cellKey: const ValueKey('overview_metric_soon'),
            label: '近期7天',
            icon: Icons.date_range_rounded,
            count: _soonDue,
            accent: monochrome ? ink : amber,
            active: todoView == 1,
            compact: compact,
            semanticsHint: '点击查看未来7天待办',
            onTap: () => refresh(() => todoView = 1),
          ),
          SizedBox(width: compact ? 6 : 8),
          _overviewMetricCell(
            cellKey: const ValueKey('overview_metric_done'),
            label: '已完成',
            icon: Icons.task_alt_rounded,
            count: _completedTotal,
            accent: monochrome ? ink : green,
            active: todoView == 3 && !hide,
            compact: compact,
            semanticsHint: '点击查看全部与已完成待办',
            onTap: () => refresh(() {
              todoView = 3;
              hide = false;
            }),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SegmentedControl<int>(
        segments: [
          const (0, '今日'),
          (1, compact ? '近期' : '即将截止'),
          (
            2,
            compact
                ? '逾期'
                : _overdue == 0
                ? '已逾期'
                : '逾期($_overdue)',
          ),
          const (3, '全部'),
        ],
        value: todoView,
        onChanged: (v) {
          PrismFeedback.selectionClick();
          refresh(() => todoView = v);
        },
      ),
      const SizedBox(height: 10),
      if (todoView == 0) ...[
        _ExpandableCalendar(
          selectedDay: day,
          refDate: ref,
          densityAt: (offset) {
            final base = _densities[offset] ?? const DayDensity();
            final extra = _byDay.continuationCount(offset);
            return extra == 0
                ? base
                : DayDensity(
                    pending: base.pending + extra,
                    done: base.done,
                    overdue: base.overdue,
                  );
          },
          hideCompleted: hide,
          compact: compact,
          onSelectDay: (next) {
            if (next != day) PrismFeedback.selectionClick();
            refresh(() => day = next);
          },
          onJumpToday: jumpToToday,
          onToggleHide: () => refresh(() => hide = !hide),
          dark: dark,
          hasWall: hasWall,
          monochrome: monochrome,
          scheme: scheme,
          blue: blue,
          ink: ink,
          muted: muted,
          coral: coral,
          green: green,
          base: base,
        ),
        if (day == 0 && _overdue > 0) ...[
          const SizedBox(height: 4),
          tap(
            () => refresh(() => todoView = 2),
            tile(
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: coral, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: txt(
                      compact ? '逾期 $_overdue 项' : '有 $_overdue 项逾期待办尚未完成',
                      14,
                      color: coral,
                      weight: 6,
                    ),
                  ),
                  txt('查看 ›', 13, color: coral, weight: 6),
                ],
              ),
            ),
          ),
        ],
        if (carry.isNotEmpty) ...[
          const SizedBox(height: 8),
          softPanel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt(
                  '${day == 0 ? '跨天进行中' : '跨天活动'} · ${carry.length} 项',
                  13,
                  color: blue,
                  weight: 6,
                ),
                for (final task in carry.take(3))
                  tap(
                    () => openDetail(task),
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              task.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                color: ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          txt(
                            '${when(difference(task.rangeEnd!, ref))} ${hm(task.rangeEnd!)} 结束',
                            12,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (carry.length > 3)
                  action('查看全部待办', () => refresh(() => todoView = 3)),
              ],
            ),
          ),
        ],
        if (nextUpcoming != null) ...[
          const SizedBox(height: 6),
          _nextUpcomingCard(nextUpcoming, ref, visibleToday),
        ],
      ] else if (todoView == 3) ...[
        Align(
          alignment: Alignment.centerRight,
          child: tap(
            () => refresh(() => hide = !hide),
            Padding(
              key: const ValueKey('toggle_hide_completed'),
              padding: const EdgeInsets.only(bottom: 6),
              child: txt(hide ? '显示已完成' : '隐藏已完成', 13, color: blue, weight: 6),
            ),
          ),
        ),
      ],
      const SizedBox(height: 4),
      if (searchQuery.isNotEmpty)
        searchSummary(
          contextLabel,
          total,
          todoView != 3 ? '搜索全部待办' : null,
          () => refresh(() {
            todoView = 3;
            hide = false;
            revealedId = null;
          }),
        ),
      if (entries.isEmpty && carry.isEmpty && ready)
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Center(
                child: symbolPlate(
                  searchQuery.isNotEmpty
                      ? Icons.search_off_rounded
                      : Icons.event_available_rounded,
                  blue,
                  size: 50,
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: txt(
                  searchQuery.isNotEmpty
                      ? '未找到匹配「$searchQuery」的待办'
                      : todoView == 2
                      ? '暂无逾期待办'
                      : todoView == 1
                      ? '未来 7 天暂无待办'
                      : todoView == 3
                      ? '暂无待办'
                      : '这一天还没有待办',
                  15,
                  weight: 7,
                ),
              ),
              if (searchQuery.isEmpty) ...[
                const SizedBox(height: 14),
                action('新建待办', add, primary: true),
                const SizedBox(height: 8),
                action('从通知提炼', () => showForm('paste', {})),
              ],
              const SizedBox(height: 4),
            ],
          ),
        ),
      if (hide && doneInView > 0 && (todoView == 0 || todoView == 3))
        _collapsedCompletedBanner(
          doneCount: doneInView,
          allDone: left == 0 && carry.isEmpty,
        ),
    ];
  }

  IconData _bucketIcon(TimeBucket bucket) => switch (bucket) {
    TimeBucket.morning => Icons.light_mode_outlined,
    TimeBucket.afternoon => Icons.wb_sunny_outlined,
    TimeBucket.evening => Icons.dark_mode_outlined,
    TimeBucket.allDay => Icons.schedule_rounded,
  };

  Color _bucketAccent(TimeBucket bucket) {
    if (widget.colorStyle == ColorStyle.monochrome) return ink;
    return switch (bucket) {
      TimeBucket.morning => amber,
      TimeBucket.afternoon => blue,
      TimeBucket.evening =>
        dark
            ? Color.lerp(const Color(0xff5754cc), Colors.white, .46)!
            : const Color(0xff5754cc),
      TimeBucket.allDay => muted,
    };
  }

  Widget _currentTimeMarker(DateTime ref) {
    final markerColor = widget.colorStyle == ColorStyle.monochrome
        ? ink
        : coral;
    return Semantics(
      label: '当前时间 ${hm(ref)}',
      child: Padding(
        key: const ValueKey('timeline_now_marker'),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(left: 2, right: 6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: markerColor,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
              decoration: BoxDecoration(
                color: markerColor.withValues(alpha: dark ? .20 : .12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '现在 ${hm(ref)}',
                maxLines: 1,
                style: TextStyle(
                  color: markerColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 1.4,
                decoration: BoxDecoration(
                  color: markerColor.withValues(alpha: dark ? .52 : .38),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget timelineHeaderRow(
    TimelineHeader header, {
    CurrentTimePlacement? placement,
    required bool isFirst,
    required bool compact,
  }) {
    final showMarkerBefore =
        placement != null &&
        placement.kind == CurrentTimeAnchorKind.beforeHeader &&
        placement.bucket == header.bucket;

    final accent = _bucketAccent(header.bucket);
    final doneCount = header.count - header.pendingCount;
    final countLabel = doneCount > 0 && header.pendingCount > 0
        ? '${header.pendingCount}/${header.count}'
        : '${header.count} 项';
    final rowWidget = Padding(
      key: ValueKey('timeline_header_${header.bucket.name}'),
      padding: EdgeInsets.only(
        top: isFirst && !showMarkerBefore ? 6 : 14,
        bottom: 2,
      ),
      child: Row(
        children: [
          Icon(_bucketIcon(header.bucket), size: 15, color: accent),
          const SizedBox(width: 6),
          txt(bucketLabel(header.bucket), 13, weight: 7, color: ink),
          if (!compact) ...[
            const SizedBox(width: 6),
            txt(bucketRangeHint(header.bucket), 11.5, color: muted),
          ],
          const SizedBox(width: 8),
          Expanded(child: Container(height: 0.5, color: hairline)),
          const SizedBox(width: 8),
          txt(countLabel, 11.5, color: muted, weight: 6),
        ],
      ),
    );
    if (!showMarkerBefore) return rowWidget;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isFirst) const SizedBox(height: 4),
        _currentTimeMarker(now),
        rowWidget,
      ],
    );
  }

  Color? _resolvedTagColor(int? argb) {
    if (argb == null) return null;
    if (widget.colorStyle == ColorStyle.monochrome) return ink;
    final raw = Color(argb);
    return dark ? Color.lerp(raw, Colors.white, .36)! : raw;
  }

  Widget _metaChip({Key? key, required Color color, required Widget child}) =>
      Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: dark ? .18 : .10),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: color.withValues(alpha: dark ? .34 : .22),
            width: 0.6,
          ),
        ),
        child: child,
      );

  Widget _taskMetadataStrip(
    Task t,
    TaskRowMeta meta, {
    required bool imminent,
    required DateTime ref,
  }) {
    final monochrome = widget.colorStyle == ColorStyle.monochrome;
    final imminentColor = monochrome ? ink : amber;
    final customColor = _resolvedTagColor(meta.tagColor);
    final rawTag = (t.data['tag'] ?? '').toString().trim();
    final tagDisplay = rawTag.isNotEmpty ? rawTag : tags[t.kind];
    final subAllDone =
        meta.subtasksTotal > 0 && meta.subtasksDone == meta.subtasksTotal;
    final subColor = subAllDone
        ? (monochrome ? ink : green)
        : (customColor ?? blue);
    final nextSub = meta.nextPendingSubtask;

    return Padding(
      key: ValueKey('task_meta_strip_${t.id}'),
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (imminent)
                _metaChip(
                  key: ValueKey('imminent_badge_${t.id}'),
                  color: imminentColor,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 12, color: imminentColor),
                      const SizedBox(width: 2),
                      Text(
                        '即将 · ${formatRelativeCountdown(t.at, ref)}',
                        maxLines: 1,
                        style: TextStyle(
                          color: imminentColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              if (meta.tagIcon != null || customColor != null)
                _metaChip(
                  key: ValueKey('task_meta_tag_${t.id}'),
                  color: customColor ?? blue,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (meta.tagIcon != null)
                        Text(
                          meta.tagIcon!,
                          style: const TextStyle(fontSize: 11.5, height: 1.15),
                        )
                      else
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: customColor ?? blue,
                          ),
                        ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          tagDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: customColor ?? blue,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (meta.repeatLabel != null)
                _metaChip(
                  key: ValueKey('task_meta_repeat_${t.id}'),
                  color: blue,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.repeat_rounded, size: 12, color: blue),
                      const SizedBox(width: 3),
                      Text(
                        meta.repeatLabel!,
                        maxLines: 1,
                        style: TextStyle(
                          color: blue,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              if (meta.subtasksTotal > 0)
                _metaChip(
                  key: ValueKey('task_meta_subtasks_${t.id}'),
                  color: subColor,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.checklist_rounded, size: 12, color: subColor),
                      const SizedBox(width: 3),
                      Text(
                        '${meta.subtasksDone}/${meta.subtasksTotal}',
                        maxLines: 1,
                        style: TextStyle(
                          color: subColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          width: 24,
                          height: 3.5,
                          child: ColoredBox(
                            color: subColor.withValues(alpha: .20),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor:
                                    meta.subtasksDone / meta.subtasksTotal,
                                child: ColoredBox(color: subColor),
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
          if (meta.subtasksTotal > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                nextSub != null ? '子任务：${nextSub.title}' : '子任务已全部完成',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 11.5, height: 1.25),
              ),
            ),
        ],
      ),
    );
  }

  Widget timelineTaskRow(
    TimelineTask entry,
    List<Task> visible,
    CurrentTimePlacement? placement,
  ) {
    final ref = now;
    final selecting = selectedIds.isNotEmpty;
    final t = entry.task;
    final overdue = t.isOverdueAt(ref);
    final imminent = isImminentTask(t, ref);
    final meta = parseTaskRowMeta(t);
    final customTagColor = _resolvedTagColor(meta.tagColor);
    final monochrome = widget.colorStyle == ColorStyle.monochrome;
    final imminentAccent = monochrome ? ink : amber;

    final showMarkerBefore =
        placement != null &&
        placement.kind == CurrentTimeAnchorKind.beforeTask &&
        placement.taskId == t.id;
    final showMarkerAfter =
        placement != null &&
        placement.kind == CurrentTimeAnchorKind.afterTask &&
        placement.taskId == t.id;

    final Color dotColor;
    if (t.done) {
      dotColor = monochrome ? muted : green.withValues(alpha: .72);
    } else if (overdue) {
      dotColor = coral;
    } else if (imminent) {
      dotColor = imminentAccent;
    } else if (customTagColor != null) {
      dotColor = customTagColor;
    } else if (t.timed) {
      dotColor = blue;
    } else {
      dotColor = muted.withValues(alpha: .7);
    }

    final hasStrip = !selecting && (imminent || meta.hasMetadata);
    final dotTop = hasStrip ? 14.0 : 22.0;
    final showRailLine =
        !selecting && !(entry.isFirstInBucket && entry.isLastInBucket);

    Widget content = managedRow(t, visible, false);
    if (imminent && !selecting) {
      content = Container(
        key: ValueKey('imminent_task_${t.id}'),
        margin: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: imminentAccent.withValues(alpha: dark ? .48 : .34),
            width: 0.95,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                color: imminentAccent.withValues(alpha: dark ? .15 : .085),
                child: _taskMetadataStrip(t, meta, imminent: true, ref: ref),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: content,
              ),
            ],
          ),
        ),
      );
    } else if (hasStrip) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _taskMetadataStrip(t, meta, imminent: false, ref: ref),
          content,
        ],
      );
      if (t.done && !selecting) {
        content = Opacity(opacity: 0.72, child: content);
      }
    } else if (t.done && !selecting) {
      content = Opacity(opacity: 0.72, child: content);
    }

    final rowStack = Stack(
      children: [
        if (showRailLine)
          Positioned(
            left: 5.5,
            top: entry.isFirstInBucket ? dotTop + 3 : 0,
            bottom: entry.isLastInBucket ? null : 0,
            height: entry.isLastInBucket ? dotTop + 3 : null,
            child: Container(width: 1.1, color: hairline),
          ),
        if (!selecting)
          Positioned(
            left: imminent ? 1 : 3,
            top: imminent ? dotTop - 2 : dotTop,
            child: imminent
                ? Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColor.withValues(alpha: dark ? .28 : .20),
                    ),
                    child: Center(
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dotColor,
                        ),
                      ),
                    ),
                  )
                : Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColor,
                    ),
                  ),
          ),
        Padding(
          padding: EdgeInsets.only(left: selecting ? 0 : 16),
          child: content,
        ),
      ],
    );

    if (!showMarkerBefore && !showMarkerAfter) return rowStack;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showMarkerBefore) _currentTimeMarker(ref),
        rowStack,
        if (showMarkerAfter) _currentTimeMarker(ref),
      ],
    );
  }
}

part of 'main.dart';

class _TaskResults {
  _TaskResults(List<Task> source, String query, bool hide, int view)
    : key = (source, query, hide, view) {
    entries = query.isEmpty
        ? source
        : source
              .where((t) => t.matchesNormalized(query))
              .toList(growable: false);
    visible = hide
        ? entries.where((t) => !t.done).toList(growable: false)
        : entries;
    pending = hide ? visible.length : entries.where((t) => !t.done).length;
    timeline = view == 0 ? buildTimelineEntries(visible) : const [];
  }
  final (List<Task>, String, bool, int) key;
  late final List<Task> entries, visible;
  late final int pending;
  late final List<TimelineEntry> timeline;
}

/// Filled in the same pass as the calendar density map, in display order.
class TaskDayIndex {
  final _days = <int, List<Task>>{};
  // Only store interval endpoints. A multi-year event must not allocate
  // a calendar entry for every day of its lifetime.
  final _spans = <({Task task, int first, int last})>[];
  final _starts = <int>[], _ends = <int>[];
  bool _sorted = true;

  int _through(List<int> days, int day) {
    int lo = 0, hi = days.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (days[mid] <= day) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int continuationCount(int day) {
    if (day < 0 || _spans.isEmpty) return 0;
    if (!_sorted) {
      _starts.sort();
      _ends.sort();
      _sorted = true;
    }
    return _through(_starts, day) - _through(_ends, day - 1);
  }

  List<Task> continuations(int day, String query) {
    if (continuationCount(day) == 0) return const [];
    final normalized = query.trim().toLowerCase();
    return [
      for (final span in _spans)
        if (span.first <= day &&
            day <= span.last &&
            (normalized.isEmpty || span.task.matchesNormalized(normalized)))
          span.task,
    ];
  }

  final upcoming = <Task>[];
  final overdue = <Task>[];
  void add(Task task, int offset, bool late) {
    (_days[offset] ??= <Task>[]).add(task);
    if (!late && task.active && !task.done && task.rangeEnd != null) {
      final last = offset + difference(task.rangeEnd!, task.at);
      if (last > offset && last >= 0) {
        _spans.add((task: task, first: offset + 1, last: last));
        _starts.add(offset + 1);
        _ends.add(last);
        _sorted = false;
      }
    }
    if (late) {
      overdue.add(task);
    } else if (!task.done && offset >= 0 && offset <= 7) {
      upcoming.add(task);
    }
  }

  List<Task> day(int offset) => _days[offset] ?? const <Task>[];
}

Duration motionTime(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

// Zero-duration AnimatedSize can invalidate itself during performLayout.
Widget _expandSurface(BuildContext context, {required Widget child}) =>
    MediaQuery.disableAnimationsOf(context)
    ? child
    : AnimatedSize(
        duration: const Duration(milliseconds: 210),
        alignment: Alignment.topCenter,
        curve: Curves.easeOutCubic,
        child: child,
      );

class _FocusSurface extends StatefulWidget {
  const _FocusSurface({required this.child});
  final Widget child;
  @override
  State<_FocusSurface> createState() => _FocusSurfaceState();
}

class _FocusSurfaceState extends State<_FocusSurface> {
  bool focused = false;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) {
        if (mounted && v != focused) setState(() => focused = v);
      },
      child: AnimatedContainer(
        duration: motionTime(context, 150),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        decoration: BoxDecoration(
          color: SurfaceLevel.block.colorOf(cs),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            width: 1.2,
            color: focused
                ? cs.primary
                : cs.outlineVariant.withValues(alpha: .35),
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

extension Polish on _Home {
  Widget symbolPlate(IconData icon, Color tint, {double size = 40}) =>
      Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: dark ? .18 : .10),
          borderRadius: BorderRadius.circular(size * .34),
        ),
        child: Icon(icon, size: size * .53, color: tint),
      );

  Widget softPanel(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: hasWall ? base.withValues(alpha: .94) : subtleFill,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: hairline.withValues(alpha: .55), width: .75),
    ),
    child: child,
  );

  Widget undoEntrance(Widget child) => Semantics(
    liveRegion: true,
    child: TweenAnimationBuilder<double>(
      key: ValueKey(undoPrevious?['id']),
      tween: Tween(begin: 0, end: 1),
      duration: motionTime(context, 230),
      curve: Curves.easeOutCubic,
      builder: (_, value, body) => Transform.translate(
        offset: Offset(0, 14 * (1 - value)),
        child: Opacity(opacity: value, child: body),
      ),
      child: child,
    ),
  );
}

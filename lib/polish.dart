part of 'main.dart';

/// Filled in the same pass as the calendar density map, in display order.
class TaskDayIndex {
  final _days = <int, List<Task>>{};
  final upcoming = <Task>[];
  final overdue = <Task>[];
  void add(Task task, int offset, bool late) {
    (_days[offset] ??= <Task>[]).add(task);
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

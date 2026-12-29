part of 'main.dart';

extension ArchiveState on Task {
  bool get archived => data['archived'] == true;
}

extension Management on _Home {
  void bulk(String op, Iterable<String> ids) => run(() async {
    final snapshot = ids.toList();
    undoTimer?.cancel();
    refresh(() {
      undoPrevious = null;
      revealedId = null;
    });
    await sync('bulk', {'ids': snapshot, 'op': op});
    refresh(() => selectedIds.clear());
  });

  Widget managedRow(Task t, List<Task> visible, bool inbox) {
    final selecting = selectedIds.isNotEmpty;
    final chosen = selectedIds.contains(t.id);
    final open = revealedId == t.id && !selecting;
    void choose() {
      if (busy) return;
      if (!selecting) {
        searchFocus.unfocus();
        HapticFeedback.selectionClick();
        selectionScope = visible.map((v) => v.id).toSet();
      }
      refresh(() {
        revealedId = null;
        selectionScope.add(t.id);
        if (!selectedIds.add(t.id)) selectedIds.remove(t.id);
      });
    }

    final command = inbox ? (t.archived ? '移回' : '归档') : (t.done ? '恢复' : '完成');
    final op = inbox
        ? (t.archived ? 'unarchive' : 'archive')
        : (t.done ? 'restore' : 'complete');
    final body = row(t, notice: inbox, showDate: todoView != 0);
    if (selecting) {
      return Semantics(
        selected: chosen,
        button: true,
        child: tap(
          choose,
          AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            padding: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: chosen ? blue.withValues(alpha: .075) : base,
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    chosen
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: chosen ? blue : muted,
                    size: 22,
                  ),
                ),
                Expanded(child: IgnorePointer(child: body)),
              ],
            ),
          ),
        ),
      );
    }
    return _SlideRow(
      open: open,
      wide: !inbox && !t.done,
      onOpen: (v) => refresh(() => revealedId = v ? t.id : null),
      actions: () => Row(
        children: [
          Expanded(
            child: action(command, () => bulk(op, [t.id]), primary: true),
          ),
          const SizedBox(width: 6),
          if (!inbox && !t.done) ...[
            Expanded(child: action('延期', () => postpone(t))),
            const SizedBox(width: 6),
          ],
          Expanded(child: action('多选', choose)),
        ],
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: choose,
        onTap: open ? () => refresh(() => revealedId = null) : null,
        child: IgnorePointer(
          ignoring: open,
          child: ColoredBox(color: base, child: body),
        ),
      ),
    );
  }

  Widget managementBar() {
    final inbox = page == 1;
    final all = selectedIds.length == selectionScope.length;
    final chosen = tasks.where((v) => selectedIds.contains(v.id)).toList();
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: pane(
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  tap(
                    () => refresh(() => selectedIds.clear()),
                    Padding(
                      padding: const EdgeInsets.all(9),
                      child: txt('取消', 14, color: muted),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: txt('已选 ${selectedIds.length} 项', 15, weight: 7),
                    ),
                  ),
                  tap(
                    () => refresh(() {
                      if (all) {
                        selectedIds.clear();
                      } else {
                        selectedIds.addAll(selectionScope);
                      }
                    }),
                    Padding(
                      padding: const EdgeInsets.all(9),
                      child: txt(all ? '清空' : '全选', 14, color: blue, weight: 6),
                    ),
                  ),
                ],
              ),
              if (inbox)
                action(
                  showArchive ? '移回通知箱' : '归档所选',
                  () =>
                      bulk(showArchive ? 'unarchive' : 'archive', selectedIds),
                  primary: true,
                )
              else
                Row(
                  children: [
                    if (chosen.any((v) => v.done))
                      Expanded(
                        child: action('恢复', () => bulk('restore', selectedIds)),
                      ),
                    if (chosen.any((v) => v.done) && chosen.any((v) => !v.done))
                      const SizedBox(width: 8),
                    if (chosen.any((v) => !v.done))
                      Expanded(
                        child: action(
                          '标为完成',
                          () => bulk('complete', selectedIds),
                          primary: true,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        radius: 25,
      ),
    );
  }
}

// Right drags on closed rows belong to the tab pager.
class _LeftDrag extends HorizontalDragGestureRecognizer {
  bool open = false;
  double dx = 0;
  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerDownEvent) dx = 0;
    if (event is PointerMoveEvent) {
      dx += event.delta.dx;
      if (!open && dx > 5) {
        resolve(GestureDisposition.rejected);
        return;
      }
    }
    super.handleEvent(event);
  }
}

class _SlideRow extends StatefulWidget {
  final bool open, wide;
  final ValueChanged<bool> onOpen;
  final Widget child;
  final Widget Function() actions;
  const _SlideRow({
    required this.open,
    required this.wide,
    required this.onOpen,
    required this.child,
    required this.actions,
  });
  @override
  State<_SlideRow> createState() => _SlideState();
}

class _SlideState extends State<_SlideRow> {
  double get extent => widget.wide ? 224.0 : 164.0;
  double? drag;
  @override
  Widget build(BuildContext context) {
    final x = drag ?? (widget.open ? extent : 0);
    void end(double speed) {
      final reveal = speed.abs() > 340 ? speed < 0 : (drag ?? 0) > extent * .36;
      setState(() => drag = null);
      widget.onOpen(reveal);
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _LeftDrag: GestureRecognizerFactoryWithHandlers<_LeftDrag>(
          () => _LeftDrag(),
          (g) {
            g.open = widget.open;
            g.gestureSettings = const DeviceGestureSettings(touchSlop: 5);
            g.onStart = (_) => setState(() => drag = widget.open ? extent : 0);
            g.onUpdate = (e) => setState(
              () => drag = ((drag ?? 0) - e.delta.dx).clamp(0.0, extent),
            );
            g.onCancel = () {
              if (mounted) setState(() => drag = null);
            };
            g.onEnd = (d) => end(d.primaryVelocity ?? 0);
          },
        ),
      },
      child: ClipRect(
        child: Stack(
          alignment: Alignment.centerRight,
          children: [
            if (x > 0)
              Positioned(
                right: 0,
                width: extent - 6,
                child: ExcludeSemantics(
                  excluding: !widget.open,
                  child: widget.actions(),
                ),
              ),
            AnimatedContainer(
              duration: drag == null
                  ? const Duration(milliseconds: 195)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(-x, 0, 0),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

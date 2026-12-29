part of 'main.dart';

// x and y are fractions of the available overflow after fitting the viewport.
class CropView {
  final double x, y, zoom;
  const CropView([this.x = .5, this.y = .5, this.zoom = 1]);
  factory CropView.from(Data j) => CropView(
    (j['wallX'] as num?)?.toDouble() ?? .5,
    (j['wallY'] as num?)?.toDouble() ?? .5,
    (j['wallZoom'] as num?)?.toDouble() ?? 1,
  );
  Size extent(Size image, Size frame) {
    final w = frame.width / image.width, h = frame.height / image.height;
    return image * ((w > h ? w : h) * zoom);
  }

  CropView move(
    Size image,
    Size frame,
    Offset anchor,
    Offset focal,
    double factor,
  ) {
    final newZoom = (zoom * factor).clamp(1.0, 6.0);
    final old = extent(image, frame);
    final next = CropView(x, y, newZoom).extent(image, frame);
    double fraction(
      double dim,
      double a,
      double b,
      double pos,
      double start,
      double end,
    ) {
      if (b - dim < .0001) return .5;
      return (((start + pos * (a - dim)) * b / a - end) / (b - dim)).clamp(
        0.0,
        1.0,
      );
    }

    return CropView(
      fraction(frame.width, old.width, next.width, x, anchor.dx, focal.dx),
      fraction(frame.height, old.height, next.height, y, anchor.dy, focal.dy),
      newZoom,
    );
  }

  Widget picture(String path) {
    final alignment = Alignment(x * 2 - 1, y * 2 - 1);
    return ClipRect(
      child: Transform.scale(
        scale: zoom,
        alignment: alignment,
        child: Image.file(
          File(path),
          fit: BoxFit.cover,
          alignment: alignment,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

extension WallpaperEditor on _Home {
  void editCrop(bool choose) => run(() async {
    final String path = choose
        ? (await native('pickWall'))['path']
        : config['wallPath'];
    if (path.isEmpty) return;
    bool applied = false;
    try {
      final bitmap = await decodeImageFromList(await File(path).readAsBytes());
      final image = Size(bitmap.width.toDouble(), bitmap.height.toDouble());
      bitmap.dispose();
      if (!mounted) return;
      var view = choose ? const CropView() : CropView.from(config);
      var origin = view;
      var anchor = Offset.zero;
      final result = await BaseNavigator.push<CropView>(
        context,
        StatefulBuilder(
          builder: (ctx, rebuild) {
            final ratio = MediaQuery.sizeOf(ctx).width / 272;
            return ColoredBox(
              color: base,
              child: SafeArea(
                child: DefaultTextStyle(
                  style: TextStyle(color: ink),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            tap(
                              () => Navigator.of(ctx).pop(),
                              Padding(
                                padding: const EdgeInsets.all(7),
                                child: txt('取消', 15, color: muted),
                              ),
                            ),
                            Expanded(
                              child: Center(child: txt('调整取景', 17, weight: 7)),
                            ),
                            action(
                              '使用',
                              () => Navigator.of(ctx).pop(view),
                              primary: true,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AspectRatio(
                                aspectRatio: ratio,
                                child: LayoutBuilder(
                                  builder: (context, box) {
                                    final frame = box.biggest;
                                    return RawGestureDetector(
                                      key: const ValueKey('wall_frame'),
                                      behavior: HitTestBehavior.opaque,
                                      gestures: {
                                        ScaleGestureRecognizer:
                                            GestureRecognizerFactoryWithHandlers<
                                              ScaleGestureRecognizer
                                            >(() => ScaleGestureRecognizer(), (
                                              g,
                                            ) {
                                              g.gestureSettings =
                                                  const DeviceGestureSettings(
                                                    touchSlop: 4,
                                                  );
                                              g.onStart = (d) {
                                                origin = view;
                                                anchor = d.localFocalPoint;
                                              };
                                              g.onUpdate = (d) => rebuild(
                                                () => view = origin.move(
                                                  image,
                                                  frame,
                                                  anchor,
                                                  d.localFocalPoint,
                                                  d.scale,
                                                ),
                                              );
                                            }),
                                      },
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            view.picture(path),
                                            const IgnorePointer(
                                              child: CustomPaint(
                                                painter: _CropGrid(),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  for (final f in [.8, 1.0, 1.25])
                                    Semantics(
                                      button: true,
                                      label: f == 1
                                          ? '重置取景'
                                          : f < 1
                                          ? '缩小'
                                          : '放大',
                                      child: tap(
                                        () {
                                          const w = 300.0;
                                          final frame = Size(w, w / ratio);
                                          rebuild(
                                            () => view = f == 1
                                                ? const CropView()
                                                : view.move(
                                                    image,
                                                    frame,
                                                    frame.center(Offset.zero),
                                                    frame.center(Offset.zero),
                                                    f,
                                                  ),
                                          );
                                        },
                                        Container(
                                          height: 46,
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: f == 1
                                              ? txt(
                                                  '重置 · ${(view.zoom * 100).round()}%',
                                                  14,
                                                  color: blue,
                                                  weight: 6,
                                                )
                                              : Icon(
                                                  f < 1
                                                      ? Icons.remove_rounded
                                                      : Icons.add_rounded,
                                                  color: blue,
                                                ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              Center(
                                child: txt('拖动定位，双指缩放或使用加减键', 13, color: muted),
                              ),
                              const SizedBox(height: 24),
                              txt('首页预览', 15, weight: 6),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: AspectRatio(
                                  aspectRatio: ratio,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      scene(
                                        previewPath: path,
                                        previewCrop: view,
                                      ),
                                      Positioned(
                                        left: 16,
                                        top: 20,
                                        child: txt('校园待办', 22, weight: 7),
                                      ),
                                      Positioned(
                                        right: 16,
                                        top: 18,
                                        child: pane(
                                          Padding(
                                            padding: const EdgeInsets.all(9),
                                            child: Icon(
                                              Icons.add_rounded,
                                              color: ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      if (result == null || !mounted) return;
      await sync('applyWall', {
        'path': path,
        'x': result.x,
        'y': result.y,
        'zoom': result.zoom,
      });
      applied = true;
    } finally {
      if (choose && !applied) await native('discardWall', path);
    }
  });
}

class _CropGrid extends CustomPainter {
  const _CropGrid();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x80FFFFFF)
      ..strokeWidth = 1;
    for (final r in [1 / 3, 2 / 3]) {
      c.drawLine(Offset(s.width * r, 0), Offset(s.width * r, s.height), p);
      c.drawLine(Offset(0, s.height * r), Offset(s.width, s.height * r), p);
    }
    p
      ..strokeWidth = 3
      ..color = const Color(0xFFFFFFFF);
    c.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & s).deflate(1.5),
        const Radius.circular(15),
      ),
      p,
    );
  }

  @override
  bool shouldRepaint(_CropGrid old) => false;
}

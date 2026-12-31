import 'dart:convert';

import 'package:prism_ui/prism_ui.dart' show NavigationDock;

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));
  test('跨年起止时间、日历、逾期和分享边界', () {
    final start = DateTime(2026, 12, 31, 23, 30);
    final end = checkedRangeEnd(start, '23:30', '2027-01-01', '00:30');
    final task = Task({
      'name': '班会',
      'at': start.millisecondsSinceEpoch,
      'active': true,
      'endAt': end,
      'timeKind': 'event',
      'timed': true,
      'raw': '隐私',
      'note': '不要发送',
      'place': '教三',
    });
    expect(task.isOverdueAt(DateTime(2027)), false);
    expect(task.isOverdueAt(DateTime(2027, 1, 1, 0, 31)), true);
    expect(calendarPayload(task)['endAt'], end);
    expect(publicTaskText(task), '班会\n2026-12-31 23:30–2027-01-01 00:30\n教三');
  });
  test('拒绝无效结束时间', () {
    for (final time in ['', '09:00', '08:59', '24:00']) {
      expect(
        () => checkedRangeEnd(
          DateTime(2026, 1, 1, 9),
          '09:00',
          '2026-01-01',
          time,
        ),
        throwsFormatException,
      );
    }
  });
  test('更新版本按数字排序', () {
    expect(compareRelease('v0.9.4-R3'), lessThan(0));
    expect(compareRelease('0.9.5'), lessThan(0));
    expect(compareRelease('0.9.5-R2'), lessThan(0));
    expect(compareRelease('0.9.6'), lessThan(0));
    expect(compareRelease('0.9.6-R2'), lessThan(0));
    expect(compareRelease('0.9.7'), lessThan(0));
    expect(compareRelease('0.9.8'), lessThan(0));
    expect(compareRelease('0.9.9'), lessThan(0));
    expect(compareRelease('v0.10.0'), lessThan(0));
    expect(compareRelease('v1.0.0-RC1'), lessThan(0));
    expect(compareRelease('v1.0.0-RC2'), lessThan(0));
    expect(compareRelease('v1.0.0-RC3'), lessThan(0));
    expect(compareRelease('v1.0.0'), lessThan(0));
    expect(compareRelease('v1.0.1'), lessThan(0));
    expect(compareRelease('v1.1.0'), lessThan(0));
    expect(compareRelease('v1.1.1'), 0);
    expect(compareRelease('v1.1.1-R1'), greaterThan(0));
    expect(compareRelease('v0.9.9-R99'), lessThan(0));
    expect(() => compareRelease('beta'), throwsFormatException);
  });
  testWidgets('首次使用引导进入新建并保存双时间', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    Map? saved;
    var seen = false;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'guideSeen') seen = true;
      if (call.method == 'save') saved = jsonDecode(call.arguments as String);
      return jsonEncode({
        'items': [?saved],
        'quality': 0,
        'showGuide': !seen,
      });
    });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    expect(seen, true);
    await t.tap(find.text('新建待办').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('name')), '答辩');
    await t.tap(find.text('起止时间'));
    await t.pumpAndSettle();
    final controls = t
        .widgetList<SchedulePickerSection>(find.byType(SchedulePickerSection))
        .toList();
    expect(controls.length, 2);
    controls.first.timeController.text = '23:45';
    controls.first.onChanged!();
    await t.pumpAndSettle();
    expect(controls.last.timeController.text, '00:45');
    controls.last.timeController.text = '01:15';
    controls.last.onChanged!();
    await t.pumpAndSettle();
    await t.tap(find.text('保存待办'));
    await t.pumpAndSettle();
    expect(saved!['timeKind'], 'event');
    expect(saved!['eventAt'], saved!['at']);
    expect(saved!['endAt'] - saved!['at'], 5400000);
    expect(t.takeException(), isNull);
  });

  for (final shareable in [true, false]) {
    testWidgets('更新与分享仅分享版能分享 APK $shareable', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 700);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });
      final calls = <String>[];
      messenger.setMockMethodCallHandler(bridge, (call) async {
        calls.add(call.method);
        return jsonEncode({
          'items': [],
          'quality': 0,
          'canShareApk': shareable,
        });
      });
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      final row = find.text('更新与分享');
      await t.ensureVisible(row);
      await t.pumpAndSettle();
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.text('分享无凭据安装包'), shareable ? findsOneWidget : findsNothing);
      final local = find.text('选择安装包');
      await t.ensureVisible(local);
      await t.pumpAndSettle();
      await t.tap(local);
      await t.pumpAndSettle();
      expect(calls, contains('pickUpdate'));
      expect(t.takeException(), isNull);
    });
  }
}

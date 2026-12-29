import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:campus_prism/zh.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

Widget _pickerHarness({
  required TextEditingController dateController,
  required TextEditingController timeController,
  required DateTime referenceNow,
  bool dark = false,
  VoidCallback? onChanged,
}) {
  ThemeData buildTheme(Brightness b) => ThemeData(
    colorScheme: seededColorScheme(
      seedColor: Color(flClashSeedColors.first),
      brightness: b,
      style: ColorStyle.vivid,
    ),
  );

  return PrismApp(
    debugShowCheckedModeBanner: false,
    title: '日程选择测试',
    localizationsDelegates: const [Chinese()],
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    builder: (ctx, child) =>
        ViewScope(size: MediaQuery.sizeOf(ctx), isMobile: true, child: child!),
    home: Builder(
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return ColoredBox(
          color: SurfaceLevel.card.colorOf(cs),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SchedulePickerSection(
                dateController: dateController,
                timeController: timeController,
                referenceNow: referenceNow,
                onChanged: onChanged,
              ),
            ),
          ),
        );
      },
    ),
  );
}

String _firstTextIn(WidgetTester t, Key containerKey) {
  final texts = find.descendant(
    of: find.byKey(containerKey),
    matching: find.byType(Text),
  );
  return t.widget<Text>(texts.first).data ?? '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  group('日程选择器纯逻辑与跨月跨年校验', () {
    test('严格校验日期与 24 小时制时刻格式', () {
      expect(parseScheduleDate('2026-12-31'), DateTime(2026, 12, 31));
      expect(parseScheduleDate('2028-02-29'), DateTime(2028, 2, 29));
      expect(parseScheduleDate('2026-02-29'), isNull);
      expect(parseScheduleDate('2026-04-31'), isNull);
      expect(parseScheduleDate('2026-1-5'), isNull);
      expect(parseScheduleDate(''), isNull);

      expect(parseScheduleTime('00:00'), (hour: 0, minute: 0));
      expect(parseScheduleTime('09:07'), (hour: 9, minute: 7));
      expect(parseScheduleTime('23:59'), (hour: 23, minute: 59));
      expect(parseScheduleTime('24:00'), isNull);
      expect(parseScheduleTime('12:60'), isNull);
      expect(parseScheduleTime('9:07'), isNull);
      expect(parseScheduleTime(''), isNull);
    });

    test('月历网格周一对齐、跨年切月与闰年二月准确', () {
      expect(shiftCalendarMonth(2026, 12, 1), DateTime(2027, 1, 1));
      expect(shiftCalendarMonth(2026, 1, -1), DateTime(2025, 12, 1));

      final dec2026 = buildCalendarMonthGrid(2026, 12);
      expect(dec2026.length, 42);
      expect(dec2026.first.date.weekday, DateTime.monday);
      expect(dec2026.last.date.weekday, DateTime.sunday);
      expect(dec2026.where((c) => c.inMonth).length, 31);
      expect(
        dec2026.any((c) => !c.inMonth && c.date == DateTime(2027, 1, 1)),
        isTrue,
      );

      final feb2028 = buildCalendarMonthGrid(2028, 2);
      expect(feb2028.where((c) => c.inMonth).length, 29);
      expect(
        feb2028.any((c) => c.inMonth && c.date == DateTime(2028, 2, 29)),
        isTrue,
      );

      final feb2026 = buildCalendarMonthGrid(2026, 2);
      expect(feb2026.where((c) => c.inMonth).length, 28);
    });

    test('中文相对日期与时段文案', () {
      final ref = DateTime(2026, 12, 28);
      expect(scheduleDateRelativeLabel(DateTime(2026, 12, 28), ref), '今天');
      expect(scheduleDateRelativeLabel(DateTime(2026, 12, 29), ref), '明天');
      expect(scheduleDateRelativeLabel(DateTime(2026, 12, 30), ref), '后天');
      expect(scheduleDateRelativeLabel(DateTime(2026, 12, 27), ref), '昨天');
      expect(scheduleDateRelativeLabel(DateTime(2027, 1, 2), ref), '5 天后');

      expect(scheduleTimePeriodLabel(2), '凌晨');
      expect(scheduleTimePeriodLabel(9), '上午');
      expect(scheduleTimePeriodLabel(12), '中午');
      expect(scheduleTimePeriodLabel(15), '下午');
      expect(scheduleTimePeriodLabel(21), '晚上');
    });
  });

  group('日期选择弹窗交互、跨年跨月与取消/确定', () {
    testWidgets('跨年快捷项、上下月切换、取消不修改与确定回写', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final dateCtrl = TextEditingController(text: '2026-12-31');
      final timeCtrl = TextEditingController(text: '');
      addTearDown(() {
        dateCtrl.dispose();
        timeCtrl.dispose();
      });

      int changeCount = 0;
      await t.pumpWidget(
        _pickerHarness(
          dateController: dateCtrl,
          timeController: timeCtrl,
          referenceNow: DateTime(2026, 12, 31, 10, 0),
          onChanged: () => changeCount++,
        ),
      );
      await t.pumpAndSettle();

      // 初始显示两个清晰触控目标，隐藏手动键盘输入框
      expect(
        find.byKey(const ValueKey('schedule_date_trigger')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('schedule_time_trigger')),
        findsOneWidget,
      );
      expect(find.text('12月31日'), findsOneWidget);
      expect(find.text('全天'), findsOneWidget);
      expect(find.byKey(const ValueKey('date')), findsNothing);
      expect(find.byKey(const ValueKey('time')), findsNothing);

      // 打开日期弹窗：高亮今日并支持「明天」跨年滚动到 2027-01-01
      await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_date_sheet')), findsOneWidget);
      expect(find.text('2026年12月'), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar_today_dot')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('date_shortcut_tomorrow')));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        '2027年1月1日 周五',
      );

      // 取消不修改控制器
      await t.tap(find.byKey(const ValueKey('date_sheet_cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_date_sheet')), findsNothing);
      expect(dateCtrl.text, '2026-12-31');
      expect(changeCount, 0);

      // 重新打开，测试「后天」、上/下月翻页并选中 2027-02-15 确认
      await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('date_shortcut_day_after')));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        '2027年1月2日 周六',
      );

      await t.tap(find.byKey(const ValueKey('date_prev_month')));
      await t.pumpAndSettle();
      expect(find.text('2026年12月'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('date_next_month')));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('date_next_month')));
      await t.pumpAndSettle();
      expect(find.text('2027年2月'), findsOneWidget);

      final feb15 = find.byKey(const ValueKey('calendar_day_2027-02-15'));
      await t.ensureVisible(feb15);
      await t.pumpAndSettle();
      await t.tap(feb15);
      await t.pumpAndSettle();
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        '2027年2月15日 周一',
      );

      await t.tap(find.byKey(const ValueKey('date_sheet_confirm')));
      await t.pumpAndSettle();
      expect(dateCtrl.text, '2027-02-15');
      expect(changeCount, 1);
      expect(find.text('2027年2月15日'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('闰年 2 月 29 日与 3 月 1 日跨月滚动准确', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final dateCtrl = TextEditingController(text: '2028-02-28');
      final timeCtrl = TextEditingController(text: '');
      addTearDown(() {
        dateCtrl.dispose();
        timeCtrl.dispose();
      });

      await t.pumpWidget(
        _pickerHarness(
          dateController: dateCtrl,
          timeController: timeCtrl,
          referenceNow: DateTime(2028, 2, 28, 9, 0),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('date_shortcut_tomorrow')));
      await t.pumpAndSettle();
      expect(find.text('2028年2月'), findsOneWidget);
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        '2028年2月29日 周二',
      );
      await t.tap(find.byKey(const ValueKey('date_sheet_confirm')));
      await t.pumpAndSettle();
      expect(dateCtrl.text, '2028-02-29');

      await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('date_shortcut_day_after')));
      await t.pumpAndSettle();
      expect(find.text('2028年3月'), findsOneWidget);
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        '2028年3月1日 周三',
      );
      await t.tap(find.byKey(const ValueKey('date_sheet_confirm')));
      await t.pumpAndSettle();
      expect(dateCtrl.text, '2028-03-01');
      expect(t.takeException(), isNull);
    });
  });

  group('时间双滚轮、分钟精度、手势隔离、全天与取消/确定', () {
    testWidgets('独立 24 小时双滚轮滚动不误关弹窗、取消不修改与确定回写', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final dateCtrl = TextEditingController(text: '2026-12-28');
      final timeCtrl = TextEditingController(text: '09:00');
      addTearDown(() {
        dateCtrl.dispose();
        timeCtrl.dispose();
      });

      await t.pumpWidget(
        _pickerHarness(
          dateController: dateCtrl,
          timeController: timeCtrl,
          referenceNow: DateTime(2026, 12, 28, 9, 0),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('schedule_time_trigger')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_time_sheet')), findsOneWidget);
      expect(_firstTextIn(t, const ValueKey('time_sheet_preview')), '09:00');

      final hourWheel = find.byKey(const ValueKey('time_wheel_hour'));
      final minuteWheel = find.byKey(const ValueKey('time_wheel_minute'));

      // 向上拖动小时滚轮 (+2h) 与分钟滚轮 (+1m，验证分钟级精度)
      await t.drag(hourWheel, const Offset(0, -104));
      await t.pumpAndSettle();
      await t.drag(minuteWheel, const Offset(0, -62));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('schedule_time_sheet')), findsOneWidget);
      final afterUpDrag = _firstTextIn(t, const ValueKey('time_sheet_preview'));
      final parsedUp = parseScheduleTime(afterUpDrag);
      expect(parsedUp, isNotNull);
      expect(parsedUp!.hour, greaterThan(9));
      expect(parsedUp.minute, greaterThan(0));

      // 向下大幅拖动小时滚轮不应触发父级 SnapSheetRoute 关闭
      await t.drag(hourWheel, const Offset(0, 140));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_time_sheet')), findsOneWidget);
      final afterDownDrag = _firstTextIn(
        t,
        const ValueKey('time_sheet_preview'),
      );
      final parsedDown = parseScheduleTime(afterDownDrag);
      expect(parsedDown, isNotNull);
      expect(parsedDown!.hour, lessThan(parsedUp.hour));
      expect(parsedDown.minute, parsedUp.minute);

      // 取消不修改原控制器
      await t.tap(find.byKey(const ValueKey('time_sheet_cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_time_sheet')), findsNothing);
      expect(timeCtrl.text, '09:00');

      // 重新打开、滚动两列滚轮并确认回写
      await t.tap(find.byKey(const ValueKey('schedule_time_trigger')));
      await t.pumpAndSettle();
      await t.drag(hourWheel, const Offset(0, -104));
      await t.pumpAndSettle();
      await t.drag(minuteWheel, const Offset(0, -62));
      await t.pumpAndSettle();

      final confirmedPreview = _firstTextIn(
        t,
        const ValueKey('time_sheet_preview'),
      );
      expect(parseScheduleTime(confirmedPreview), isNotNull);
      expect(confirmedPreview, isNot('09:00'));

      await t.tap(find.byKey(const ValueKey('time_sheet_confirm')));
      await t.pumpAndSettle();
      expect(timeCtrl.text, confirmedPreview);
      expect(find.text(confirmedPreview), findsOneWidget);

      // 重新打开切换至「全天」并确认清空时刻
      await t.tap(find.byKey(const ValueKey('schedule_time_trigger')));
      await t.pumpAndSettle();
      final allDaySegment = find.descendant(
        of: find.byKey(const ValueKey('time_mode_selector')),
        matching: find.text('全天'),
      );
      await t.tap(allDaySegment);
      await t.pumpAndSettle();
      expect(_firstTextIn(t, const ValueKey('time_sheet_preview')), '全天');

      // 在全天状态下拖动滚轮区域边缘也不应关闭弹窗
      await t.drag(
        find.byKey(const ValueKey('time_wheels_area')),
        const Offset(0, 120),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('schedule_time_sheet')), findsOneWidget);

      await t.tap(allDaySegment);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('time_sheet_confirm')));
      await t.pumpAndSettle();
      expect(timeCtrl.text, '');
      expect(find.text('全天'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('触控微调与快速确认', () {
    late TextEditingController date, time;
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> start(
      WidgetTester t, {
      String clock = '00:00',
      String day = '2026-12-15',
    }) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      date = TextEditingController(text: day);
      time = TextEditingController(text: clock);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        date.dispose();
        time.dispose();
      });
      await t.pumpWidget(
        _pickerHarness(
          dateController: date,
          timeController: time,
          referenceNow: DateTime(2026, 12, 15),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> tap(WidgetTester t, String id) async {
      await t.tap(key(id));
      await t.pumpAndSettle();
    }

    String preview(WidgetTester t) =>
        _firstTextIn(t, const ValueKey('time_sheet_preview'));
    testWidgets('零点向下各滑一格到 23:59，再返回零点，日期不联动', (t) async {
      await start(t);
      await tap(t, 'schedule_time_trigger');
      for (final delta in [62.0, -62.0]) {
        for (final wheel in ['minute', 'hour']) {
          await t.drag(key('time_wheel_$wheel'), Offset(0, delta));
          await t.pumpAndSettle();
          if (wheel == 'minute')
            expect(preview(t), delta > 0 ? '00:59' : '23:00');
        }
        expect(preview(t), delta > 0 ? '23:59' : '00:00');
      }
      await tap(t, 'time_sheet_confirm');
      expect(time.text, '00:00');
      expect(date.text, '2026-12-15');
    });
    testWidgets('全天点常用分钟后立刻确定，再次进入修改后取消', (t) async {
      await start(t, clock: '');
      await tap(t, 'schedule_time_trigger');
      for (final minute in ['15', '30', '00']) {
        await tap(t, 'time_quick_$minute');
        expect(preview(t), '09:$minute');
        expect(time.text, isEmpty);
      }
      await t.tap(key('time_quick_45'));
      await t.pump();
      await tap(t, 'time_sheet_confirm');
      expect(time.text, '09:45');
      await tap(t, 'schedule_time_trigger');
      await tap(t, 'time_quick_00');
      await t.drag(key('time_wheel_minute'), const Offset(0, 62));
      await t.pumpAndSettle();
      expect(preview(t), '09:59');
      await tap(t, 'time_sheet_cancel');
      expect(time.text, '09:45');
    });
    testWidgets('快速滚动中切换全天，惯性结束后仍为全天', (t) async {
      await start(t, clock: '17:24');
      await tap(t, 'schedule_time_trigger');
      await t.fling(key('time_wheel_minute'), const Offset(0, -80), 2500);
      await t.pump(const Duration(milliseconds: 40));
      await t.tap(
        find.descendant(
          of: key('time_mode_selector'),
          matching: find.text('全天'),
        ),
      );
      await t.pumpAndSettle();
      expect(preview(t), '全天');
      await tap(t, 'time_sheet_confirm');
      expect(time.text, isEmpty);
    });
    testWidgets('跨年左右翻月，浏览不改变日期，点击与翻页同步', (t) async {
      await start(t);
      await tap(t, 'schedule_date_trigger');
      Future<void> swipe(String day, double dx) async {
        await t.drag(key('calendar_day_$day'), Offset(dx, 0));
        await t.pumpAndSettle();
      }

      await swipe('2026-12-16', -270);
      expect(find.text('2027年1月'), findsOneWidget);
      expect(
        _firstTextIn(t, const ValueKey('date_sheet_preview')),
        contains('2026年12月15日'),
      );
      await swipe('2027-01-14', 270);
      expect(find.text('2026年12月'), findsOneWidget);
      await tap(t, 'date_next_month');
      await tap(t, 'calendar_day_2027-01-20');
      await tap(t, 'date_sheet_confirm');
      expect(date.text, '2027-01-20');
    });
    testWidgets('点选相邻的分钟数立即确认，结果应与所点数字一致', (t) async {
      await start(t, clock: '11:59');
      await tap(t, 'schedule_time_trigger');
      final wheel = key('time_wheel_minute');
      await t.tap(find.descendant(of: wheel, matching: find.text('00')));
      await t.pump();
      await tap(t, 'time_sheet_confirm');
      expect(time.text, '11:00');
      expect(date.text, '2026-12-15');
    });

    testWidgets('连续翻月后点今天，避免旧动画覆盖快捷选择', (t) async {
      await start(t, day: '2029-11-08');
      await tap(t, 'schedule_date_trigger');
      await t.tap(key('date_next_month'));
      await t.pump(const Duration(milliseconds: 85));
      await tap(t, 'date_shortcut_today');
      expect(find.text('2026年12月'), findsOneWidget);
      await tap(t, 'date_sheet_confirm');
      expect(date.text, '2026-12-15');
    });

    for (final boundary in [
      ('1971-01-03', '1971年1月', 'prev'),
      ('9999-12-31', '9999年12月', 'next'),
    ]) {
      testWidgets('日历在 ${boundary.$2} 停止翻页', (t) async {
        await start(t, day: boundary.$1);
        await tap(t, 'schedule_date_trigger');
        await t.tap(key('date_${boundary.$3}_month'), warnIfMissed: false);
        await t.pumpAndSettle();
        expect(find.text(boundary.$2), findsOneWidget);
        await tap(t, 'date_sheet_confirm');
        expect(date.text, boundary.$1);
      });
    }

    test('预览和保存采用相同年份下限', () {
      expect(parseScheduleDate('1970-12-31'), isNull);
      expect(parseScheduleDate('1971-01-01'), DateTime(1971));
      expect(parseScheduleDate('9999-12-31'), DateTime(9999, 12, 31));
    });
  });

  group('手动键盘回退输入与双向同步', () {
    testWidgets('默认折叠，点击展开后复用原控制器并与触控目标双向同步', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final dateCtrl = TextEditingController(text: '2026-12-28');
      final timeCtrl = TextEditingController(text: '');
      addTearDown(() {
        dateCtrl.dispose();
        timeCtrl.dispose();
      });

      await t.pumpWidget(
        _pickerHarness(
          dateController: dateCtrl,
          timeController: timeCtrl,
          referenceNow: DateTime(2026, 12, 28, 9, 0),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('date')), findsNothing);
      expect(find.byKey(const ValueKey('time')), findsNothing);

      // 显式展开手动输入
      await t.tap(find.byKey(const ValueKey('schedule_keyboard_toggle')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('schedule_keyboard_fallback')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('date')), findsOneWidget);
      expect(find.byKey(const ValueKey('time')), findsOneWidget);

      // 只敲数字，完整时自动添加分隔符。无效日期仍由预览标出。
      await t.enterText(find.byKey(const ValueKey('date')), '20280229');
      await t.enterText(find.byKey(const ValueKey('time')), '0905');
      await t.pumpAndSettle();
      expect(dateCtrl.text, '2028-02-29');
      expect(timeCtrl.text, '09:05');
      await t.enterText(find.byKey(const ValueKey('time')), '09:0');
      await t.pumpAndSettle();
      expect(timeCtrl.text, '09:0');
      await t.enterText(find.byKey(const ValueKey('time')), '');
      await t.pumpAndSettle();
      expect(find.text('全天'), findsWidgets);

      // 直接键入日期和时刻，上方触控卡片实时同步
      await t.enterText(find.byKey(const ValueKey('date')), '2027-03-18');
      await t.enterText(find.byKey(const ValueKey('time')), '18:45');
      await t.pumpAndSettle();

      expect(dateCtrl.text, '2027-03-18');
      expect(timeCtrl.text, '18:45');
      expect(find.text('2027年3月18日'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('schedule_time_trigger')),
          matching: find.text('18:45'),
        ),
        findsOneWidget,
      );

      // 键入非法日期时触控卡片明确提示错误
      await t.enterText(find.byKey(const ValueKey('date')), '2027-02-30');
      await t.pumpAndSettle();
      expect(find.text('格式有误，点此重选'), findsOneWidget);

      // 收起键盘输入后文本框移除但控制器值保留
      await t.tap(find.byKey(const ValueKey('schedule_keyboard_toggle')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('date')), findsNothing);
      expect(find.byKey(const ValueKey('time')), findsNothing);
      expect(timeCtrl.text, '18:45');
      expect(t.takeException(), isNull);
    });
  });

  group('320dp 1.4x 响应式与浅色/深色主题', () {
    for (final dark in [false, true]) {
      testWidgets('320dp / 1.4x / dark=$dark 完整交互无溢出且滚动不误关', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 640);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final dateCtrl = TextEditingController(text: '2026-12-28');
        final timeCtrl = TextEditingController(text: '14:20');
        addTearDown(() {
          dateCtrl.dispose();
          timeCtrl.dispose();
        });

        await t.pumpWidget(
          _pickerHarness(
            dateController: dateCtrl,
            timeController: timeCtrl,
            referenceNow: DateTime(2026, 12, 28, 9, 0),
            dark: dark,
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        // 打开日期弹窗，向下拖动内容区不误关，点明天并确认
        await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
        await t.pumpAndSettle();
        await t.drag(
          find.byKey(const ValueKey('date_sheet_scroll')),
          const Offset(0, 120),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('schedule_date_sheet')),
          findsOneWidget,
        );

        await t.tap(find.byKey(const ValueKey('date_shortcut_tomorrow')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('date_sheet_confirm')));
        await t.pumpAndSettle();
        expect(dateCtrl.text, '2026-12-29');

        // 打开时间弹窗，拖动双滚轮不误关并确认
        await t.tap(find.byKey(const ValueKey('schedule_time_trigger')));
        await t.pumpAndSettle();
        await t.drag(
          find.byKey(const ValueKey('time_wheel_hour')),
          const Offset(0, -108),
        );
        await t.pumpAndSettle();
        await t.drag(
          find.byKey(const ValueKey('time_wheel_minute')),
          const Offset(0, -68),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('schedule_time_sheet')),
          findsOneWidget,
        );
        final preview = _firstTextIn(t, const ValueKey('time_sheet_preview'));
        expect(parseScheduleTime(preview), isNotNull);

        await t.tap(find.byKey(const ValueKey('time_sheet_confirm')));
        await t.pumpAndSettle();
        expect(timeCtrl.text, preview);

        // 展开键盘回退在 320dp 1.4x 下无溢出
        await t.tap(find.byKey(const ValueKey('schedule_keyboard_toggle')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('date')), findsOneWidget);
        expect(find.byKey(const ValueKey('time')), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  test('只提示尚未到期但全部提醒时间已过的待办，尊重关闭、全天、跨年及多提醒', () {
    final now = DateTime(2026, 12, 31, 23, 55);
    List<int>? hint(
      Data task, {
      Data config = const {},
      String time = '00:05',
      String date = '2027-01-01',
    }) => missedReminderLeads(task, config, date, time, now);
    expect(hint({}), [30]);
    expect(
      hint({
        'remindLeads': [60, 10],
      }),
      [10, 60],
    );
    expect(
      hint({
        'remindLeads': [60, 10],
      }, time: '00:06'),
      isNull,
    );
    expect(hint({'remindMinutes': -1}), isNull);
    expect(hint({'remindMinutes': 0}), isNull);
    expect(hint({'done': true}), isNull);
    expect(hint({'cancelled': true}), isNull);
    expect(hint({}, config: {'remindEnabled': false}), isNull);
    expect(hint({}, config: {'remindMinutes': 0}), isNull);
    expect(hint({}, time: ''), isNull);
    expect(hint({}, date: '2026-12-31'), isNull);
  });

  group('新建待办表单集成与保存校验', () {
    testWidgets('临近截止新建时可主动加上准时提醒，保留原提前量并写入待办', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final savedPayloads = <Map<String, dynamic>>[];
      final state = <String, dynamic>{
        'items': <Map<String, dynamic>>[],
        'dark': false,
        'quality': 0,
        'target': '测试群',
        'auto': false,
        'connected': true,
      };
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'save') {
          final payload = Map<String, dynamic>.from(
            jsonDecode(call.arguments as String) as Map,
          );
          savedPayloads.add(payload);
          state['items'] = [payload];
          return jsonEncode({...state, 'changedItem': payload});
        }
        return jsonEncode(state);
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      // 点击首页新建按钮弹出新建待办 sheet
      await t.tap(find.byKey(const ValueKey('home_add_button')));
      await t.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('schedule_date_trigger')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('schedule_time_trigger')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('date')), findsNothing);
      expect(find.byKey(const ValueKey('time')), findsNothing);

      // 填写标题
      await t.enterText(find.byKey(const ValueKey('name')), '提交实验报告');
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('schedule_keyboard_toggle')));
      await t.pumpAndSettle();
      final at = DateTime.now().add(const Duration(minutes: 5));
      await t.enterText(find.byKey(const ValueKey('date')), ymd(at));
      await t.enterText(find.byKey(const ValueKey('time')), hm(at));
      await t.pumpAndSettle();
      final suggested = find.text('加上准时提醒');
      expect(suggested, findsOneWidget);
      await t.ensureVisible(suggested);
      await t.pumpAndSettle();
      await t.tap(suggested);
      await t.pumpAndSettle();
      expect(suggested, findsNothing);
      await t.tap(find.text('保存待办'));
      await t.pumpAndSettle();
      expect(savedPayloads.single['remindLeads'], [0, 30]);
      expect(savedPayloads.single['remindMinutes'], 0);
      expect(t.takeException(), isNull);
    });

    testWidgets('通过 Preview 新建待办弹窗选择日期与时间后正常通过 saveTask 校验', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final savedPayloads = <Map<String, dynamic>>[];
      final state = <String, dynamic>{
        'items': <Map<String, dynamic>>[],
        'dark': false,
        'quality': 0,
        'target': '测试群',
        'auto': false,
        'connected': true,
      };
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'save') {
          final payload = Map<String, dynamic>.from(
            jsonDecode(call.arguments as String) as Map,
          );
          savedPayloads.add(payload);
          state['items'] = [payload];
          return jsonEncode({...state, 'changedItem': payload});
        }
        return jsonEncode(state);
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      // 点击首页新建按钮弹出新建待办 sheet
      await t.tap(find.byKey(const ValueKey('home_add_button')));
      await t.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('schedule_date_trigger')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('schedule_time_trigger')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('date')), findsNothing);
      expect(find.byKey(const ValueKey('time')), findsNothing);

      // 填写标题
      await t.enterText(find.byKey(const ValueKey('name')), '提交实验报告');
      await t.pumpAndSettle();

      // 选择明天
      await t.tap(find.byKey(const ValueKey('schedule_date_trigger')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('date_shortcut_tomorrow')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('date_sheet_confirm')));
      await t.pumpAndSettle();

      // 选择指定时刻（默认 09:00，向下拖动分钟滚轮使其为非整点）
      await t.tap(find.byKey(const ValueKey('schedule_time_trigger')));
      await t.pumpAndSettle();
      final timedSeg = find.descendant(
        of: find.byKey(const ValueKey('time_mode_selector')),
        matching: find.text('指定时刻'),
      );
      await t.tap(timedSeg);
      await t.pumpAndSettle();
      await t.drag(
        find.byKey(const ValueKey('time_wheel_minute')),
        const Offset(0, -64),
      );
      await t.pumpAndSettle();
      final chosenClock = _firstTextIn(t, const ValueKey('time_sheet_preview'));
      final parsedClock = parseScheduleTime(chosenClock);
      expect(parsedClock, isNotNull);
      await t.tap(find.byKey(const ValueKey('time_sheet_confirm')));
      await t.pumpAndSettle();

      // 保存待办并校验通过 saveTask 的结果
      await t.tap(find.text('保存待办'));
      await t.pumpAndSettle();

      expect(savedPayloads.length, 1);
      final saved = savedPayloads.first;
      expect(saved['name'], '提交实验报告');
      expect(saved['timed'], isTrue);
      final savedAt = DateTime.fromMillisecondsSinceEpoch(saved['at'] as int);
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      expect(ymd(savedAt), ymd(tomorrow));
      expect(hm(savedAt), chosenClock);
      expect(t.takeException(), isNull);
    });
  });
}

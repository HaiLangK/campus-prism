import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  group('task_options 纯逻辑与数据契约', () {
    test('重复模式与 ISO 1..7 星期规范化及中文摘要', () {
      expect(normalizeRepeatMode(null), 'none');
      expect(normalizeRepeatMode('invalid'), 'none');
      expect(normalizeRepeatMode('daily'), 'daily');
      expect(normalizeRepeatMode('weekly'), 'weekly');
      expect(normalizeRepeatMode('monthly'), 'monthly');
      expect(normalizeRepeatMode('custom'), 'custom');

      expect(normalizeRepeatDays([5, 1, 3, 1, 0, 8, -2]), [1, 3, 5]);
      expect(normalizeRepeatDays('bad'), isEmpty);

      expect(repeatSummaryLabel('none', const []), '不重复');
      expect(repeatSummaryLabel('daily', const []), '每天');
      expect(repeatSummaryLabel('weekly', const []), '每周');
      expect(repeatSummaryLabel('monthly', const []), '每月');
      expect(repeatSummaryLabel('custom', const [2]), '每周二');
      expect(repeatSummaryLabel('custom', const [5, 1, 3]), '周一、三、五');
      expect(repeatSummaryLabel('custom', const [1, 2, 3, 4, 5]), '工作日');
      expect(repeatSummaryLabel('custom', const [6, 7]), '周末');
      expect(
        repeatSummaryLabel('custom', const [1, 2, 3, 4, 5, 6, 7]),
        '周一至周日',
      );
    });

    test('子任务规范化与进度摘要', () {
      expect(normalizeSubtasks(null), isEmpty);
      final parsed = normalizeSubtasks([
        {'title': '  准备PPT ', 'done': true},
        {'title': '   ', 'done': false},
        'ignored',
        {'title': '打印材料', 'done': false},
      ]);
      expect(parsed, [
        {'title': '准备PPT', 'done': true},
        {'title': '打印材料', 'done': false},
      ]);
      expect(subtasksSummaryLabel(const []), '无子任务');
      expect(
        subtasksSummaryLabel([
          {'title': 'A', 'done': false},
          {'title': 'B', 'done': false},
        ]),
        '2 项',
      );
      expect(subtasksSummaryLabel(parsed), '1/2 已完成');
    });

    test('自定义分类复用、内置标签保底与颜色适配', () {
      final existing = [
        Task({
          'id': '1',
          'tag': '社团活动',
          'tagIcon': '🎸',
          'tagColor': 0xff007aff,
        }),
        Task({
          'id': '2',
          'tag': '社团活动',
          'tagIcon': '🎵',
          'tagColor': 0xffe04882,
        }),
        Task({'id': '3', 'tag': '课程考试'}),
      ];
      final presets = collectCategoryPresets(
        existing,
        currentDraft: {'tag': '实验室', 'tagIcon': '🧪', 'tagColor': 0xff2e9e5b},
      );
      expect(presets.take(tags.length).map((e) => e.name).toList(), tags);
      final club = presets.firstWhere((e) => e.name == '社团活动');
      expect(club.icon, '🎵');
      expect(club.color, 0xffe04882);
      final lab = presets.firstWhere((e) => e.name == '实验室');
      expect(lab.icon, '🧪');
      expect(lab.color, 0xff2e9e5b);

      expect(hasCustomCategory({'tag': '课程考试'}), isFalse);
      expect(hasCustomCategory({'tag': '实验室'}), isTrue);
      expect(hasCustomCategory({'tag': '课程考试', 'tagIcon': '📚'}), isTrue);

      const inkColor = Color(0xff111111);
      expect(
        adaptCategoryColor(
          0xff007aff,
          dark: false,
          monochrome: true,
          ink: inkColor,
        ),
        inkColor,
      );
    });

    test('多提醒提前量解析与旧版 remindMinutes 兼容', () {
      expect(parseRemindLeads(null), isNull);
      expect(parseRemindLeads([60, 10, 999, 10, 0]), [0, 10, 60]);

      expect(effectiveRemindLeads({}), isNull);
      expect(remindSummaryLabel({}), '跟随默认');

      expect(effectiveRemindLeads({'remindMinutes': -1}), isEmpty);
      expect(remindSummaryLabel({'remindMinutes': -1}), '不提醒');

      expect(effectiveRemindLeads({'remindMinutes': 30}), [30]);
      expect(remindSummaryLabel({'remindMinutes': 30}), '提前 30 分钟');

      expect(
        effectiveRemindLeads({
          'remindLeads': [1440, 0, 10],
          'remindMinutes': -1,
        }),
        [0, 10, 1440],
      );
      expect(
        remindSummaryLabel({
          'remindLeads': [0, 15],
        }),
        '准时、前15分钟',
      );
      expect(
        remindSummaryLabel({
          'remindLeads': [0, 10, 60],
        }),
        '准时、前10分钟 等 3 项',
      );
    });
  });

  Map<String, dynamic> buildState({
    bool dark = false,
    List<Map<String, dynamic>>? items,
  }) => {
    'items': items ?? <Map<String, dynamic>>[],
    'dark': dark,
    'themeMode': dark ? 'dark' : 'light',
    'quality': 0,
    'target': '测试学院群',
    'auto': false,
    'connected': true,
    'remindEnabled': true,
    'remindMinutes': 30,
  };

  void installMockBridge(
    Map<String, dynamic> state, {
    required List<Map<String, dynamic>> savedLog,
  }) {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'save') {
        final saved = Map<String, dynamic>.from(
          jsonDecode(call.arguments as String) as Map,
        );
        savedLog.add(saved);
        final list = (state['items'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final idx = list.indexWhere((e) => e['id'] == saved['id']);
        if (idx >= 0) {
          list[idx] = saved;
        } else {
          list.add(saved);
        }
        state['items'] = list;
      }
      return jsonEncode(state);
    });
  }

  Future<void> tapFinder(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> enterInto(WidgetTester t, Finder f, String text) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.enterText(f, text);
    await t.pumpAndSettle();
  }

  testWidgets('重复周期（每天/每周/每月/自定义 ISO 1..7 星期）编辑、保存与详情展示', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final saved = <Map<String, dynamic>>[];
    final state = buildState();
    installMockBridge(state, savedLog: saved);

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    await tapFinder(t, find.byKey(const ValueKey('home_add_button')));
    await enterInto(t, find.byKey(const ValueKey('name')), '每周例会');

    await tapFinder(t, find.byKey(const ValueKey('task_opt_repeat_header')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_mode_daily')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_mode_weekly')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_mode_monthly')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_mode_custom')));

    // 先选周末 [6, 7]，再切换为 [1, 3, 5] 确保与测试运行日期无关
    await tapFinder(t, find.byKey(const ValueKey('repeat_preset_weekend')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_day_1')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_day_3')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_day_5')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_day_6')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_day_7')));

    await tapFinder(t, find.text('保存待办'));
    expect(saved.length, 1);
    expect(saved.last['repeat'], 'custom');
    expect(saved.last['repeatDays'], [1, 3, 5]);

    await tapFinder(t, find.text('每周例会'));
    expect(find.byKey(const ValueKey('detail_repeat_badge')), findsOneWidget);
    expect(find.text('重复 · 周一、三、五'), findsOneWidget);

    // 切回不重复，清理 repeatDays
    await tapFinder(t, find.text('编辑'));
    await tapFinder(t, find.byKey(const ValueKey('task_opt_repeat_header')));
    await tapFinder(t, find.byKey(const ValueKey('repeat_mode_none')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last['repeat'], 'none');
    expect(saved.last.containsKey('repeatDays'), isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('子任务添加、编辑、勾选、排序、移除及详情页一键勾选同步保存', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final saved = <Map<String, dynamic>>[];
    final state = buildState();
    installMockBridge(state, savedLog: saved);

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    await tapFinder(t, find.byKey(const ValueKey('home_add_button')));
    await enterInto(t, find.byKey(const ValueKey('name')), '答辩筹备');

    await tapFinder(t, find.byKey(const ValueKey('task_opt_subtasks_header')));

    for (final title in ['准备材料', '打印签到表', '预约教室']) {
      await enterInto(
        t,
        find.byKey(const ValueKey('subtask_add_input')),
        title,
      );
      await tapFinder(t, find.byKey(const ValueKey('subtask_add_btn')));
    }

    // 行内编辑第 2 项并勾选第 1 项
    await enterInto(
      t,
      find.byKey(const ValueKey('subtask_input_1')),
      '双面打印签到表',
    );
    await tapFinder(t, find.byKey(const ValueKey('subtask_tick_0')));

    // 将第 3 项上移至第 2 位，然后删除移至末尾的项
    await tapFinder(t, find.byKey(const ValueKey('subtask_up_2')));
    await tapFinder(t, find.byKey(const ValueKey('subtask_remove_2')));

    await tapFinder(t, find.text('保存待办'));
    expect(saved.length, 1);
    expect(saved.last['subtasks'], [
      {'title': '准备材料', 'done': true},
      {'title': '预约教室', 'done': false},
    ]);

    // 打开待办详情，验证子任务清单与勾选同步保存
    await tapFinder(t, find.text('答辩筹备'));
    expect(find.byKey(const ValueKey('task_extras_tile')), findsOneWidget);
    expect(find.text('子任务清单'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);

    await tapFinder(t, find.byKey(const ValueKey('detail_subtask_1')));
    expect(saved.length, 2);
    expect(saved.last['subtasks'], [
      {'title': '准备材料', 'done': true},
      {'title': '预约教室', 'done': true},
    ]);
    expect(find.text('全部完成'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('自定义分类（名称、图标、颜色）创建与跨任务复用，并兼容内置标签', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final saved = <Map<String, dynamic>>[];
    final state = buildState();
    installMockBridge(state, savedLog: saved);

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    await tapFinder(t, find.byKey(const ValueKey('home_add_button')));
    await enterInto(t, find.byKey(const ValueKey('name')), '合唱团排练');

    await tapFinder(t, find.byKey(const ValueKey('task_opt_category_header')));
    await tapFinder(t, find.byKey(const ValueKey('category_custom_toggle')));
    await enterInto(
      t,
      find.byKey(const ValueKey('category_custom_name')),
      '社团排练',
    );
    await tapFinder(t, find.byKey(const ValueKey('category_emoji_🎵')));
    await tapFinder(t, find.byKey(const ValueKey('category_color_ff007aff')));
    await tapFinder(t, find.byKey(const ValueKey('category_custom_apply')));

    await tapFinder(t, find.text('保存待办'));
    expect(saved.last['tag'], '社团排练');
    expect(saved.last['tagIcon'], '🎵');
    expect(saved.last['tagColor'], 0xff007aff);

    await tapFinder(t, find.text('合唱团排练'));
    expect(
      find.byKey(const ValueKey('detail_custom_category')),
      findsOneWidget,
    );
    expect(find.text('社团排练'), findsWidgets);
    await tapFinder(t, find.byKey(const ValueKey('secondary_back')));

    // 新建第二条待办时自动复用已存在的自定义分类，也可切回内置标签
    await tapFinder(t, find.byKey(const ValueKey('home_add_button')));
    await enterInto(t, find.byKey(const ValueKey('name')), '二次排练');
    await tapFinder(t, find.byKey(const ValueKey('task_opt_category_header')));
    expect(find.byKey(const ValueKey('category_chip_社团排练')), findsOneWidget);
    expect(find.byKey(const ValueKey('category_chip_学院讲座')), findsOneWidget);

    await tapFinder(t, find.byKey(const ValueKey('category_chip_社团排练')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last['tag'], '社团排练');
    expect(saved.last['tagIcon'], '🎵');
    expect(saved.last['tagColor'], 0xff007aff);

    // 切回内置标签时清除自定义 icon/color 保持旧版兼容
    await tapFinder(t, find.text('二次排练'));
    await tapFinder(t, find.text('编辑'));
    await tapFinder(t, find.byKey(const ValueKey('task_opt_category_header')));
    await tapFinder(t, find.byKey(const ValueKey('category_chip_学院讲座')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last['tag'], '学院讲座');
    expect(saved.last.containsKey('tagIcon'), isFalse);
    expect(saved.last.containsKey('tagColor'), isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('多提醒提前量芯片（含默认、不提醒）与旧版单提醒兼容', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final todayMs = DateTime(
      now.year,
      now.month,
      now.day,
      15,
      0,
    ).millisecondsSinceEpoch;
    final saved = <Map<String, dynamic>>[];
    final state = buildState(
      items: [
        {
          'id': 'legacy-1',
          'name': '旧版课程测验',
          'at': todayMs,
          'timed': true,
          'created': todayMs,
          'tag': '课程考试',
          'remindMinutes': 30,
          'active': true,
          'done': false,
        },
      ],
    );
    installMockBridge(state, savedLog: saved);

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 旧版任务详情不显示多余 extras 区块
    await tapFinder(t, find.text('旧版课程测验'));
    expect(find.byKey(const ValueKey('task_extras_tile')), findsNothing);

    // 编辑并升级为多提醒
    await tapFinder(t, find.text('编辑'));
    await tapFinder(t, find.byKey(const ValueKey('task_opt_remind_header')));
    await tapFinder(t, find.byKey(const ValueKey('remind_chip_0')));
    await tapFinder(t, find.byKey(const ValueKey('remind_chip_10')));
    await tapFinder(t, find.byKey(const ValueKey('remind_chip_60')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last['remindLeads'], [0, 10, 30, 60]);

    // 详情页展示全部提醒徽章
    await tapFinder(t, find.text('旧版课程测验'));
    expect(find.byKey(const ValueKey('task_extras_tile')), findsOneWidget);
    expect(find.text('提前 10 分钟'), findsOneWidget);
    expect(find.text('提前 1 小时'), findsOneWidget);

    // 切至不提醒：remindLeads 缺失且 remindMinutes == -1
    await tapFinder(t, find.text('编辑'));
    await tapFinder(t, find.byKey(const ValueKey('task_opt_remind_header')));
    await tapFinder(t, find.byKey(const ValueKey('remind_chip_off')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last.containsKey('remindLeads'), isFalse);
    expect(saved.last['remindMinutes'], -1);

    // 切回跟随默认：remindLeads 与 remindMinutes 均缺失
    await tapFinder(t, find.text('旧版课程测验'));
    await tapFinder(t, find.text('编辑'));
    await tapFinder(t, find.byKey(const ValueKey('task_opt_remind_header')));
    await tapFinder(t, find.byKey(const ValueKey('remind_chip_default')));
    await tapFinder(t, find.text('保存待办'));
    expect(saved.last.containsKey('remindLeads'), isFalse);
    expect(saved.last.containsKey('remindMinutes'), isFalse);
    expect(t.takeException(), isNull);
  });

  for (final cfg in [
    (label: 'small-light', size: const Size(320, 640), scale: 1.4, dark: false),
    (label: 'small-dark', size: const Size(320, 640), scale: 1.4, dark: true),
    (
      label: 'large-light',
      size: const Size(800, 1280),
      scale: 1.0,
      dark: false,
    ),
    (label: 'large-dark', size: const Size(800, 1280), scale: 1.0, dark: true),
  ]) {
    testWidgets('小屏大字号与大屏全展开无溢出 (${cfg.label})', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = cfg.size;
      t.platformDispatcher.textScaleFactorTestValue = cfg.scale;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final now = DateTime.now();
      final todayMs = DateTime(
        now.year,
        now.month,
        now.day,
        14,
        30,
      ).millisecondsSinceEpoch;
      final saved = <Map<String, dynamic>>[];
      final state = buildState(
        dark: cfg.dark,
        items: [
          {
            'id': 'rich-1',
            'name': '全功能展示待办事项',
            'place': '九龙湖教三201',
            'at': todayMs,
            'timed': true,
            'timeKind': 'event',
            'created': todayMs,
            'tag': '科研组会',
            'tagIcon': '🧪',
            'tagColor': 0xff5754cc,
            'repeat': 'custom',
            'repeatDays': [1, 3, 5],
            'remindLeads': [0, 10, 30, 1440],
            'remindMinutes': 0,
            'subtasks': [
              {'title': '整理周报数据', 'done': true},
              {'title': '核对实验图表', 'done': false},
              {'title': '准备提问清单', 'done': false},
            ],
            'active': true,
            'done': false,
          },
        ],
      );
      installMockBridge(state, savedLog: saved);

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      await tapFinder(t, find.text('全功能展示待办事项'));
      expect(find.byKey(const ValueKey('task_extras_tile')), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(t.takeException(), isNull);

      await tapFinder(t, find.text('编辑'));
      await tapFinder(
        t,
        find.byKey(const ValueKey('task_opt_category_header')),
      );
      await tapFinder(t, find.byKey(const ValueKey('category_custom_toggle')));
      await tapFinder(t, find.byKey(const ValueKey('task_opt_remind_header')));
      await tapFinder(t, find.byKey(const ValueKey('task_opt_repeat_header')));
      await tapFinder(
        t,
        find.byKey(const ValueKey('task_opt_subtasks_header')),
      );

      expect(
        find.byKey(const ValueKey('category_custom_editor')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('remind_chip_1440')), findsOneWidget);
      expect(find.byKey(const ValueKey('repeat_day_7')), findsOneWidget);
      expect(find.byKey(const ValueKey('subtask_input_2')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}

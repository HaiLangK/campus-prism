import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('截图导入只接受有效周次、时间与课程字段，并去重', () {
    final row = <String, dynamic>{
      'name': '线性代数',
      'place': '二楼',
      'weekday': 1,
      'from': '08:00',
      'to': '09:35',
      'first': 1,
      'last': 18,
      'parity': 0,
      'token': 'drop',
    };
    final term = <String, dynamic>{
      'weeks': 18,
      'courses': [
        {...row, 'weekday': 2},
      ],
    };
    final parsed = parseScan(
      jsonEncode({
        'courses': [
          row,
          row,
          {...row, 'weekday': 2},
          {...row, 'from': '8点'},
          {...row, 'last': 19},
          {...row, 'parity': 2, 'first': 3, 'last': 3},
          {...row, 'weekday': 0},
          null,
        ],
      }),
      term,
    );
    expect(parsed.invalid, 5);
    expect(parsed.duplicate, 2);
    expect(parsed.rows.single.containsKey('token'), false);
    expect(parsed.rows.single['name'], '线性代数');
    expect(() => parseScan('无数据', term), throwsFormatException);
    expect(() => parseScan('{"courses":true}', term), throwsFormatException);
  });
  test('图片请求仅包含用户选择的单张图、节次说明和学期周数', () {
    final body = scanRequest('YWJj', 'vision', 19, '第一节08:00');
    expect(body['model'], 'vision');
    expect(
      body['messages'][1]['content'][1]['image_url']['url'],
      'data:image/jpeg;base64,YWJj',
    );
    expect(jsonEncode(body), contains('第一节08:00'));
    expect(jsonEncode(body), contains('19周'));
    expect(() => endpointUri('http://example.org'), throwsFormatException);
  });
  test('教学周跨年、开学前、首尾周、单双周和周内排序', () {
    Data lesson(int d, int p, String at) => {
      'weekday': d,
      'from': at,
      'first': 1,
      'last': 3,
      'parity': p,
    };
    final t = <String, dynamic>{
      'start': '2026-12-28',
      'weeks': 3,
      'courses': [
        lesson(7, 0, '09:00'),
        lesson(1, 1, '11:00'),
        lesson(1, 2, '08:30'),
        lesson(1, 0, '08:00'),
      ],
    };
    expect(teachingWeek(t, DateTime(2026, 12, 27)), 0);
    expect(teachingWeek(t, DateTime(2027, 1, 3)), 1);
    expect(teachingWeek(t, DateTime(2027, 1, 4)), 2);
    expect(lessonsFor(t, 0), isEmpty);
    expect(lessonsFor(t, 1).map((c) => c['from']), ['08:00', '11:00', '09:00']);
    expect(lessonsFor(t, 2, 1).map((c) => c['from']), ['08:00', '08:30']);
    expect(lessonsFor(t, 3, 7), hasLength(1));
    expect(lessonsFor(t, 4), isEmpty);
  });
  test('考试倒计时过滤历史、已完成和未确认项，保留进行中及全天考试', () {
    final now = DateTime(2027, 1, 5, 8, 30);
    Task exam(
      int h, {
      bool done = false,
      bool active = true,
      bool timed = true,
      int? end,
    }) => Task({
      'tag': '课程考试',
      'at': DateTime(2027, 1, 5, h).millisecondsSinceEpoch,
      'timed': timed,
      'done': done,
      'active': active,
      if (end != null)
        'endAt': DateTime(2027, 1, 5, end).millisecondsSinceEpoch,
    });
    final list = upcomingExams([
      exam(10, done: true),
      exam(7),
      exam(9, active: false),
      exam(33),
      exam(8, end: 10),
      exam(9),
      exam(0, timed: false),
    ], now);
    expect(list.map((t) => examDistance(t, now)), [
      '今天',
      '进行中',
      '还有 30 分钟',
      '还有 1 天',
    ]);
  });
  testWidgets('截图先本地预览，确认后请求个人模型，勾选后才保存', (t) async {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => m.setMockMethodCallHandler(bridge, null));
    final state = <String, dynamic>{
      'items': [],
      'terms': [
        {
          'id': 't',
          'start': '2026-12-28',
          'weeks': 18,
          'name': '春季',
          'courses': [],
        },
      ],
      'quality': 0,
      'shared': false,
      'endpoint': 'https://example.org/v1',
      'apiKey': 'synthetic',
      'model': 'vision',
    };
    var requests = 0, reserves = 0;
    m.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'pickSchedule')
        return jsonEncode({
          'image': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACXBIWXMAAAsTAAALEwEAmpwYAAAADUlEQVQImWNgYGD4DwABBAEAHnOcQAAAAABJRU5ErkJggg==',
        });
      if (call.method == 'reserveManual') {
        reserves++;
        return '{"allowed":true}';
      }
      if (call.method == 'study')
        state['terms'] = jsonDecode(call.arguments as String)['terms'];
      return jsonEncode(state);
    });
    await t.pumpWidget(
      Preview(
        scheduleCaller: (url, key, body) async {
          requests++;
          expect(url.toString(), 'https://example.org/v1/chat/completions');
          expect(key, 'synthetic');
          expect(body['model'], 'vision');
          return jsonEncode({
            'courses': [
              for (final n in ['物理', '数学'])
                {
                  'name': n,
                  'weekday': 1,
                  'first': 1,
                  'last': 16,
                  'parity': 0,
                  'from': '08:00',
                  'to': '09:00',
                },
            ],
          });
        },
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f.last);
      await t.pumpAndSettle();
      await t.tap(f.last);
      await t.pumpAndSettle();
    }

    await tap(find.text('课表'));
    await tap(find.text('截图导入'));
    await tap(find.text('选择课表截图'));
    expect(requests, 0);
    expect(reserves, 0);
    await tap(find.text('确认发送并识别'));
    expect(requests, 1);
    expect(reserves, 1);
    expect(state['terms'][0]['courses'], isEmpty);
    await tap(find.textContaining('物理'));
    await tap(find.text('导入选中课程（1）'));
    expect(state['terms'][0]['courses'].single['name'], '数学');
    expect(t.takeException(), isNull);
  });
  testWidgets('窄屏学期和课程增删、切周和添加考试入口', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(330, 720);
    t.platformDispatcher.textScaleFactorTestValue = 1.2;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      m.setMockMethodCallHandler(bridge, null);
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final state = <String, dynamic>{
      'items': [],
      'terms': [],
      'quality': 0,
      'guideSeen': true,
    };
    m.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'courseLead')
        state['courseLead'] = int.parse(call.arguments);
      if (call.method == 'study')
        state['terms'] = jsonDecode(call.arguments as String)['terms'];
      return jsonEncode(state);
    });
    Future<void> tap(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await tap('课表');
    await tap('新建学期');
    await t.enterText(find.byKey(const ValueKey('name')), '春季学期');
    await tap('保存学期');
    expect(state['terms'], hasLength(1));
    await tap('添加课程');
    await t.enterText(find.byKey(const ValueKey('name')), '理论力学');
    await tap('单周');
    await tap('保存课程');
    expect(find.text('理论力学'), findsOneWidget);
    await tap('网格课表');
    expect(find.text('左右滑动查看全周 · 点课程编辑'), findsOneWidget);
    expect(find.text('理论力学'), findsOneWidget);
    await tap('课程列表');
    await tap('提醒与桌面');
    await tap('提前 15 分钟');
    expect(state['courseLead'], 15);
    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();
    await tap('截图导入');
    expect(find.text('需要支持图片的个人模型'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();
    await tap('下周');
    expect(find.text('理论力学'), findsNothing);
    await tap('全部课程（1）');
    await tap('理论力学');
    await tap('删除课程');
    await tap('确认删除课程');
    expect(state['terms'][0]['courses'], isEmpty);
    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();
    await tap('添加考试');
    expect(find.text('课程考试'), findsWidgets);
  });
}

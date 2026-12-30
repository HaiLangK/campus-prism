import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 31, 17);
  QuickTask? parse(String value) => parseQuickTask(value, today);

  test('跨年、中文半点、下午时段和地点', () {
    final p = parse('明天下午三点半到五点 组会 @教一楼')!;
    expect(p.title, '组会');
    expect(p.place, '教一楼');
    expect(p.start, DateTime(2027, 1, 1, 15, 30));
    expect(p.end, DateTime(2027, 1, 1, 17));
    expect(p.preview, '2027-01-01 15:30 至 17:00 · 教一楼');
  });
  test('周次、截止时间、日期推年和选中日', () {
    expect(parse('下周一上午九点 答辩')!.start, DateTime(2027, 1, 4, 9));
    expect(parse('周日 图书馆')!.start, DateTime(2027, 1, 3));
    expect(parse('明早八点 在教一楼 上课')!.place, '教一楼');
    expect(parse('1月2日 交报告')!.timed, isFalse);
    expect(parse('1月2日 交报告')!.start, DateTime(2027, 1, 2));
    final p = parse('今晚十点前提交作业')!;
    expect(p.deadline, isTrue);
    expect(p.title, '提交作业');
    expect(p.start, DateTime(2026, 12, 31, 22));
    expect(
      parseQuickTask('14：05 开会', today, selected: DateTime(2027, 2, 1))!.start,
      DateTime(2027, 2, 1, 14, 5),
    );
  });
  test('跨夜必须明确次日，拒绝无效时间及空标题', () {
    expect(parse('今天23:00至次日01:30 值班')!.end, DateTime(2027, 1, 1, 1, 30));
    for (final raw in [
      '普通标题',
      '明天',
      '明天24:60 组会',
      '明天下午三点到两点 组会',
      '明天10:00-11:00 报名截止',
      '2月30日 交报告',
      '明天23:00-01:00 值班',
      '今晚十二点开会',
      '明天下午 班会',
      '明天15:00',
    ]) {
      expect(parse(raw), isNull, reason: raw);
    }
  });
  testWidgets('桌面入口新建，先预览再应用，保存双时间与地点', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 740);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map? saved;
    var first = true;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'save') saved = jsonDecode(call.arguments as String);
      final state = jsonEncode({
        'items': [?saved],
        'quality': 0,
        if (first) 'widgetAction': 'add',
      });
      first = false;
      return state;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    final title = find.byKey(const ValueKey('name'));
    const input = '明天下午三点到五点 组会 @教一楼';
    await t.enterText(title, input);
    await t.pumpAndSettle();
    expect(
      t
          .widget<EditableText>(
            find.descendant(of: title, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      input,
    );
    expect(saved, isNull);
    await t.tap(find.text('应用识别结果'));
    await t.pumpAndSettle();
    expect(find.byType(SchedulePickerSection), findsNWidgets(2));
    expect(find.text('应用识别结果'), findsNothing);
    await t.tap(find.text('保存待办'));
    await t.pumpAndSettle();
    expect(saved!['place'], '教一楼');
    expect(saved!['name'], '组会');
    expect(saved!['endAt'] - saved!['at'], 7200000);
    expect(saved!['eventAt'], saved!['at']);
    expect(t.takeException(), isNull);
  });
}

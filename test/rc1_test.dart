import 'dart:async';
import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  testWidgets('首次读取期间不提前显示空列表，进度环计入跨天活动', (t) async {
    final now = DateTime.now();
    final response = Completer<String>();
    messenger.setMockMethodCallHandler(bridge, (_) => response.future);
    await t.pumpWidget(const Preview());
    await t.pump();
    expect(find.text('正在读取日程…'), findsOneWidget);
    expect(find.text('这一天还没有待办'), findsNothing);
    response.complete(
      jsonEncode({
        'quality': 0,
        'items': [
          {
            'id': 'span',
            'active': true,
            'name': '联合实习',
            'timeKind': 'event',
            'timed': true,
            'at': DateTime(
              now.year,
              now.month,
              now.day - 1,
              12,
            ).millisecondsSinceEpoch,
            'endAt': DateTime(
              now.year,
              now.month,
              now.day + 1,
              12,
            ).millisecondsSinceEpoch,
          },
          {
            'id': 'today',
            'active': true,
            'done': true,
            'name': '交作业',
            'at': now.millisecondsSinceEpoch,
          },
        ],
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('正在读取日程…'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('当前列表完成度 50%，已完成 1 项，共 2 项')),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('搜索保留关键词扩大到全部，清空后重置匹配计数', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 900);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final now = DateTime.now();
    messenger.setMockMethodCallHandler(
      bridge,
      (_) async => jsonEncode({
        'quality': 0,
        'items': [
          {
            'id': 'other',
            'name': '数学答辩',
            'active': true,
            'at': DateTime(
              now.year,
              now.month,
              now.day + 5,
            ).millisecondsSinceEpoch,
          },
        ],
      }),
    );
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('搜索'));
    await t.pumpAndSettle();
    final input = find.byKey(const ValueKey('search_input'));
    await t.enterText(input, '答辩');
    await t.pumpAndSettle();
    expect(find.textContaining('匹配 0 项'), findsOneWidget);
    final expand = find.text('搜索全部待办');
    await t.ensureVisible(expand);
    await t.pumpAndSettle();
    await t.tap(expand);
    await t.pumpAndSettle();
    expect(find.text('全部待办 · 匹配 1 项'), findsOneWidget);
    expect(find.text('数学答辩'), findsOneWidget);
    await t.enterText(input, '不存在');
    await t.pumpAndSettle();
    await t.tap(find.text('清空关键词'));
    await t.pumpAndSettle();
    expect(find.textContaining('匹配 0 项'), findsNothing);
    expect(find.text('数学答辩'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('候选版识别与异常标签', () {
    expect(ReleaseInfo.parse({'tag_name': 'v1.0.0-RC1'}).tag, 'v1.0.0-RC1');
    for (final tag in [
      'v1.0.0-RC',
      'v1.0.0-RC0',
      'v1.0.0-RC1.apk',
      'v1.0.0-beta',
    ]) {
      expect(() => ReleaseInfo.parse({'tag_name': tag}), throwsFormatException);
    }
  });
}

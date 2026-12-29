import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  testWidgets('补充时间沿用原日期及下午时段，需点选再确认', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final at = DateTime(2027, 1, 18, 15);
    final state = {
      'items': [
        {
          'name': '班会',
          'id': 't',
          'active': true,
          'sender': '班长',
          'group': '测试学院',
          'place': '教四302',
          'timed': true,
          'at': at.millisecondsSinceEpoch,
        },
        {
          'name': '调整开会时间',
          'raw': '改成四点了，大家注意',
          'id': 'n',
          'inbox': true,
          'group': '测试学院',
          'sender': '班长',
          'threadRev': 'rev1',
          'category': '变更通知',
          'isChitchat': true,
          'proposal': {
            'type': '时间',
            'clockOnly': true,
            'bareClock': true,
            'hour': 4,
            'minute': 0,
            'period': '',
          },
        },
      ],
      'quality': 2,
      'target': '测试学院',
      'connected': false,
      'dark': true,
    };
    Data? request;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'plan') request = jsonDecode(call.arguments);
          return jsonEncode(state);
        });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    Future<void> hit(String label) async {
      final el = find.text(label).last;
      await Scrollable.ensureVisible(t.element(el), alignment: .45);
      await t.pumpAndSettle();
      await t.tap(el);
      await t.pumpAndSettle();
    }

    expect(find.text('变更通知'), findsOneWidget);
    expect(find.text('闲聊'), findsNothing);
    await hit('调整开会时间');
    expect(find.textContaining('16:00'), findsWidgets);
    await hit('班会');
    expect(request, isNull);
    await hit('确认更新这项待办');
    expect(
      request?['expectedAt'],
      DateTime(2027, 1, 18, 16).millisecondsSinceEpoch,
    );
    expect(request?['target'], 't');
    expect(t.takeException(), isNull);
  });
  test('相同转发不重复计数，原通知移除或变更后自动恢复', () {
    final a = Task({
      'id': 'a',
      'group': '甲',
      'inbox': true,
      'threadRev': 'r',
      'raw': '正文',
    });
    final b = Task({
      'id': 'b',
      'group': '乙',
      'inbox': true,
      'raw': '正文',
      'forwardOf': 'a',
      'forwardExact': true,
      'forwardRev': 'r',
    });
    reconcileForwards([a, b]);
    expect(a.pendingReview, isTrue);
    expect(b.pendingReview, isFalse);
    reconcileForwards([b]);
    expect(b.pendingReview, isTrue);
    a.data['threadRev'] = 'new';
    reconcileForwards([a, b]);
    expect(b.pendingReview, isTrue);
    a.data['threadRev'] = 'r';
    b.data['forwardExact'] = false;
    reconcileForwards([a, b]);
    expect(b.pendingReview, isTrue);
    expect(b.forwarded, isTrue);
  });
  for (final join in [false, true]) {
    testWidgets('通知详情与整理 $join', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final state = {
        'items': [
          {
            'name': '合成讲座',
            'id': 'a',
            'inbox': true,
            'group': '测试学院',
            'threadRev': 'a1',
            'created': 20000,
            'timeline': [
              {'received': 10000, 'body': '[群文件]', 'sender': '测试老师'},
              {'received': 20000, 'body': '讲座说明', 'sender': '测试老师'},
            ],
          },
          {
            'name': '提交报名表',
            'raw': '表格链接',
            'id': 'b',
            'inbox': true,
            'group': '测试学院',
            'created': 9000,
          },
        ],
        'dark': join,
        'quality': 2,
        'target': '测试学院',
        'connected': false,
      };
      Data? payload;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, (call) async {
            if (call.method == 'arrange') payload = jsonDecode(call.arguments);
            return jsonEncode(state);
          });
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
      await t.pumpAndSettle();
      Future<void> hit(String s) async {
        final v = find.text(s).last;
        await t.ensureVisible(v);
        await t.pumpAndSettle();
        await t.tap(v);
        await t.pumpAndSettle();
      }

      await hit('合成讲座');
      expect(find.text('消息时间线 · 2'), findsOneWidget);
      await hit('合并与拆分');
      await hit(join ? '表格链接' : '讲座说明');
      await hit(join ? '确认合并' : '确认拆出');
      expect(payload?['operation'], join ? 'join' : 'split');
      expect(payload?['idRev'], 'a1');
      expect(payload?[join ? 'other' : 'index'], join ? 'b' : 1);
      expect(t.takeException(), isNull);
    });
  }
}

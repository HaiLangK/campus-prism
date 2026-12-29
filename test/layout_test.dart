import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('320dp / 1.4x / lazy list / dark=$dark', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final tasks = [
        for (int i = 0; i < 300; i++)
          {
            'id': 'n$i',
            'name': '交流活动 $i',
            'at': DateTime.now().millisecondsSinceEpoch,
            'timed': false,
            'active': true,
            'inbox': true,
            'group': '校园通知群',
            'tag': '学院讲座',
          },
      ];
      final state = {
        'items': tasks,
        'dark': dark,
        'quality': 2,
        'target': '学院通知群',
        'auto': true,
        'connected': false,
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, (call) async => jsonEncode(state));
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        find.textContaining('交流活动').evaluate().length,
        inInclusiveRange(1, 12),
      );
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -520));
      await t.pumpAndSettle();
      expect(find.textContaining('交流活动').evaluate().length, lessThan(19));
      for (final i in [1, 2]) {
        t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(i);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    });
  }
}

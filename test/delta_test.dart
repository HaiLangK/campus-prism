import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart' show Icons;

void main() {
  testWidgets('单条更新、撤销与删除保留其他记录', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = [
      for (int i = 1; i < 3; i++)
        {'id': '$i', 'name': '测试$i', 'at': now, 'created': now, 'active': true},
    ];
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (MethodCall call) async {
          calls.add(call.method);
          if (call.method == 'save')
            return jsonEncode({'changedItem': jsonDecode(call.arguments)});
          if (call.method == 'delete')
            return jsonEncode({'removedId': call.arguments});
          return jsonEncode({'items': items});
        });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.radio_button_unchecked_rounded).first);
    await t.pumpAndSettle();
    expect(find.text('测试2'), findsOneWidget);
    await t.tap(find.text('撤销'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsNWidgets(2));
    await t.tap(find.text('测试1'));
    await t.pumpAndSettle();
    await t.tap(find.text('删除').last);
    await t.pumpAndSettle();
    await t.tap(find.text('确认删除').last);
    await t.pumpAndSettle();
    expect(calls, contains('delete'));
    expect(find.text('测试1'), findsNothing);
    expect(find.text('测试2'), findsOneWidget);
  });
}

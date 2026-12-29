import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_prism/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var reads = 0;
  final mock =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    reads = 0;
    mock.setMockMethodCallHandler(bridge, (call) async {
      expect(call.method, 'sharedToken');
      reads++;
      return 'example';
    });
  });
  tearDown(() => mock.setMockMethodCallHandler(bridge, null));
  final config = {
    'endpoint': sharedEndpoint,
    'model': sharedModel,
    'shared': true,
  };
  final draft = {'raw': '模拟通知'};
  test('新安装直接使用共享提炼', () async {
    final result = await refineConfigured(
      draft,
      config,
      '',
      aiCaller: (j, s, k) async {
        expect(k, 'example');
        expect(buildAiRequestBody(j, s)['thinking'], {'type': 'disabled'});
        return {'name': '模拟结果'};
      },
    );
    expect(result.result['name'], '模拟结果');
    expect(result.result['raw'], '模拟通知');
    expect(reads, 1);
  });
  test('接口或模型变化时不取共享密钥', () async {
    for (final c in [
      {...config, 'endpoint': 'https://example.org'},
      {...config, 'model': 'another'},
      {...config, 'shared': false},
    ]) {
      final res = await refineConfigured(
        draft,
        c,
        '',
        aiCaller: (j, s, k) async => fail('unexpected'),
      );
      expect(res.fellBack, isTrue);
      expect(res.result['raw'], '模拟通知');
    }
    expect(reads, 0);
  });
  test('个人配置优先且不加载共享密钥', () async {
    final r = await refineConfigured(
      draft,
      {...config, 'shared': false},
      'personal',
      aiCaller: (j, s, k) async => {'name': k},
    );
    expect(r.result['name'], 'personal');
    expect(reads, 0);
  });

  test('限流耗尽与超长 Retry-After 返回简洁中文回退且不泄露响应体或密钥', () async {
    const secretBody = '{"error":"rate limit SECRET_BODY_429"}';
    const fakeKey = 'sk-synthetic-secret-429';
    var calls = 0;
    final sharedRes = await refineWithFallback(
      {'name': '本地标题', 'raw': '明早九点答辩'},
      config,
      fakeKey,
      aiCaller: (d, _, _) => retryAi(d, () async {
        calls++;
        return (status: 429, text: secretBody, waitSeconds: 1);
      }, sleep: (_) async {}),
    );
    expect(calls, 3);
    expect(sharedRes.fellBack, isTrue);
    expect(sharedRes.message, '共享 AI 当前繁忙或额度已达上限，已回退本地规则并保留原文');
    expect(sharedRes.result['raw'], '明早九点答辩');
    expect(sharedRes.message.contains('SECRET_BODY_429'), isFalse);
    expect(sharedRes.message.contains(fakeKey), isFalse);

    calls = 0;
    final customRes = await refineWithFallback(
      {'name': '本地标题', 'raw': '明早九点答辩'},
      {...config, 'shared': false},
      fakeKey,
      aiCaller: (d, _, _) => retryAi(d, () async {
        calls++;
        return (status: 429, text: secretBody, waitSeconds: 120);
      }, sleep: (_) async => fail('should not sleep >60s')),
    );
    expect(calls, 1);
    expect(customRes.fellBack, isTrue);
    expect(customRes.message, 'AI 请求过于频繁或额度不足，已回退本地规则并保留原文');
  });

  test('401/403 认证错误不重试，区分共享与个人反馈且绝不泄露凭据', () async {
    const secretBody = '{"error":"invalid api key sk-leaked-body"}';
    for (final code in [401, 403]) {
      var calls = 0;
      final sharedRes = await refineWithFallback(
        {'name': '本地标题', 'raw': '原文内容'},
        config,
        'sk-shared-mock',
        aiCaller: (d, _, _) => retryAi(d, () async {
          calls++;
          return (status: code, text: secretBody, waitSeconds: null);
        }),
      );
      expect(calls, 1);
      expect(sharedRes.fellBack, isTrue);
      expect(sharedRes.message, '共享 AI 认证失败或凭据已失效，请稍后再试或改用个人密钥，已回退本地规则并保留原文');
      expect(sharedRes.message.contains('sk-'), isFalse);

      calls = 0;
      final customRes = await refineWithFallback(
        {'name': '本地标题', 'raw': '原文内容'},
        {...config, 'shared': false},
        'sk-custom-mock',
        aiCaller: (d, _, _) => retryAi(d, () async {
          calls++;
          return (status: code, text: secretBody, waitSeconds: null);
        }),
      );
      expect(calls, 1);
      expect(customRes.fellBack, isTrue);
      expect(customRes.message, 'AI 密钥认证失败，请检查接口与 API Key，已回退本地规则并保留原文');
      expect(customRes.message.contains('sk-'), isFalse);
    }
  });

  test('超时与网络连接异常分别给出清晰中文回退提示', () async {
    final timeoutCases = <Object>[
      TimeoutException('timeout internal-host'),
      const SocketException('Connection timed out on secret.host'),
      const AiFailure(AiFailureKind.timeout, 'gateway 504'),
    ];
    for (final err in timeoutCases) {
      final res = await refineWithFallback(
        {'name': '本地标题', 'raw': '保持原文'},
        config,
        'mock-key',
        aiCaller: (_, _, _) async => throw err,
      );
      expect(res.fellBack, isTrue);
      expect(res.message, 'AI 响应超时，已回退本地规则并保留原文');
      expect(res.result['raw'], '保持原文');
      expect(res.message.contains('secret'), isFalse);
    }

    final netCases = <Object>[
      const SocketException('Failed host lookup: private.internal'),
      const HttpException('Connection closed before full header'),
      const HandshakeException('TLS handshake failed'),
    ];
    for (final err in netCases) {
      final res = await refineWithFallback(
        {'name': '本地标题', 'raw': '保持原文'},
        config,
        'mock-key',
        aiCaller: (_, _, _) async => throw err,
      );
      expect(res.fellBack, isTrue);
      expect(res.message, 'AI 网络连接失败，请检查网络或接口地址，已回退本地规则并保留原文');
      expect(res.result['raw'], '保持原文');
      expect(res.message.contains('private.internal'), isFalse);
    }

    final httpTimeout = await refineWithFallback(
      {'name': '本地标题', 'raw': '保持原文'},
      config,
      'mock-key',
      aiCaller: (d, _, _) => retryAi(
        d,
        () async =>
            (status: 504, text: 'upstream timeout body', waitSeconds: null),
      ),
    );
    expect(httpTimeout.fellBack, isTrue);
    expect(httpTimeout.message, 'AI 响应超时，已回退本地规则并保留原文');
  });

  test('模型响应结构或内容异常安全回退且不泄露原始响应体', () async {
    final badPayloads = <AiReply>[
      (
        status: 200,
        text: '<html>SECRET_GATEWAY_HTML</html>',
        waitSeconds: null,
      ),
      (status: 200, text: jsonEncode({'choices': []}), waitSeconds: null),
      (
        status: 200,
        text: jsonEncode({
          'choices': [
            {
              'message': {'content': null},
            },
          ],
        }),
        waitSeconds: null,
      ),
      (
        status: 200,
        text: jsonEncode({
          'choices': [
            {
              'message': {'content': '无法解析 SECRET_MODEL_TEXT'},
            },
          ],
        }),
        waitSeconds: null,
      ),
      (
        status: 200,
        text: jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({'note': '缺少标题'}),
              },
            },
          ],
        }),
        waitSeconds: null,
      ),
      (status: 400, text: '{"error":"bad req SECRET_400"}', waitSeconds: null),
    ];
    for (final reply in badPayloads) {
      final res = await refineWithFallback(
        {'name': '本地标题', 'raw': '保留通知原文'},
        config,
        'mock-key',
        aiCaller: (d, _, _) => retryAi(d, () async => reply),
      );
      expect(res.fellBack, isTrue);
      expect(res.message, 'AI 返回内容异常，已回退本地规则并保留原文');
      expect(res.result['raw'], '保留通知原文');
      expect(res.message.contains('SECRET_'), isFalse);
    }
  });

  test('共享凭据读取失败或为空时回退本地并给出共享凭据提示', () async {
    mock.setMockMethodCallHandler(bridge, (call) async {
      expect(call.method, 'sharedToken');
      throw PlatformException(code: 'shared', message: 'read error');
    });
    final errRes = await refineConfigured(
      {'name': '本地', 'raw': '原始文本'},
      config,
      '',
      aiCaller: (_, _, _) async => fail('unexpected'),
    );
    expect(errRes.fellBack, isTrue);
    expect(errRes.message, '共享 AI 凭据暂不可用，已回退本地规则并保留原文');
    expect(errRes.result['raw'], '原始文本');

    mock.setMockMethodCallHandler(bridge, (call) async => '');
    final emptyRes = await refineConfigured(
      {'name': '本地', 'raw': '原始文本'},
      config,
      '',
      aiCaller: (_, _, _) async => fail('unexpected'),
    );
    expect(emptyRes.fellBack, isTrue);
    expect(emptyRes.message, '共享 AI 凭据暂不可用，已回退本地规则并保留原文');
  });

  test('无效接口地址回退本地并提示检查设置', () async {
    final res = await refineWithFallback(
      {'name': '本地', 'raw': '原文'},
      {'endpoint': 'http://insecure.example/v1', 'model': 'm', 'shared': false},
      'mock-key',
      aiCaller: (d, s, k) async {
        endpointUri((s['endpoint'] ?? '').toString());
        return d;
      },
    );
    expect(res.fellBack, isTrue);
    expect(res.message, 'AI 接口地址无效，请检查设置，已回退本地规则并保留原文');
  });

  testWidgets('粘贴通知 AI 限流回退后保留原文并可离线编辑保存', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final state = <String, dynamic>{
      'items': <Map<String, dynamic>>[],
      'dark': false,
      'quality': 0,
      'target': '测试学院',
      'auto': false,
      'connected': false,
      'preset': true,
      'shared': true,
      'endpoint': sharedEndpoint,
      'model': sharedModel,
      'apiKey': '',
    };
    Map<String, dynamic>? savedItem;
    mock.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'sharedToken') return 'synthetic-shared-token';
      if (call.method == 'parse') {
        return jsonEncode({
          'id': 'paste-1',
          'name': '本地初步标题',
          'raw': call.arguments,
          'at': now,
          'timed': false,
          'timeKind': 'unknown',
          'needsConfirm': true,
          'confirmReason': '时间待核对',
          'created': now,
          'tag': '事务通知',
        });
      }
      if (call.method == 'save') {
        savedItem = jsonDecode(call.arguments) as Map<String, dynamic>;
        state['items'] = [savedItem!];
        return jsonEncode({...state, 'changedItem': savedItem});
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(
      Preview(
        aiCaller: (d, _, _) => retryAi(
          d,
          () async => (status: 429, text: 'secret 429 body', waitSeconds: 1),
          sleep: (_) async {},
        ),
      ),
    );
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    await hit('粘贴通知');
    const rawNotice = '【教务通知】请于本周五前在教务系统确认选课名单';
    await t.enterText(find.byType(EditableText).first, rawNotice);
    await hit('AI 提炼（失败自动回退本地）');

    expect(find.text('共享 AI 当前繁忙或额度已达上限，已回退本地规则并保留原文'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit_raw_preview')), findsOneWidget);
    expect(find.text(rawNotice), findsWidgets);

    await t.enterText(find.byKey(const ValueKey('name')), '离线确认选课名单');
    await hit('保存待办');
    expect(savedItem, isNotNull);
    expect(savedItem!['name'], '离线确认选课名单');
    expect(savedItem!['raw'], rawNotice);
    expect(savedItem!['active'], true);
  });

  testWidgets('多步骤通知详情跳转后仍完整保留 AI 回退提示与原文', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final item = <String, dynamic>{
      'id': 'multi-1',
      'name': '竞赛多阶段通知',
      'raw': '5月1日报名，5月10日提交作品',
      'group': '竞赛通知群',
      'at': now,
      'timed': false,
      'timeKind': 'event',
      'created': now,
      'tag': '活动竞赛',
      'inbox': true,
      'active': false,
      'steps': [
        {
          'id': 'step-1',
          'name': '报名',
          'raw': '5月1日报名',
          'at': now,
          'confidence': 85,
          'timeKind': 'deadline',
        },
        {
          'id': 'step-2',
          'name': '提交作品',
          'raw': '5月10日提交作品',
          'at': now + 86400000,
          'confidence': 85,
          'timeKind': 'deadline',
        },
      ],
    };
    final state = <String, dynamic>{
      'items': [item],
      'dark': false,
      'quality': 0,
      'target': '竞赛通知群',
      'auto': false,
      'connected': false,
      'preset': true,
      'shared': true,
      'endpoint': sharedEndpoint,
      'model': sharedModel,
      'apiKey': '',
    };
    mock.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'sharedToken') return 'synthetic-shared-token';
      if (call.method == 'save') {
        final saved = jsonDecode(call.arguments) as Map<String, dynamic>;
        state['items'] = [saved];
        return jsonEncode({...state, 'changedItem': saved});
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(
      Preview(
        aiCaller: (_, _, _) async =>
            throw TimeoutException('request timed out'),
      ),
    );
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    await hit('报名 · 提交作品');
    await hit('发至智谱提炼');

    expect(find.text('通知详情'), findsOneWidget);
    expect(find.text('AI 响应超时，已回退本地规则并保留原文'), findsOneWidget);
    expect((state['items'] as List).first['raw'], '5月1日报名，5月10日提交作品');
  });

  testWidgets('AI 提炼进行中禁止重复提交并显示处理状态', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final completer = Completer<Data>();
    var parseCalls = 0;
    var aiCalls = 0;
    final state = <String, dynamic>{
      'items': <Map<String, dynamic>>[],
      'dark': false,
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
      'preset': true,
      'shared': true,
      'endpoint': sharedEndpoint,
      'model': sharedModel,
      'apiKey': '',
    };
    mock.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'sharedToken') return 'synthetic-shared-token';
      if (call.method == 'parse') {
        parseCalls++;
        return jsonEncode({
          'id': 'dup-1',
          'name': '本地解析',
          'raw': call.arguments,
          'at': now,
          'timed': false,
          'timeKind': 'event',
          'created': now,
          'tag': '事务通知',
        });
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(
      Preview(
        aiCaller: (_, _, _) {
          aiCalls++;
          return completer.future;
        },
      ),
    );
    await t.pumpAndSettle();

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    await t.tap(find.text('粘贴通知').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).first, '明天上午十点实验课');

    final aiBtn = find.text('AI 提炼（失败自动回退本地）').last;
    await t.ensureVisible(aiBtn);
    await t.pumpAndSettle();
    await t.tap(aiBtn);
    await t.pump();
    // 连续重复点击 AI 提炼与本地提炼，均应被拦截
    await t.tap(aiBtn);
    await t.tap(find.text('本地提炼').last);
    await t.pump(const Duration(milliseconds: 50));

    expect(parseCalls, 1);
    expect(aiCalls, 1);
    expect(find.text('正在 AI 提炼，请稍候…'), findsOneWidget);

    completer.completeError(const AiFailure(AiFailureKind.auth, '401'));
    await t.pumpAndSettle();

    expect(
      find.text('共享 AI 认证失败或凭据已失效，请稍后再试或改用个人密钥，已回退本地规则并保留原文'),
      findsOneWidget,
    );
  });

  testWidgets('共享/个人/本地状态展示、换接口防误清及切共享确认与恢复个人配置', (t) async {
    final state = <String, dynamic>{
      'items': <Map<String, dynamic>>[],
      'dark': false,
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
      'preset': true,
      'shared': false,
      'hasSavedCustom': false,
      'savedCustomModel': '',
      'endpoint': 'https://custom.example/v1',
      'model': 'custom-flash',
      'apiKey': 'sk-synthetic-personal',
    };
    String? backedEndpoint;
    String? backedModel;
    String? backedKey;
    var useSharedCalls = 0;
    var restoreCalls = 0;

    mock.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'useShared') {
        useSharedCalls++;
        if ((state['apiKey'] as String).isNotEmpty) {
          backedEndpoint = state['endpoint'] as String;
          backedModel = state['model'] as String;
          backedKey = state['apiKey'] as String;
          state['hasSavedCustom'] = true;
          state['savedCustomModel'] = backedModel;
        }
        state['shared'] = true;
        state['endpoint'] = sharedEndpoint;
        state['model'] = sharedModel;
        state['apiKey'] = '';
      } else if (call.method == 'restoreCustom') {
        restoreCalls++;
        state['shared'] = false;
        state['endpoint'] = backedEndpoint!;
        state['model'] = backedModel!;
        state['apiKey'] = backedKey!;
        state['hasSavedCustom'] = false;
        state['savedCustomModel'] = '';
      } else if (call.method == 'settings') {
        final patch = jsonDecode(call.arguments) as Map<String, dynamic>;
        state.addAll(patch);
        if (patch.containsKey('apiKey') &&
            (patch['apiKey'] as String).isEmpty) {
          state['shared'] = false;
          if (patch['keepSavedCustom'] != true) {
            state['hasSavedCustom'] = false;
            state['savedCustomModel'] = '';
          }
        }
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();

    expect(find.text('已配置'), findsOneWidget);
    expect(find.textContaining('个人配置 · custom-flash'), findsNothing);
    expect(find.textContaining('sk-synthetic-personal'), findsNothing);

    await hit('已配置');
    expect(find.text('个人配置'), findsOneWidget);

    expect(find.textContaining('custom-flash · 密钥已本机加密保存'), findsOneWidget);
    expect(find.textContaining('不自动上传监听通知'), findsOneWidget);
    // 更换接口但留空密钥 -> 阻止误清原密钥
    final endpointField = find.byKey(const ValueKey('endpoint'));
    await t.ensureVisible(endpointField);
    await t.pumpAndSettle();
    await t.enterText(endpointField, 'https://other.example/v1');
    await hit('保存配置');
    expect(find.text('更换接口地址需填写对应的新 API Key，以免误清原密钥'), findsOneWidget);
    expect(state['apiKey'], 'sk-synthetic-personal');

    // 切换至共享 AI 先弹窗确认：点取消不丢失个人配置
    await hit('切换至共享 AI（暂存个人配置）');
    expect(find.text('确认切换至共享 AI'), findsOneWidget);
    await hit('取消');
    expect(useSharedCalls, 0);
    expect(state['shared'], false);

    // 再次点击并确认切换 -> 切到共享模式且暂存个人配置
    await hit('切换至共享 AI（暂存个人配置）');
    await hit('确认切换');
    expect(useSharedCalls, 1);
    expect(find.text('共享可用'), findsOneWidget);

    // 停用共享后进入仅本地规则，仍保留暂存的个人配置以便一键恢复
    await hit('共享可用');
    expect(find.text('恢复暂存的个人配置（custom-flash）'), findsOneWidget);
    await hit('停用共享 AI，仅用本地规则');
    expect(find.text('仅本地规则'), findsOneWidget);

    await hit('仅本地规则');
    await hit('恢复暂存的个人配置（custom-flash）');
    expect(restoreCalls, 1);
    expect(state['apiKey'], 'sk-synthetic-personal');
    expect(state['endpoint'], 'https://custom.example/v1');
    expect(find.text('已配置'), findsOneWidget);
  });
}

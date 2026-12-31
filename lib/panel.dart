part of 'main.dart';

extension ActionsPanel on _Home {
  Widget action(
    String label,
    VoidCallback fn, {
    bool primary = false,
    bool danger = false,
    bool enabled = true,
  }) => Semantics(
    button: true,
    enabled: enabled,
    child: Opacity(
      opacity: enabled ? 1 : .48,
      child: ElasticPress(
        enabled: enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? fn : null,
          child: AnimatedContainer(
            duration: motionTime(context, 160),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
            decoration: BoxDecoration(
              color: primary
                  ? blue
                  : danger
                  ? coral.withValues(alpha: .09)
                  : blue.withValues(alpha: .075),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: txt(
                label,
                14,
                weight: 6,
                color: danger
                    ? coral
                    : primary
                    ? scheme.onPrimary
                    : blue,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget field(
    String key,
    String label, {
    int lines = 1,
    String hint = '',
    bool secret = false,
    bool readOnly = false,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(label, 12, color: muted, weight: 6),
        const SizedBox(height: 5),
        Builder(
          builder: (ctx) {
            final cs = Theme.of(ctx).colorScheme;

            return _FocusSurface(
              child: TextField(
                key: ValueKey(key),
                controller: fields[key],
                maxLines: lines,
                readOnly: readOnly,
                obscureText: secret,
                autocorrect: false,
                enableSuggestions: !secret,
                onChanged: onChanged,
                style: TextStyle(color: cs.onSurface, fontSize: 15),
                decoration: InputDecoration(
                  hintText: hint,
                  border: const NoInputBorder(),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget feedbackBanner(String text, {required Color accent, Key? bannerKey}) =>
      Semantics(
        liveRegion: true,
        child: Container(
          key: bannerKey,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: accent.withValues(alpha: .26),
              width: 0.75,
            ),
          ),
          child: txt(text, 13, color: accent, weight: 6),
        ),
      );

  Widget flatChip(String label, bool selected, VoidCallback onTap) => tap(
    () {
      PrismFeedback.selectionClick();
      onTap();
    },
    AnimatedContainer(
      duration: motionTime(context, 150),
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: selected ? blue : blue.withValues(alpha: .075),
      ),
      child: txt(
        label,
        12,
        color: selected ? scheme.onPrimary : ink,
        weight: 6,
      ),
    ),
  );

  Widget diagRow(String label, String value, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(child: txt(label, 14, color: muted)),
        badge(value, color),
      ],
    ),
  );

  Widget localImage(
    String path, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    final fallback = Container(
      width: width,
      height: height,
      color: blue.withValues(alpha: .08),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.image_outlined, color: muted, size: 24),
          const SizedBox(height: 4),
          txt('本地附图', 12, color: muted),
        ],
      ),
    );
    final file = File(path);
    return Image.file(
      file,
      cacheWidth: width == null
          ? null
          : (width * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(
              1,
              640,
            ),
      filterQuality: FilterQuality.low,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  /// 全屏附图预览页（通过 Prism UI `FadePageRoute` 淡入弹出，支持边缘滑动返回）
  Widget imageOverlayPage() => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final t = opened;
      final idx = previewIndex;
      if (t == null || idx == null || t.images.isEmpty) {
        return const ColoredBox(color: Color(0xeb060f20));
      }
      final safeIdx = idx.clamp(0, t.images.length - 1);
      final imgs = t.images;
      final pad = MediaQuery.paddingOf(ctx);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ColoredBox(
          color: const Color(0xeb060f20),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, pad.top + 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(
                            '本地附图  ${safeIdx + 1} / ${imgs.length}',
                            16,
                            weight: 7,
                            color: Colors.white,
                          ),
                          txt(
                            '仅保存在本机，不会上传',
                            12,
                            color: const Color(0xffb3c6df),
                          ),
                        ],
                      ),
                    ),
                    tap(
                      () => removeAttachment(t, safeIdx),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 7,
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x33ef574b),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: txt(
                          '移除此图',
                          13,
                          weight: 6,
                          color: const Color(0xffff8a80),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    tap(
                      () => Navigator.of(ctx).maybePop(),
                      const Padding(
                        key: ValueKey('image_overlay_close'),
                        padding: EdgeInsets.all(7),
                        child: Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: localImage(imgs[safeIdx], fit: BoxFit.contain),
                  ),
                ),
              ),
              if (imgs.length > 1)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, pad.bottom + 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      tap(
                        () => refresh(
                          () => previewIndex =
                              (safeIdx - 1 + imgs.length) % imgs.length,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 9,
                            horizontal: 18,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0x26ffffff),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: txt('上一张', 14, color: Colors.white, weight: 6),
                        ),
                      ),
                      const SizedBox(width: 14),
                      tap(
                        () => refresh(
                          () => previewIndex = (safeIdx + 1) % imgs.length,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 9,
                            horizontal: 18,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0x26ffffff),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: txt('下一张', 14, color: Colors.white, weight: 6),
                        ),
                      ),
                    ],
                  ),
                )
              else
                SizedBox(height: pad.bottom + 16),
            ],
          ),
        ),
      );
    },
  );

  /// 确认删除底部弹簧弹窗（使用 Prism UI `showFormSheet` / `SnapSheetRoute`，沿用底层统一表面色避免色块）
  Widget deleteSheet(
    BuildContext sheetCtx,
    Task t,
  ) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) => DefaultTextStyle(
      style: TextStyle(color: ink, fontSize: 15),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          6,
          18,
          MediaQuery.paddingOf(ctx).bottom + 18,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: SheetDragHandle()),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: txt('确认删除', 18, weight: 7)),
                tap(
                  () => Navigator.of(sheetCtx).maybePop(),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: blue.withValues(alpha: .075),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close_rounded, color: muted, size: 18),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            txt(
              (t.data['linked'] == true
                      ? '将把这条通知移入回收站，已加入的独立任务会保留'
                      : t.inbox
                      ? '将把这条通知和关联待办移入回收站'
                      : '将把「${t.name}」移入回收站') +
                  (t.images.isNotEmpty
                      ? '（含 ${t.images.length} 张本地附图，彻底删除或到期后一并清理）'
                      : '') +
                  '。内容将在回收站保留 $trashRetentionDays 天，期间可在「设置 → 回收站」中恢复，逾期自动永久清理。',
              14,
              color: muted,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: action('取消', () => Navigator.of(sheetCtx).maybePop()),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: action(
                    '确认删除',
                    () => run(() async {
                      await sync('delete', t.data['id']);
                      popToRoot();
                    }),
                    danger: true,
                    enabled: !busy,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Data get autoAiState => config['autoAi'] is Map
      ? Map<String, dynamic>.from(config['autoAi'] as Map)
      : const {};

  String get autoAiMode {
    final raw = (autoAiState['mode'] ?? 'off').toString();
    return (raw == 'assist' || raw == 'auto') ? raw : 'off';
  }

  bool get autoAiConsent =>
      autoAiState['consent'] == true && autoAiMode != 'off';
  bool get autoAiRevoked => autoAiState['revoked'] == true;
  String get autoAiRevokedReason =>
      (autoAiState['revokedReason'] ?? '').toString().trim();

  int get autoAiDailyLimit {
    final v = autoAiState['dailyLimit'];
    return v is int && v > 0 ? v : 20;
  }

  int get autoAiUsedToday {
    final v = autoAiState['usedToday'];
    return v is int && v >= 0 ? v : 0;
  }

  int get autoAiCacheHitsToday {
    final v = autoAiState['cacheHitsToday'];
    return v is int && v >= 0 ? v : 0;
  }

  int get autoAiPendingCount {
    final v = autoAiState['pendingCount'];
    return v is int && v >= 0 ? v : 0;
  }

  String get autoAiLastError =>
      (autoAiState['lastError'] ?? '').toString().trim();

  bool get autoAiProviderReady {
    if (autoAiState.containsKey('providerReady')) {
      return autoAiState['providerReady'] == true;
    }
    return aiUsingShared || aiHasCustomKey;
  }

  String get autoAiProviderLabel {
    final fromNative = (autoAiState['providerLabel'] ?? '').toString().trim();
    if (fromNative.isNotEmpty) return fromNative;
    if (aiUsingShared) return '共享 AI · $sharedModel';
    if (aiHasCustomKey) return '$aiCurrentHost · $aiCurrentModel';
    return '';
  }

  String get autoAiConsentProvider =>
      (autoAiState['consentProvider'] ?? '').toString().trim();

  String autoAiModeLabel(String mode) => switch (mode) {
    'assist' => '智能辅助',
    'auto' => '全自动',
    _ => '仅本地',
  };

  void openAutoAiConsentSheet(String targetMode) {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => autoAiConsentSheet(sheetCtx, targetMode),
    );
  }

  /// 自动 AI 提炼知情同意弹窗（明确告知发送目标、仅新通知文本、不含附图、改配置自动撤销）
  Widget autoAiConsentSheet(
    BuildContext sheetCtx,
    String targetMode,
  ) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final modeName = autoAiModeLabel(targetMode);
      final provider = autoAiProviderLabel.isEmpty
          ? (aiUsingShared
                ? '共享 AI · $sharedModel'
                : '$aiCurrentHost · $aiCurrentModel')
          : autoAiProviderLabel;
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 15),
        child: SingleChildScrollView(
          key: const ValueKey('auto_ai_consent_sheet'),
          padding: EdgeInsets.fromLTRB(
            18,
            6,
            18,
            MediaQuery.paddingOf(ctx).bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: SheetDragHandle()),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: txt('确认开启自动 AI（$modeName）', 18, weight: 7)),
                  tap(
                    () => Navigator.of(sheetCtx).maybePop(),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: blue.withValues(alpha: .075),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.close_rounded, color: muted, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              txt('开启后将向当前服务（$provider）自动发送匹配的新监听通知正文：', 14, weight: 6),
              const SizedBox(height: 8),
              txt(
                '• 触发范围：${targetMode == 'auto' ? '全部新匹配的监听通知（跳过纯图与简单闲聊）' : '仅时间不明或低置信度的新匹配监听通知'}\n'
                '• 不回溯历史：仅处理开启后新收到的监听通知\n'
                '• 仅发正文文本：绝不上传本地附图或文件路径\n'
                '• 配置变更即撤销：更换接口、模型或密钥后自动切回仅本地\n'
                '• 每日自动上限：$autoAiDailyLimit 次/日（仅计自动提炼，超限自动回退本地）',
                13,
                color: muted,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: action(
                      '取消',
                      () => Navigator.of(sheetCtx).maybePop(),
                      enabled: !busy,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: action(
                      '同意并开启',
                      () => run(() async {
                        await sync('autoAi', {
                          'mode': targetMode,
                          'consent': true,
                        });
                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).maybePop();
                        }
                      }),
                      primary: true,
                      enabled: !busy,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  void _selectAutoAiMode(String nextMode) {
    if (busy || nextMode == autoAiMode) return;
    if (nextMode == 'off') {
      run(() => sync('autoAi', {'mode': 'off', 'consent': false}));
      return;
    }
    if (!autoAiProviderReady) {
      refresh(
        () => _bindFeedback(nextError: '请先启用共享 AI 或保存个人 API Key，再开启自动提炼'),
      );
      return;
    }
    if (autoAiConsent && nextMode != 'auto') {
      run(() => sync('autoAi', {'mode': nextMode, 'consent': true}));
      return;
    }
    openAutoAiConsentSheet(nextMode);
  }

  Widget _autoAiSettingsTile() {
    final mode = autoAiMode;
    final limit = autoAiDailyLimit;
    const presetLimits = [10, 20, 30, 50, 100];
    final limitOptions = <(int, String)>[
      if (!presetLimits.contains(limit)) (limit, '$limit 次/日'),
      for (final n in presetLimits) (n, '$n 次/日'),
    ];
    final modeDesc = switch (mode) {
      'assist' => '仅对时间不明或低置信度的新匹配监听通知，后台自动提炼文本（不含附图）。',
      'auto' => '对全部新匹配的监听通知（排除纯图与闲聊），后台自动提炼文本（不含附图）。',
      _ => '默认仅本机离线规则解析，不自动发送监听通知；手动「AI 提炼」随时可用。',
    };
    final statsParts = <String>[
      '今日自动提炼：$autoAiUsedToday / $limit 次',
      if (autoAiCacheHitsToday > 0) '缓存命中 $autoAiCacheHitsToday',
      if (autoAiPendingCount > 0) '队列待处理 $autoAiPendingCount',
    ];
    return tile(
      Column(
        key: const ValueKey('auto_ai_settings_card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: txt('新监听通知自动 AI', 15, weight: 7)),
              badge(
                autoAiModeLabel(mode),
                mode == 'auto'
                    ? green
                    : mode == 'assist'
                    ? blue
                    : muted,
              ),
            ],
          ),
          if (autoAiRevoked) ...[
            const SizedBox(height: 8),
            feedbackBanner(
              autoAiRevokedReason.isNotEmpty
                  ? autoAiRevokedReason
                  : 'AI 服务配置已变更，自动提炼已自动关闭，请重新确认授权',
              accent: amber,
              bannerKey: const ValueKey('auto_ai_revoked_banner'),
            ),
          ],
          const SizedBox(height: 10),
          SegmentedControl<String>(
            key: const ValueKey('auto_ai_mode_selector'),
            segments: const [
              ('off', '仅本地'),
              ('assist', '智能辅助'),
              ('auto', '全自动'),
            ],
            value: mode,
            onChanged: _selectAutoAiMode,
          ),
          const SizedBox(height: 8),
          txt(modeDesc, 12, color: muted),
          if (autoAiConsent && autoAiConsentProvider.isNotEmpty) ...[
            const SizedBox(height: 6),
            txt(
              '已授权服务：$autoAiConsentProvider · 不回溯历史 · 不上传附图',
              12,
              color: blue,
              weight: 6,
            ),
          ],
          const SizedBox(height: 10),
          Container(height: 0.75, color: hairline),
          const SizedBox(height: 4),
          popupOptionRow<int>(
            rowKey: const ValueKey('auto_ai_limit_picker'),
            label: '每日自动额度',
            value: limit,
            options: limitOptions,
            onChanged: (v) {
              if (!busy && v != limit) {
                run(() => sync('autoAi', {'dailyLimit': v}));
              }
            },
          ),
          txt('${statsParts.join(' · ')}（仅计自动提炼）', 12, color: muted),
          if (autoAiLastError.isNotEmpty) ...[
            const SizedBox(height: 4),
            txt('最近提示：$autoAiLastError', 12, color: amber),
          ],
        ],
      ),
    );
  }

  Data? _taskAutoAi(Task t) => t.data['autoAi'] is Map
      ? Map<String, dynamic>.from(t.data['autoAi'] as Map)
      : null;

  List<Widget> _autoAiDetailBadges(Task t) {
    final info = _taskAutoAi(t);
    if (info == null || info.isEmpty) return const [];
    final status = (info['status'] ?? '').toString();
    final cached = info['cached'] == true;
    final prio = (info['priority'] ?? '').toString();
    final rel = (info['relevance'] ?? '').toString();
    return [
      if (status == 'done')
        badge(cached ? '自动 AI · 缓存' : '自动 AI', blue)
      else if (status == 'pending')
        badge('自动提炼排队中', amber)
      else if (status == 'quota')
        badge('自动额度已满 · 本地', amber)
      else if (status == 'fallback')
        badge('自动 AI 已回退', amber),
      if (status == 'done' && prio == 'high')
        badge('高优先', coral)
      else if (status == 'done' && prio == 'normal')
        badge('常规优先', blue)
      else if (status == 'done' && prio == 'low')
        badge('低优先', muted),
      if (status == 'done' && rel == 'high')
        badge('高相关', green)
      else if (status == 'done' && rel == 'medium')
        badge('相关', blue)
      else if (status == 'done' && rel == 'low')
        badge('低相关', muted)
      else if (status == 'done' && rel == 'ignore')
        badge('可忽略', muted),
    ];
  }

  Widget? _autoAiDetailCard(Task t) {
    final info = _taskAutoAi(t);
    if (info == null || info.isEmpty) return null;
    final status = (info['status'] ?? '').toString();
    final model = (info['model'] ?? '').toString().trim();
    final summary = (info['summary'] ?? '').toString().trim();
    final reason = (info['reason'] ?? '').toString().trim();
    final isWarning =
        status == 'fallback' || status == 'quota' || status == 'pending';
    final body = switch (status) {
      'done' =>
        t.steps.isNotEmpty
            ? '${summary.isNotEmpty ? "$summary\n" : ""}已拆分 ${t.steps.length} 项关联任务，可在下方逐项勾选加入待办'
            : summary.isNotEmpty
            ? summary
            : '已完成正文自动提炼（仅文本，不含附图）',
      'pending' => '正在后台排队提炼正文（不含附图），完成前已先展示本地解析结果。',
      'quota' => reason.isNotEmpty ? reason : '今日自动 AI 额度已达上限，已保留本地解析，仍可手动提炼',
      _ => reason.isNotEmpty ? reason : '自动 AI 已回退本地规则并保留原文，仍可手动提炼',
    };
    return Container(
      key: const ValueKey('auto_ai_detail_card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isWarning
            ? amber.withValues(alpha: .10)
            : blue.withValues(alpha: .075),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: txt(
                  status == 'done' ? '自动 AI 提炼结果' : '自动 AI 状态',
                  12,
                  color: isWarning ? amber : blue,
                  weight: 7,
                ),
              ),
              if (model.isNotEmpty) txt(model, 11, color: muted),
            ],
          ),
          const SizedBox(height: 4),
          txt(body, 13, color: isWarning ? amber : ink),
        ],
      ),
    );
  }

  /// 切换至共享 AI 确认弹窗（防止误操作丢失个人凭据）
  Widget switchSharedSheet(BuildContext sheetCtx) =>
      ValueListenableBuilder<int>(
        valueListenable: uiRev,
        builder: (ctx, _, _) => DefaultTextStyle(
          style: TextStyle(color: ink, fontSize: 15),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              6,
              18,
              MediaQuery.paddingOf(ctx).bottom + 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: SheetDragHandle()),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: txt('确认切换至共享 AI', 18, weight: 7)),
                    tap(
                      () => Navigator.of(sheetCtx).maybePop(),
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: .075),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: muted,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                txt(
                  aiHasCustomKey
                      ? '将改用智谱 GLM-4.7-Flash 共享额度；当前已保存的个人接口、模型与 API Key 会安全暂存，随时可一键恢复。'
                      : '当前输入框中有未保存的个人 API Key，切换至共享 AI 后将放弃本次未保存输入。',
                  14,
                  color: muted,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: action(
                        '取消',
                        () => Navigator.of(sheetCtx).maybePop(),
                        enabled: !busy,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: action(
                        '确认切换',
                        () => run(() async {
                          await sync('useShared');
                          popToRoot();
                        }),
                        primary: true,
                        enabled: !busy,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  /// 错误提示弹簧弹窗（使用 Prism UI `showFormSheet` / `SnapSheetRoute`，沿用底层统一表面色避免色块）
  Widget errorSheet(BuildContext sheetCtx, String message) => DefaultTextStyle(
    style: TextStyle(color: ink, fontSize: 15),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        6,
        18,
        MediaQuery.paddingOf(sheetCtx).bottom + 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: SheetDragHandle()),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: txt('提示', 18, weight: 7)),
              tap(
                () => Navigator.of(sheetCtx).maybePop(),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: blue.withValues(alpha: .075),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close_rounded, color: muted, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          txt(message, 14, color: coral),
          const SizedBox(height: 16),
          action('知道了', () => Navigator.of(sheetCtx).maybePop(), primary: true),
        ],
      ),
    ),
  );

  /// 从下方弹出的弹簧卡片模式二级页面（直接透明承载在 `SnapSheetRoute` 统一表面上，消除底部色差块）
  Widget sheetPage(
    BuildContext sheetCtx,
    String modal,
  ) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final t = opened;
      final pad = MediaQuery.paddingOf(ctx);
      final isTop = ModalRoute.of(ctx)?.isCurrent ?? true;
      final showFooter =
          modal == 'edit' ||
          modal == 'new' ||
          (isTop && (busy || notice.isNotEmpty || error.isNotEmpty));
      final pageTitle =
          {
            'edit': '确认待办',
            'new': '新建待办',
            'paste': pasteSources.isNotEmpty ? '合并与拆分提炼' : '粘贴通知',
            'group': 'QQ 群监听',
            'ai': 'AI 提炼设置',
          }[modal] ??
          '设置';
      return DefaultTextStyle(
        style: TextStyle(
          color: Theme.of(ctx).colorScheme.onSurface,
          fontSize: 15,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: SheetDragHandle()),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 14, 10),
              child: Row(
                children: [
                  Expanded(child: txt(pageTitle, 19, weight: 7)),
                  Semantics(
                    label: '关闭',
                    button: true,
                    child: tap(
                      () {
                        if (!busy) Navigator.of(sheetCtx).maybePop();
                      },
                      Container(
                        key: const ValueKey('sheet_close'),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: .075),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: muted,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.75, color: hairline),
            Flexible(
              child: SingleChildScrollView(
                key: ValueKey('sheet_$modal'),
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  showFooter ? 12 : pad.bottom + 18,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _secondaryBody(ctx, modal, t),
                ),
              ),
            ),
            if (showFooter)
              Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: hairline, width: 0.75)),
                ),
                padding: EdgeInsets.fromLTRB(16, 10, 16, pad.bottom + 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isTop && busy) ...[
                      feedbackBanner(
                        aiBusy ? '正在 AI 提炼，请稍候…' : '正在处理…',
                        accent: blue,
                        bannerKey: const ValueKey('sheet_busy_banner'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (isTop && notice.isNotEmpty) ...[
                      feedbackBanner(
                        notice,
                        accent: notice.contains('回退') ? amber : blue,
                        bannerKey: const ValueKey('feedback_notice'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (isTop && error.isNotEmpty) ...[
                      feedbackBanner(
                        error,
                        accent: coral,
                        bannerKey: const ValueKey('feedback_error'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (modal == 'edit' || modal == 'new')
                      action('保存待办', saveTask, primary: true, enabled: !busy),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );

  /// FlClash 风格二级页面容器（由 `BaseNavigator.push` -> `CardPageRoute` 驱动弹簧推进与边缘滑动返回）
  Widget secondaryPage(String modal) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final t = opened;
      final pad = MediaQuery.paddingOf(ctx);
      final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
      final isTop = ModalRoute.of(ctx)?.isCurrent ?? true;
      final pageTitle =
          {
            'edit': '确认待办',
            'new': '新建待办',
            'paste': pasteSources.isNotEmpty ? '合并与拆分提炼' : '粘贴通知',
            'group': 'QQ 群监听',
            'ai': 'AI 提炼设置',
            'import': '备份与恢复',
            'guide': '快速上手',
            'study': '课表与考试',
            'scan': '截图导入课表',
            'classAlerts': '上课提醒与桌面',
            'courses': '全部课程',
            'term': studyDraft['id'] == null ? '新建学期' : '编辑学期',
            'course': studyDraft['id'] == null ? '添加课程' : '编辑课程',
            'release': '更新与分享',
            'trash': '回收站',
            'diag': '监听状态与故障排查',
            'reminders': '提醒自检',
            'theme': '主题',
            'widgets': '桌面小组件',
            'arrange': '整理通知',
            'detail': page == 1 ? '通知详情' : '待办详情',
          }[modal] ??
          '详情';

      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: DefaultTextStyle(
          style: TextStyle(
            color: Theme.of(ctx).colorScheme.onSurface,
            fontSize: 16,
          ),
          child: ColoredBox(
            color: base,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 220,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          blue.withValues(alpha: dark ? .14 : .09),
                          base.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, pad.top + 10, 16, 10),
                      child: Row(
                        children: [
                          Semantics(
                            label: '返回',
                            button: true,
                            child: ElasticPress(
                              child: tap(
                                () {
                                  if (!busy) Navigator.of(ctx).maybePop();
                                },
                                pane(
                                  SizedBox.square(
                                    key: const ValueKey('secondary_back'),
                                    dimension: 42,
                                    child: Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      color: ink,
                                      size: 18,
                                    ),
                                  ),
                                  radius: 21,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: txt(pageTitle, 21, weight: 8)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey('page_$modal'),
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          17,
                          6,
                          17,
                          (modal == 'edit' || modal == 'new')
                              ? 16
                              : keyboard + pad.bottom + 24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _secondaryBody(ctx, modal, t),
                        ),
                      ),
                    ),
                    if (isTop &&
                        (busy || notice.isNotEmpty || error.isNotEmpty))
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          6,
                          16,
                          (keyboard > 0 ? keyboard : pad.bottom) + 12,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (busy) ...[
                              feedbackBanner(
                                aiBusy ? '正在 AI 提炼，请稍候…' : '正在处理…',
                                accent: blue,
                                bannerKey: const ValueKey('page_busy_banner'),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (notice.isNotEmpty) ...[
                              feedbackBanner(
                                notice,
                                accent: notice.contains('回退') ? amber : blue,
                                bannerKey: const ValueKey('feedback_notice'),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (error.isNotEmpty) ...[
                              feedbackBanner(
                                error,
                                accent: coral,
                                bannerKey: const ValueKey('feedback_error'),
                              ),
                              const SizedBox(height: 8),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  List<Widget> _secondaryBody(BuildContext ctx, String modal, Task? t) {
    if (modal == 'study') return studyPage();
    if (modal == 'scan') return scanPage();
    if (modal == 'classAlerts') return classAlerts();
    if (modal == 'courses') return [
      for (final c in terms.firstOrNull?['courses'] ?? [])
        courseRow(c, all: true),
      const SizedBox(height: 12),
      action('添加课程', () => editStudy(false)),
    ];
    if (modal == 'term' || modal == 'course') return studyEditor(modal == 'term');
    if (modal == 'guide') return guideBody();
    if (modal == 'release') return releaseBody();
    if (modal == 'theme') {
      return buildThemeSecondaryBody(ctx);
    }
    if (modal == 'widgets') {
      return buildWidgetsSecondaryBody(ctx);
    }
    if (modal == 'trash') {
      return buildTrashSecondaryBody(ctx);
    }
    if (modal == 'arrange' && t != null) return arrangement(t);
    if (modal == 'detail' && t != null) {
      return [
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!t.active || !hasCustomCategory(t.data)) tag(t),
                  if (t.timeKind == 'deadline')
                    badge('截止时间', amber)
                  else if (t.timeKind == 'event')
                    badge(t.rangeEnd == null ? '活动开始' : '起止时间', blue),
                  if (t.isOverdueAt(now)) badge('已逾期', coral),
                  if (t.needsConfirm && t.pendingReview) badge('待确认', amber),
                  ..._autoAiDetailBadges(t),
                  if ((t.data['source'] ?? '') != '自动 AI' ||
                      _taskAutoAi(t) == null)
                    txt(t.data['source'] ?? '', 13, color: muted),
                ],
              ),
              const SizedBox(height: 12),
              txt(t.planTitle, 20, weight: 7),
              const SizedBox(height: 8),
              if (t.active ||
                  (t.data['quiet'] != true &&
                      t.steps.isEmpty &&
                      t.data['proposal'] == null &&
                      t.timeKind != 'unknown'))
                txt(
                  '${ymd(t.at)}  ${t.time}  ·  ${t.place}',
                  14,
                  color: t.isOverdueAt(now) ? coral : blue,
                ),
              if (t.deadlineAt > 0 && t.eventAt > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: base.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(
                        '截止时间：${formatDateTimeShort(t.deadlineAt, now: now)}',
                        13,
                        color: amber,
                        weight: 6,
                      ),
                      const SizedBox(height: 3),
                      txt(
                        '活动开始：${formatDateTimeShort(t.eventAt, now: now)}',
                        13,
                        color: blue,
                        weight: 6,
                      ),
                    ],
                  ),
                ),
              ],
              if (t.needsConfirm &&
                  t.steps.isEmpty &&
                  t.data['proposal'] == null &&
                  t.confirmReason.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: amber.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: txt(
                    '待确认提示：${t.confirmReason}',
                    13,
                    color: amber,
                    weight: 6,
                  ),
                ),
              ],
              if (t.registration.isNotEmpty &&
                  t.steps.isEmpty &&
                  t.data["proposal"] == null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: base.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt('报名 / 参与要求', 12, color: muted, weight: 6),
                      const SizedBox(height: 3),
                      txt(t.registration, 14),
                    ],
                  ),
                ),
              ],
              if (t.steps.isEmpty &&
                  t.note.isNotEmpty &&
                  (!t.inbox || (t.note != t.raw && t.note != t.name))) ...[
                const SizedBox(height: 12),
                txt(t.note, 15),
              ],
              if (_autoAiDetailCard(t) case final card?) ...[
                const SizedBox(height: 10),
                card,
              ],
              const SizedBox(height: 12),
              txt(
                [
                  '来自 ${t.group}  ${t.data["sender"] ?? ""}'.trim(),
                  if (!t.active ||
                      parseRemindLeads(t.data['remindLeads'])?.isNotEmpty !=
                          true)
                    '提醒：${taskReminderSummary(t)}',
                ].join('  ·  '),
                13,
                color: muted,
              ),
            ],
          ),
        ),
        if (t.active) taskExtras(t),
        ...planDetails(t),
        if (t.inbox)
          ...timeline(t)
        else if (t.raw.isNotEmpty && t.raw != t.note)
          tile(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt('通知原文（保留核对）', 13, color: muted, weight: 6),
                const SizedBox(height: 6),
                txt(t.raw, 14),
              ],
            ),
          ),
        if (t.images.isNotEmpty)
          tile(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: txt(
                        '本地附图 (${t.images.length})',
                        13,
                        color: muted,
                        weight: 6,
                      ),
                    ),
                    txt('仅本机保存 · 不上传', 12, color: muted),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: t.images.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => tap(
                      () => openImagePreview(i),
                      ClipRRect(
                        key: ValueKey('attachment_thumb_$i'),
                        borderRadius: BorderRadius.circular(14),
                        child: localImage(t.images[i], width: 112, height: 112),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (t.active ||
                  (t.steps.isEmpty &&
                      t.data['proposal'] == null &&
                      t.data['quiet'] != true))
                action(
                  !t.active
                      ? (t.category == '自愿报名' ? '我要参加' : '确认并加入待办')
                      : t.done
                      ? '恢复待办'
                      : '标为完成',
                  () => t.active ? toggle(t) : edit(t.data),
                  primary: true,
                  enabled: !busy,
                ),
              const SizedBox(height: 10),
              if (t.steps.isEmpty && t.data['proposal'] == null)
                Row(
                  children: [
                    Expanded(
                      child: action(
                        '添加到日历',
                        () => addToCalendar(t),
                        enabled: !busy,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: action('编辑', () => edit(t.data), enabled: !busy),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (t.active) ...[
                    Expanded(
                      child: action(
                        '分享',
                        () => shareText(publicTaskText(t)),
                        enabled: !busy,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (t.raw.isNotEmpty &&
                      t.data['linked'] != true &&
                      t.data['resolved'] == null) ...[
                    Expanded(
                      child: action(
                        config['shared'] == true ? '发至智谱提炼' : 'AI 提炼',
                        () => ai(t.data),
                        enabled: !busy,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: action(
                      '删除',
                      () => openDeleteSheet(t),
                      danger: true,
                      enabled: !busy,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ];
    }

    if (modal == 'edit' || modal == 'new') {
      return [
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(
                'name',
                '标题',
                hint: modal == 'new' ? '明天15:00 组会 @教一楼' : '例如：提交实践方案',
              ),
              if (modal == 'new') quickSuggestion(),
              ...timeControls(),
              reminderTimeHint(),
              const SizedBox(height: 12),
              field('place', '地点', hint: '可选'),
              field('registration', '报名 / 参与要求', hint: '如问卷链接、携带材料等'),
              field('note', '备注', lines: 3, hint: '可选'),
            ],
          ),
        ),
        taskOptions(),
        if ((draft['raw'] ?? '').toString().trim().isNotEmpty)
          tile(
            Column(
              key: const ValueKey('edit_raw_preview'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt('通知原文（已保留，可离线核对）', 12, color: muted, weight: 6),
                const SizedBox(height: 6),
                txt((draft['raw'] ?? '').toString(), 13, color: muted),
              ],
            ),
          ),
      ];
    }

    if (modal == 'paste') {
      final isBatch = pasteSources.isNotEmpty;
      final splitHint = switch (pasteSplitMode) {
        'paragraph' => '按空行（连续换行）拆为独立段落逐段本地提炼，合并同一事项只需删去中间空行',
        'line' => '按单行换行逐行本地提炼，适合清单式多条通知快速拆分',
        _ => '自动识别多项任务，保留每项的原文和时间',
      };
      return [
        if (isBatch)
          tile(
            Column(
              key: const ValueKey('batch_provenance_card'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: txt(
                        '已按顺序合并 ${pasteSources.length} 条通知',
                        14,
                        weight: 7,
                      ),
                    ),
                    badge('仅本地 · 未保存', blue),
                  ],
                ),
                const SizedBox(height: 6),
                txt('可编辑正文，用换行或空行分隔不同事项。', 12, color: muted),
                const SizedBox(height: 8),
                for (final src in pasteSources.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${src.index}. ${src.provenanceLabel.isNotEmpty ? src.provenanceLabel : "通知"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                if (pasteSources.length > 5)
                  txt(
                    '… 共 ${pasteSources.length} 条来源（完整来源见下方正文）',
                    12,
                    color: muted,
                  ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: tap(
                    resetBatchRawText,
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 6,
                      ),
                      child: txt('恢复初始合并正文', 12, color: blue, weight: 6),
                    ),
                  ),
                ),
              ],
            ),
          ),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(
                'raw',
                isBatch ? '合并正文（可编辑合并，或通过换行拆分）' : '通知原文',
                lines: isBatch ? 9 : 7,
                hint: isBatch
                    ? '编辑或按换行拆分多条通知，仅本机离线提炼'
                    : '把 QQ 消息粘贴到这里，提炼后可以修改，支持换行拆分多条',
                readOnly: busy,
                onChanged: (_) {
                  if (pastePreviewItems.isNotEmpty && !pastePreviewStale) {
                    refresh(() => pastePreviewStale = true);
                  }
                },
              ),
              txt('拆分与提炼方式', 12, color: muted, weight: 6),
              const SizedBox(height: 6),
              SegmentedControl<String>(
                segments: const [
                  ('auto', '智能提炼'),
                  ('paragraph', '按空行拆分'),
                  ('line', '按换行拆分'),
                ],
                value: pasteSplitMode,
                onChanged: (v) {
                  if (busy) return;
                  refresh(() {
                    pasteSplitMode = v;
                    if (pastePreviewItems.isNotEmpty) {
                      pastePreviewStale = true;
                    }
                  });
                },
              ),
              const SizedBox(height: 6),
              txt(splitHint, 12, color: muted),
              const SizedBox(height: 12),
              action('本地提炼', () => parse(false), primary: true, enabled: !busy),
              const SizedBox(height: 10),
              if (isBatch)
                txt('仅本机离线规则提炼与预览 · 不自动保存，也不会发送到云端 AI', 12, color: muted)
              else ...[
                txt(
                  aiUsingShared
                      ? '共享 AI（智谱 $sharedModel）· 仅本次点击发送正文，不含附图'
                      : aiHasCustomKey
                      ? '个人配置（$aiCurrentModel）· 仅本次点击发送正文，不含附图'
                      : '当前仅本地规则 · 点下方将安全回退本地并保留原文',
                  12,
                  color: muted,
                ),
                const SizedBox(height: 6),
                action('AI 提炼（失败自动回退本地）', () => parse(true), enabled: !busy),
              ],
            ],
          ),
        ),
        if (pastePreviewItems.isNotEmpty)
          tile(
            Column(
              key: const ValueKey('paste_local_preview'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: txt(
                        '本地提炼预览 · ${pastePreviewItems.length} 项',
                        15,
                        weight: 7,
                      ),
                    ),
                    if (pastePreviewItems.length > 1)
                      tap(
                        toggleAllPastePreviewItems,
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 6,
                          ),
                          child: txt(
                            pasteSelectedIds.length == pastePreviewItems.length
                                ? '清空'
                                : '全选',
                            13,
                            color: blue,
                            weight: 6,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                txt('尚未保存 · 可勾选批量加入待办，或点「编辑」单独核对后再保存。', 12, color: muted),
                if (pastePreviewStale) ...[
                  const SizedBox(height: 8),
                  feedbackBanner('正文或拆分方式已修改，点上方「本地提炼」刷新预览', accent: amber),
                ],
                const SizedBox(height: 10),
                for (final item in pastePreviewItems) ...[
                  Builder(
                    builder: (_) {
                      final d = item.draft;
                      final selected = pasteSelectedIds.contains(
                        item.previewId,
                      );
                      final title = (d['name'] ?? '').toString().trim();
                      final place = (d['place'] ?? '').toString().trim();
                      final timeKind = (d['timeKind'] ?? 'unknown').toString();
                      final conf = d['confidence'] is num
                          ? (d['confidence'] as num).round()
                          : null;
                      final reason = (d['confirmReason'] ?? '')
                          .toString()
                          .trim();
                      return Container(
                        key: ValueKey('paste_preview_${item.previewId}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: selected
                              ? blue.withValues(alpha: .075)
                              : base.withValues(alpha: .7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? blue.withValues(alpha: .35)
                                : hairline,
                            width: 0.75,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            tap(
                              () => togglePastePreviewItem(item.previewId),
                              Padding(
                                padding: const EdgeInsets.only(
                                  right: 8,
                                  top: 2,
                                ),
                                child: Icon(
                                  selected
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  color: selected ? blue : muted,
                                  size: 21,
                                ),
                              ),
                            ),
                            Expanded(
                              child: tap(
                                () => togglePastePreviewItem(item.previewId),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    txt(
                                      title.isNotEmpty ? title : '未命名待办',
                                      15,
                                      weight: 6,
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        txt(
                                          '${formatPreviewStepTime(d)} · ${timeKindLabel(timeKind)}${place.isNotEmpty ? " · $place" : ""}',
                                          12,
                                          color: blue,
                                          weight: 6,
                                        ),
                                        if (item.fromSteps) badge('多任务', blue),
                                        if (d['needsConfirm'] == true)
                                          badge('待确认', amber),
                                        if (d['isChitchat'] == true)
                                          badge('闲聊', muted),
                                        if (d['category'] == '自愿报名')
                                          badge('自愿报名', blue),
                                        if (d['category'] == '结果公示')
                                          badge('结果公示', muted),
                                        if (d['proposal'] != null)
                                          badge('变更建议', amber),
                                      ],
                                    ),
                                    if (item.provenance.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        '来源：${item.provenance}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                    if (item.evidence.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        '${item.evidence}${conf != null ? " · 置信度 $conf%" : ""}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                    if (reason.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      txt(reason, 12, color: amber),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            tap(
                              () => editPastePreviewItem(item),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: txt('编辑', 13, color: blue, weight: 6),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 4),
                action(
                  pasteSelectedIds.isEmpty
                      ? '请勾选要加入的待办'
                      : '加入所选待办（${pasteSelectedIds.length}）',
                  saveSelectedPastePreview,
                  primary: true,
                  enabled:
                      !busy &&
                      !pastePreviewStale &&
                      pasteSelectedIds.isNotEmpty,
                ),
              ],
            ),
          ),
      ];
    }

    if (modal == 'group') {
      return [
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (draftKeywords.isNotEmpty) ...[
                txt(
                  '已添加关键词（${draftKeywords.length}）',
                  12,
                  color: muted,
                  weight: 6,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kw in draftKeywords)
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            txt(kw, 13, color: blue, weight: 6),
                            const SizedBox(width: 4),
                            tap(
                              () => removeDraftKeyword(kw),
                              Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                  color: blue,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: field('target', '新增群名关键词', hint: '支持逗号或换行一次添加多个'),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: action('添加', addDraftKeywordsFromInput),
                  ),
                ],
              ),
              action('保存关键词', saveGroupKeywords, primary: true),
              if (draftKeywords.isNotEmpty) ...[
                const SizedBox(height: 8),
                action(
                  '清空全部',
                  () => refresh(() {
                    draftKeywords = [];
                    fields['target']!.clear();
                  }),
                  danger: true,
                ),
              ],
            ],
          ),
        ),
      ];
    }

    if (modal == 'ai') {
      final savedModel = (config['savedCustomModel'] ?? '').toString().trim();
      final restoreLabel = savedModel.isEmpty
          ? '恢复暂存的个人配置'
          : '恢复暂存的个人配置（$savedModel）';
      return [
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: txt('当前 AI 模式', 15, weight: 7)),
                  badge(
                    aiUsingShared
                        ? '共享 AI'
                        : aiHasCustomKey
                        ? '个人配置'
                        : '仅本地规则',
                    aiUsingShared
                        ? blue
                        : aiHasCustomKey
                        ? green
                        : muted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              txt(
                aiUsingShared
                    ? '智谱 GLM-4.7-Flash · 共享额度'
                    : aiHasCustomKey
                    ? '$aiCurrentHost · $aiCurrentModel · 密钥已本机加密保存'
                    : aiHasPreset
                    ? '已停用共享 AI，所有提炼均在本地离线完成'
                    : '未配置个人密钥，所有提炼均在本地离线完成',
                13,
                color: muted,
              ),
              const SizedBox(height: 6),
              txt(
                autoAiMode == 'off'
                    ? '仅点「AI 提炼」时发送通知正文，不自动上传监听通知，绝不上传附图。'
                    : '已开启自动 AI（${autoAiModeLabel(autoAiMode)}），仅发送新匹配通知正文，绝不上传附图；手动「AI 提炼」随时可用。',
                12,
                color: muted,
              ),
              if (aiUsingShared) ...[
                if (aiHasSavedCustom) ...[
                  const SizedBox(height: 10),
                  action(
                    restoreLabel,
                    () => run(() async {
                      await sync('restoreCustom');
                      popToRoot();
                    }),
                    enabled: !busy,
                  ),
                ],
                const SizedBox(height: 8),
                action(
                  '停用共享 AI，仅用本地规则',
                  () => run(() async {
                    await sync('settings', {
                      'apiKey': '',
                      'keepSavedCustom': true,
                    });
                    popToRoot();
                  }),
                  enabled: !busy,
                ),
              ] else ...[
                if (aiHasPreset) ...[
                  const SizedBox(height: 10),
                  action(
                    aiHasCustomKey
                        ? '切换至共享 AI（暂存个人配置）'
                        : '切换至共享 AI（智谱 GLM-4.7-Flash）',
                    () {
                      if (aiHasCustomKey || value('key').isNotEmpty) {
                        openSwitchSharedConfirmSheet();
                      } else {
                        run(() async {
                          await sync('useShared');
                          popToRoot();
                        });
                      }
                    },
                    enabled: !busy,
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  action('填入智谱 GLM-4.7-Flash 默认地址', () {
                    fields['endpoint']!.text = sharedEndpoint;
                    fields['model']!.text = sharedModel;
                  }, enabled: !busy),
                ],
                if (!aiHasCustomKey && aiHasSavedCustom) ...[
                  const SizedBox(height: 8),
                  action(
                    restoreLabel,
                    () => run(() async {
                      await sync('restoreCustom');
                      popToRoot();
                    }),
                    enabled: !busy,
                  ),
                ],
              ],
            ],
          ),
        ),
        _autoAiSettingsTile(),
        if (config.containsKey("manualUsage")) tile(manualUsageControls()),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt('个人接口与密钥', 15, weight: 7),
              const SizedBox(height: 10),
              field('endpoint', '兼容 OpenAI 的 HTTPS 接口'),
              field('model', '模型名称'),
              field(
                'key',
                'API Key',
                secret: true,
                hint: apiKey.isEmpty ? '仅用于向所选接口认证' : '已长期保存，留空保持不变（更换接口需重填）',
              ),
              const SizedBox(height: 4),
              action(
                '保存配置',
                () => run(() async {
                  endpointUri(value('endpoint'));
                  if (value('model').isEmpty) {
                    throw const FormatException('请填写模型名称');
                  }
                  final key = value('key');
                  if (config['shared'] == true && key.isEmpty) {
                    if (value('endpoint') != sharedEndpoint ||
                        value('model') != sharedModel) {
                      throw const FormatException('更换共享接口或模型请填写自己的 API Key');
                    }
                    popToRoot();
                    return;
                  }
                  final same = config['endpoint'] == value('endpoint');
                  if (config['shared'] != true &&
                      apiKey.isNotEmpty &&
                      key.isEmpty &&
                      !same) {
                    throw const FormatException(
                      '更换接口地址需填写对应的新 API Key，以免误清原密钥',
                    );
                  }
                  final nextKey = key.isEmpty && same ? apiKey : key;
                  await sync('settings', {
                    'endpoint': value('endpoint'),
                    'model': value('model'),
                    'apiKey': nextKey,
                    if (nextKey.isEmpty && aiHasSavedCustom)
                      'keepSavedCustom': true,
                  });
                  apiKey = nextKey;
                  popToRoot();
                }),
                primary: true,
                enabled: !busy,
              ),
              if (apiKey.isNotEmpty) ...[
                const SizedBox(height: 8),
                action(
                  '清除已保存密钥',
                  () => run(() async {
                    await sync('settings', {'apiKey': ''});
                    apiKey = '';
                    popToRoot();
                  }),
                  danger: true,
                  enabled: !busy,
                ),
              ],
            ],
          ),
        ),
      ];
    }

    if (modal == 'reminders') return reminderChecks();
    if (modal == 'diag') {
      return [
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              diagRow('监听总体状态', listenerStatusLabel, listenerStatusColor),
              diagRow(
                '通知使用权授权',
                diag['permissionGranted'] == true ? '已授权' : '未授权',
                diag['permissionGranted'] == true ? green : coral,
              ),
              diagRow(
                '后台服务连接',
                config['connected'] == true ? '已连接' : '未连接',
                config['connected'] == true ? green : amber,
              ),
              diagRow(
                '本地提醒通知权限',
                diag['notificationsEnabled'] != false ? '已允许' : '已关闭',
                diag['notificationsEnabled'] != false ? green : amber,
              ),
              diagRow(
                '电池优化白名单',
                diag['ignoringBattery'] == true ? '已放行' : '受系统限制',
                diag['ignoringBattery'] == true ? green : amber,
              ),
              diagRow(
                '待处理持久化队列',
                '${diag["pendingQueueCount"] ?? 0} 条',
                (diag['pendingQueueCount'] as int? ?? 0) > 0 ? amber : muted,
              ),
              const SizedBox(height: 6),
              txt(
                '最近连接：${formatClockMillis((diag["lastConnectedAt"] as int?) ?? 0)}  ·  最近收到：${formatClockMillis((diag["lastNotificationAt"] as int?) ?? 0)}  ·  重连请求：${diag["reconnectCount"] ?? 0} 次',
                12,
                color: muted,
              ),
            ],
          ),
        ),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              action('尝试重连服务并处理队列', rebindListener, primary: true),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: action('通知使用权设置', requestAccess)),
                  const SizedBox(width: 8),
                  Expanded(child: action('立即处理队列', flushQueue)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: action(
                      '应用详情 / 自启动',
                      () => openSystemSetting('openAppSettings'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: action(
                      '电池优化设置',
                      () => openSystemSetting('openBatterySettings'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              txt(
                diag['isHyperOs'] == true
                    ? '检测到小米 / HyperOS · 后台保活建议'
                    : 'HyperOS / 手机后台保活排查清单',
                15,
                weight: 7,
                color: blue,
              ),
              const SizedBox(height: 8),
              txt(
                '1. 在系统「通知使用权」中确认已勾选校园待办 Prism（若已勾选但显示未连接，可先点上方重连或关闭再重新开启）。\n'
                '2. 在「应用详情」中开启自启动，并将省电策略设为「无限制」。\n'
                '3. 锁屏或清理后台后，待处理队列会自动持久化并在恢复时补录，不会重复生成待办。\n'
                '4. 请在 QQ / TIM 中允许状态栏显示消息详情；本应用不绕过任何系统权限。',
                13,
                color: muted,
              ),
            ],
          ),
        ),
      ];
    }

    if (modal == 'import') {
      return buildBackupSecondaryBody(ctx);
    }

    return const [];
  }

  Widget _settingsGroup({
    required Key groupKey,
    required String title,
    required IconData icon,
    required List<Widget> children,
    bool first = false,
  }) => Padding(
    key: groupKey,
    padding: EdgeInsets.only(top: first ? 0 : 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 9),
          child: Row(
            children: [
              symbolPlate(icon, blue, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: txt(title, 18, weight: 7),
                ),
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: paper,
            border: Border.all(
              color: hairline.withValues(alpha: .38),
              width: 1,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Container(
                    key: ValueKey('settings_divider_${title}_$i'),
                    height: 2,
                    color: scheme.outlineVariant.withValues(
                      alpha: dark ? .55 : .48,
                    ),
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _settingsRow({
    Key? rowKey,
    required String label,
    Widget? extraSubtitle,
    required Widget trailing,
    VoidCallback? onTap,
    bool constrainTrailing = true,
    EdgeInsets padding = const EdgeInsets.symmetric(vertical: 8),
  }) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (_, box) {
            final maxTrailing = (box.maxWidth * 0.50).clamp(0.0, 220.0);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(label, 15, weight: 5),
                      if (extraSubtitle != null) ...[
                        const SizedBox(height: 4),
                        extraSubtitle,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                constrainTrailing
                    ? ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxTrailing),
                        child: trailing,
                      )
                    : trailing,
              ],
            );
          },
        ),
      ),
    );
    return GestureDetector(
      key: rowKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: content,
    );
  }

  Widget _settingsNavRow({
    Key? rowKey,
    required String label,
    Widget? extraSubtitle,
    String value = '',
    Color? valueColor,
    required VoidCallback onTap,
  }) => _settingsRow(
    rowKey: rowKey,
    label: label,
    extraSubtitle: extraSubtitle,
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (value.isNotEmpty)
          Flexible(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: valueColor ?? muted,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        const SizedBox(width: 4),
        GlyphIcon(Glyphs.chevronForward, size: 16, color: muted),
      ],
    ),
  );

  Widget _settingsSwitchRow({
    Key? rowKey,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool feedback = true,
  }) => _settingsRow(
    rowKey: rowKey,
    label: label,
    constrainTrailing: false,
    padding: const EdgeInsets.symmetric(vertical: 2),
    onTap: () {
      if (feedback) PrismFeedback.selectionClick();
      onChanged(!value);
    },
    trailing: Switch(
      value: value,
      onChanged: (v) {
        if (feedback) PrismFeedback.selectionClick();
        onChanged(v);
      },
      semanticLabel: label,
    ),
  );

  Widget _settingsPopupRow<T>({
    Key? rowKey,
    required String label,
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
  }) {
    final currentText = options
        .firstWhere((e) => e.$1 == value, orElse: () => options.first)
        .$2;
    PopupOpen? openMenu;
    return _settingsRow(
      rowKey: rowKey,
      label: label,
      onTap: () => openMenu?.call(),
      trailing: PopupAnchor(
        bare: true,
        targetBuilder: (open) {
          openMenu = open;
          return tap(
            open,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                      child: PopupValueText(
                        currentText,
                        alignment: AlignmentDirectional.centerEnd,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GlyphIcon(Glyphs.picker, size: 16, color: muted),
                ],
              ),
            ),
          );
        },
        popupBuilder: (_) => PopupMenu(
          items: [
            for (final opt in options)
              PopupMenuItem(
                label: opt.$2,
                checked: opt.$1 == value,
                onPressed: () => onChanged(opt.$1),
              ),
          ],
        ),
      ),
    );
  }

  bool get reminderBlocked =>
      diag['notificationsEnabled'] == false || diag['reminderChannel'] == false;
  bool get reminderSilent => diag['reminderSilent'] == true;
  bool get reminderFailed => (diag['alarmFailures'] as int? ?? 0) > 0;
  String get reminderStatus => reminderBlocked
      ? '通知已关闭'
      : reminderFailed
      ? '需修复'
      : reminderSilent
      ? '静默提醒'
      : diag['exactAlarmAllowed'] == true
      ? '精确提醒'
      : '普通提醒';

  List<Widget> reminderChecks() {
    final exact = diag['exactAlarmAllowed'] == true;
    final enabled = config['remindEnabled'] != false;
    final next = DateTime.fromMillisecondsSinceEpoch(
      diag['nextReminder'] as int? ?? 0,
    );
    final recoveredAt = DateTime.fromMillisecondsSinceEpoch(
      diag['recoveredAt'] as int? ?? 0,
    );
    final recovered = diag['recoveredCount'] as int? ?? 0;
    final due = diag['probeDue'] as int? ?? 0;
    final result = diag['probeResult'] as int? ?? 0;
    final waiting =
        due > 0 && result == 0 && now.millisecondsSinceEpoch - due < 120000;
    final probeMode = switch (diag['probeMode']) {
      'normal' => '普通',
      'exact' => '精确',
      _ => '上次',
    };
    final ms = result - due;
    final delay = ms <= 0
        ? '准时'
        : ms < 1000
        ? '延迟 $ms 毫秒'
        : '延迟 ${(ms / 1000).toStringAsFixed(1)} 秒';
    final summary = due == 0
        ? ''
        : waiting
        ? '已安排测试，等待系统触发'
        : result <= 0
        ? '上次测试未送出，请检查权限后重试'
        : '${probeMode}测试 · ${hm(DateTime.fromMillisecondsSinceEpoch(result))}';
    Widget link(
      String title,
      String status,
      String method, {
      bool warn = false,
    }) => _settingsNavRow(
      rowKey: ValueKey(method),
      label: title,
      value: status,
      valueColor: warn ? coral : null,
      onTap: () => openSystemSetting(method),
    );
    return [
      txt(
        !enabled
            ? '提醒已关闭'
            : reminderSilent && !reminderBlocked && !reminderFailed
            ? '${exact ? "精确" : "普通"}提醒 · 静默'
            : reminderStatus,
        20,
        weight: 7,
      ),
      const SizedBox(height: 6),
      txt(
        !enabled
            ? '请先返回设置开启提醒。'
            : reminderBlocked
            ? '请开启系统通知和待办提醒渠道，否则无法显示提醒。'
            : reminderFailed
            ? '部分闹钟未能安排，请检查系统限制后重新安排。'
            : reminderSilent
            ? '提醒渠道处于静默状态。如需响铃或振动，请点“待办提醒渠道”调整。'
            : exact
            ? '已允许精确闹钟。系统省电策略仍可能影响送达。'
            : '普通提醒可能延迟。重要待办建议允许“闹钟和提醒”。',
        14,
        color: muted,
      ),
      if (enabled && !reminderBlocked && next.isAfter(now)) ...[
        const SizedBox(height: 10),
        txt('下次提醒  ${ymd(next)}  ${hm(next)}', 15, weight: 6),
      ],
      const SizedBox(height: 14),
      link(
        '系统通知权限',
        diag['notificationsEnabled'] == false ? '去开启' : '已允许',
        'openNotificationSettings',
        warn: diag['notificationsEnabled'] == false,
      ),
      Container(height: 1, color: hairline),
      link(
        '待办提醒渠道',
        diag['reminderChannel'] == false
            ? '去开启'
            : reminderSilent
            ? '已静默'
            : '已开启',
        'openReminderChannel',
        warn: diag['reminderChannel'] == false || reminderSilent,
      ),
      if (diag['exactConfigurable'] == true) ...[
        Container(height: 1, color: hairline),
        link('闹钟和提醒', exact ? '已允许' : '去授权', 'openExactSettings'),
      ],
      Container(height: 1, color: hairline),
      link(
        '电池优化',
        diag['ignoringBattery'] == true ? '不受限制' : '系统管理',
        'openBatterySettings',
      ),
      const SizedBox(height: 18),
      if (recovered > 0 && recoveredAt.millisecondsSinceEpoch > 0) ...[
        txt(
          '最近补发 · ${ymd(recoveredAt)} ${hm(recoveredAt)} · $recovered 条',
          14,
          color: blue,
          weight: 6,
        ),
        const SizedBox(height: 6),
        txt('仅补发过去 15 分钟内已安排且尚未发出的提醒，每项保留最近一次。', 13, color: muted),
        const SizedBox(height: 12),
      ],
      if (diag['xiaomiDevice'] == true) ...[
        txt('小米 / 澎湃 OS', 15, weight: 6),
        const SizedBox(height: 6),
        txt(
          '若锁屏后提醒延迟，请在系统设置中搜索「后台自启动」并允许校园待办，再到应用信息中检查省电策略。设置后可锁屏测试提醒。',
          13,
          color: muted,
        ),
        const SizedBox(height: 12),
      ],
      if (summary.isNotEmpty) ...[
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            txt(summary, 14, color: ink),
            if (result > 0) txt(delay, 14, color: muted),
          ],
        ),
        const SizedBox(height: 12),
      ],
      action(
        waiting ? '等待测试提醒' : '10 秒后测试提醒',
        () => run(() => sync('testReminder')),
        primary: true,
        enabled: enabled && !busy && !reminderBlocked && !waiting,
      ),
      const SizedBox(height: 10),
      action(
        '重新安排提醒',
        () => run(() async {
          await sync('repairReminders');
          refresh(
            () => _bindFeedback(
              nextNotice: reminderFailed ? '部分提醒未能安排，请检查系统限制' : '已重新安排提醒',
            ),
          );
        }),
        enabled: enabled && !busy,
      ),
      const SizedBox(height: 10),
      txt('测试不会创建待办。重新安排会检查未来提醒，并为每项待办补发最近 15 分钟内最新一次漏掉的提醒。', 13, color: muted),
    ];
  }

  List<Widget> controls() {
    final remindEnabled = config['remindEnabled'] != false;
    final remindMinutes = (config['remindMinutes'] as int?) ?? 30;
    final allDayHour = (config['remindAllDayHour'] as int?) ?? 8;
    final allDayMin = (config['remindAllDayMinute'] as int?) ?? 30;
    final status = switch (diag['statusCode']) {
      'NO_TARGET' => diag['permissionGranted'] == false ? '未授权' : '待设置',
      'NO_PERMISSION' => '未授权',
      'DISCONNECTED' => '待重连',
      'CONNECTED' => '运行中',
      _ => listenerStatusLabel,
    };
    return [
      _settingsGroup(
        groupKey: const ValueKey('settings_group_listener'),
        title: '通知与提炼',
        icon: Icons.forum_outlined,
        first: true,
        children: [
          _settingsNavRow(
            rowKey: const ValueKey('settings_qq_listener_row'),
            label: 'QQ 通知监听',
            value: status,
            valueColor: diag['permissionGranted'] == false
                ? coral
                : listenerStatusColor,
            onTap: openDiagnostics,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('settings_keywords_row'),
            label: '群名关键词',
            value: targetKeywords.isEmpty
                ? '去添加'
                : '${targetKeywords.length} 个',
            onTap: openGroupSheet,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('settings_ai_row'),
            label: 'AI 提炼',
            extraSubtitle: autoAiMode != 'off'
                ? txt(
                    '自动 AI：${autoAiModeLabel(autoAiMode)} · 今日 $autoAiUsedToday/$autoAiDailyLimit 次',
                    12,
                    color: blue,
                  )
                : autoAiRevoked
                ? txt('自动 AI 已因配置变更暂停，点击重新确认', 12, color: amber)
                : null,
            value: aiStatusTag,
            onTap: () => showForm('ai', {...config, 'key': ''}),
          ),
          _settingsSwitchRow(
            rowKey: const ValueKey('settings_auto_add_row'),
            label: '自动加入待办',
            value: config['auto'] == true,
            onChanged: (v) => run(() => sync('settings', {'auto': v})),
          ),
        ],
      ),
      _settingsGroup(
        groupKey: const ValueKey('settings_group_reminder'),
        title: '待办提醒',
        icon: Icons.notifications_none_rounded,
        children: [
          _settingsSwitchRow(
            rowKey: const ValueKey('settings_remind_enabled_row'),
            label: '启用提醒',
            value: remindEnabled,
            onChanged: (v) => run(() async {
              if (v && diag['notificationsEnabled'] == false) {
                await native('requestNotificationPermission');
              }
              await sync('settings', {'remindEnabled': v});
            }),
          ),
          if (remindEnabled) ...[
            _settingsPopupRow<int>(
              rowKey: const ValueKey('remind_lead_picker'),
              label: '默认提前',
              value: taskRemindLeadOptions.contains(remindMinutes)
                  ? remindMinutes
                  : 30,
              options: const [
                (0, '准时'),
                (10, '10 分钟'),
                (15, '15 分钟'),
                (30, '30 分钟'),
                (60, '1 小时'),
                (120, '2 小时'),
                (1440, '1 天'),
              ],
              onChanged: (v) => changeReminderSetting({'remindMinutes': v}),
            ),
            _settingsPopupRow<String>(
              rowKey: const ValueKey('remind_allday_picker'),
              label: '全天提醒时刻',
              value: '${two(allDayHour)}:${two(allDayMin)}',
              options: const [
                ('08:00', '08:00'),
                ('08:30', '08:30'),
                ('09:00', '09:00'),
                ('12:00', '12:00'),
                ('20:00', '20:00'),
              ],
              onChanged: (slot) {
                final parts = slot.split(':');
                changeReminderSetting({
                  'remindAllDayHour': int.parse(parts[0]),
                  'remindAllDayMinute': int.parse(parts[1]),
                });
              },
            ),
            _settingsNavRow(
              rowKey: const ValueKey('reminder_check_row'),
              label: '提醒自检',
              value: reminderStatus,
              valueColor: reminderBlocked || reminderFailed || reminderSilent
                  ? coral
                  : null,
              onTap: () {
                pushSecondary('reminders');
                reload();
              },
            ),
          ],
        ],
      ),
      _settingsGroup(
        groupKey: const ValueKey('settings_group_appearance'),
        title: '外观与数据',
        icon: Icons.tune_rounded,
        children: [
          _settingsNavRow(
            rowKey: const ValueKey('open_theme_page'),
            label: '主题',
            value: themeModeLabel(widget.themeMode),
            onTap: openThemePage,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('open_widgets_page'),
            label: '桌面小组件',
            value: widgetStyleLabel(widgetStyle),
            onTap: openWidgetsPage,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('settings_trash_row'),
            label: '回收站',
            value: trash.isEmpty ? '空' : '${trash.length} 项',
            onTap: openTrash,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('settings_import_row'),
            label: '备份与恢复',
            onTap: openImport,
          ),
          _settingsNavRow(
            rowKey: const ValueKey('guide95'),
            label: '快速上手',
            onTap: () => pushSecondary('guide'),
          ),
          _settingsNavRow(
            rowKey: const ValueKey('release95'),
            label: '更新与分享',
            value: '查看',
            onTap: () => pushSecondary('release'),
          ),
        ],
      ),
      const SizedBox(height: 12),
    ];
  }
}

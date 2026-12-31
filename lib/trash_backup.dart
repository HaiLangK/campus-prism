part of 'main.dart';

extension TrashBackupPanel on _Home {
  List<Widget> buildTrashSecondaryBody(BuildContext ctx) {
    if (trash.isEmpty) {
      return [
        tile(
          Padding(
            key: const ValueKey('trash_empty_state'),
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: blue.withValues(alpha: .08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    color: muted,
                    size: 24,
                  ),
                ),
                const SizedBox(height: 12),
                txt('回收站为空', 16, weight: 7),
                const SizedBox(height: 6),
                Text(
                  '删除的待办和通知会在此保留 $trashRetentionDays 天，期间可随时恢复，到期后自动永久清理。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    return [
      tile(
        Column(
          key: const ValueKey('trash_summary_tile'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt('共 ${trash.length} 项待清理记录', 15, weight: 7, color: blue),
            const SizedBox(height: 4),
            txt(
              '记录自删除起保留 $trashRetentionDays 天，期间可一键恢复；到期或手动彻底删除后将不可恢复。',
              13,
              color: muted,
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: const ValueKey('trash_clear_btn'),
              child: action(
                '清空回收站',
                openTrashClearSheet,
                danger: true,
                enabled: !busy,
              ),
            ),
          ],
        ),
      ),
      for (final item in trash) _trashItemTile(item),
    ];
  }

  Widget _trashItemTile(Task item) {
    final title = item.name.trim().isEmpty ? '未命名事项' : item.name.trim();
    final kindLabel = item.inbox && !item.active
        ? '通知'
        : item.inbox && item.active
        ? '待办 · 通知'
        : '待办';
    final kindColor = item.inbox && !item.active ? amber : blue;
    final atMs = item.data['at'] is num ? (item.data['at'] as num).toInt() : 0;
    final deletedLabel = item.deletedAt > 0
        ? formatDateTimeShort(item.deletedAt, now: now)
        : '时间未知';
    final expiryText = trashExpiryLabel(item.deletedAt, now: now);
    final expiringSoon = isTrashExpiringSoon(item.deletedAt, now: now);

    return tile(
      Column(
        key: ValueKey('trash_item_${item.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: txt(title, 15, weight: 7)),
              const SizedBox(width: 8),
              badge(kindLabel, kindColor),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if ((item.data['tag'] ?? '').toString().trim().isNotEmpty)
                tag(item),
              if (atMs > 0)
                txt(
                  '原时间 ${formatDateTimeShort(atMs, now: now)}',
                  12,
                  color: muted,
                ),
              if (item.group.isNotEmpty && item.group != '手动添加')
                txt(item.group, 12, color: muted),
              if (item.images.isNotEmpty)
                txt('${item.images.length} 张附图', 12, color: muted),
            ],
          ),
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.note.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: subtleFill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                txt('删除于 $deletedLabel', 12, color: muted),
                const SizedBox(height: 2),
                txt(
                  '自动清理：$expiryText',
                  12,
                  color: expiringSoon ? coral : muted,
                  weight: expiringSoon ? 6 : 5,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey('trash_restore_${item.id}'),
                  child: action(
                    '恢复',
                    () => restoreTrashItem(item),
                    enabled: !busy,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey('trash_purge_${item.id}'),
                  child: action(
                    '彻底删除',
                    () => openTrashPurgeSheet(item),
                    danger: true,
                    enabled: !busy,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void openTrashPurgeSheet(Task t) {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => trashPurgeSheet(sheetCtx, t),
    );
  }

  Widget trashPurgeSheet(BuildContext sheetCtx, Task t) =>
      ValueListenableBuilder<int>(
        valueListenable: uiRev,
        builder: (ctx, _, _) {
          final title = t.name.trim().isEmpty ? '未命名事项' : t.name.trim();
          return DefaultTextStyle(
            style: TextStyle(color: ink, fontSize: 15),
            child: SingleChildScrollView(
              key: const ValueKey('trash_purge_confirm_sheet'),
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
                      Expanded(child: txt('确认彻底删除', 18, weight: 7)),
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
                    '将永久删除「$title」'
                    '${t.images.isNotEmpty ? "及 ${t.images.length} 张本地附图" : ""}'
                    '。此操作无法撤销。',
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
                        child: KeyedSubtree(
                          key: const ValueKey('trash_purge_confirm_btn'),
                          child: action(
                            '确认彻底删除',
                            () {
                              if (busy) return;
                              Navigator.of(sheetCtx).maybePop();
                              purgeTrashItem(t);
                            },
                            danger: true,
                            enabled: !busy,
                          ),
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

  void openTrashClearSheet() {
    if (!mounted || busy || trash.isEmpty) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => trashClearSheet(sheetCtx),
    );
  }

  Widget trashClearSheet(BuildContext sheetCtx) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final count = trash.length;
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 15),
        child: SingleChildScrollView(
          key: const ValueKey('trash_clear_confirm_sheet'),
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
                  Expanded(child: txt('确认清空回收站', 18, weight: 7)),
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
                '将永久删除回收站中的全部 $count 项记录及未被其他记录使用的附图。此操作无法撤销。',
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
                    child: KeyedSubtree(
                      key: const ValueKey('trash_clear_confirm_btn'),
                      child: action(
                        '确认清空',
                        () {
                          if (busy || count == 0) return;
                          Navigator.of(sheetCtx).maybePop();
                          clearTrash();
                        },
                        danger: true,
                        enabled: !busy && count > 0,
                      ),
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

  List<Widget> buildBackupSecondaryBody(BuildContext ctx) {
    final preview = importPreview;
    final totalCount = preview?['total'] is num
        ? (preview!['total'] as num).toInt()
        : 0;
    final importedCount = preview?['imported'] is num
        ? (preview!['imported'] as num).toInt()
        : 0;
    final skippedCount = preview?['skipped'] is num
        ? (preview!['skipped'] as num).toInt()
        : 0;
    final invalidCount = preview?['invalid'] is num
        ? (preview!['invalid'] as num).toInt()
        : 0;

    return [
      tile(
        Column(
          key: const ValueKey('backup_export_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt('导出本地备份', 15, weight: 7, color: blue),
            const SizedBox(height: 6),
            txt('在系统文件选择器中指定位置。备份为明文 JSON，选择云盘时文件会保存到云端。', 13, color: muted),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: subtleFill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  txt('包含：待办事项、通知收件箱、学期与课程表、任务元数据', 12, color: ink),
                  const SizedBox(height: 3),
                  txt('不包含：本地附图、应用设置和配置密钥、回收站内容', 12, color: muted),
                ],
              ),
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: const ValueKey('backup_export_btn'),
              child: action(
                '导出备份 (.json)',
                openExportBackupConfirmSheet,
                primary: true,
                enabled: !busy,
              ),
            ),
          ],
        ),
      ),
      tile(
        Column(
          key: const ValueKey('backup_import_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt('从备份恢复 / 导入', 15, weight: 7, color: blue),
            const SizedBox(height: 6),
            txt(
              '支持导入本应用导出的 JSON 备份或旧版 .json / .db 备份。导入时仅新增记录，重复项自动跳过，不覆盖现有数据。',
              13,
              color: muted,
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: const ValueKey('backup_pick_file_btn'),
              child: action(
                '选择备份文件 (.json / .db)',
                pickImportFile,
                enabled: !busy,
              ),
            ),
            const SizedBox(height: 14),
            field(
              'importJson',
              '或粘贴备份 JSON 数据',
              lines: 6,
              readOnly: busy,
              onChanged: (_) {
                if (importPreview != null)
                  refresh(() {
                    importPreview = null;
                    importPayload = '';
                    importSourceLabel = '';
                  });
              },
              hint: '粘贴备份文件或旧版 items / todos / notices 结构的 JSON',
            ),
            KeyedSubtree(
              key: const ValueKey('backup_preview_btn'),
              child: action(
                '解析并预览',
                previewPastedImport,
                primary: preview == null,
                enabled: !busy,
              ),
            ),
          ],
        ),
      ),
      if (preview != null)
        tile(
          Column(
            key: const ValueKey('backup_preview_tile'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt(
                '${importSourceLabel.isEmpty ? "备份预览" : importSourceLabel}  ·  ${preview["format"] ?? ""}',
                14,
                weight: 7,
                color: blue,
              ),
              const SizedBox(height: 6),
              txt(
                '共识别 $totalCount 条：将新增 $importedCount 条，跳过重复 $skippedCount 条'
                '${invalidCount > 0 ? "，忽略无效 $invalidCount 条" : ""}',
                14,
              ),
              const SizedBox(height: 4),
              if (preview['termsAdded'] != null)
                txt('其中新增 ${preview['termsAdded']} 个学期，含各自课表。同一学期按编号跳过。', 13, color: blue),
              txt('重复记录将自动跳过，不会覆盖本机现有待办与通知。', 12, color: muted),
              if (preview['samples'] is List &&
                  (preview['samples'] as List).isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final s in (preview['samples'] as List))
                  if (s is Map)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: txt(
                        '• ${s["name"] ?? ""}  [${s["tag"] ?? "事务通知"}]',
                        13,
                        color: muted,
                      ),
                    ),
              ],
              const SizedBox(height: 12),
              if (importedCount > 0)
                KeyedSubtree(
                  key: const ValueKey('backup_import_open_confirm_btn'),
                  child: action(
                    '导入备份 ($importedCount 条)',
                    openImportConfirmSheet,
                    primary: true,
                    enabled: !busy,
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: subtleFill,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: txt(
                    totalCount == 0
                        ? '未识别到可导入的待办或通知记录。'
                        : '所有识别记录均已存在（跳过重复 $skippedCount 条，不覆盖现有数据），无需重复导入。',
                    13,
                    color: muted,
                  ),
                ),
            ],
          ),
        ),
    ];
  }

  void openExportBackupConfirmSheet() {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => exportBackupConfirmSheet(sheetCtx),
    );
  }

  Widget exportBackupConfirmSheet(BuildContext sheetCtx) =>
      ValueListenableBuilder<int>(
        valueListenable: uiRev,
        builder: (ctx, _, _) => DefaultTextStyle(
          style: TextStyle(color: ink, fontSize: 15),
          child: SingleChildScrollView(
            key: const ValueKey('backup_export_confirm_sheet'),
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
                    Expanded(child: txt('导出明文备份前请确认', 18, weight: 7)),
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
                feedbackBanner(
                  '隐私提示：导出文件为未加密的明文 JSON，请保存在可信的本机位置，避免随意转发或上传至公共云盘。',
                  accent: amber,
                  bannerKey: const ValueKey('backup_export_privacy_warning'),
                ),
                const SizedBox(height: 12),
                txt(
                  '• 保存位置：由你选择，建议保存在本机\n'
                  '• 导出内容：待办事项、通知收件箱、学期与课程表及任务元数据\n'
                  '• 不含内容：本地附图、应用设置和配置密钥、回收站记录',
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
                      child: KeyedSubtree(
                        key: const ValueKey('backup_export_confirm_btn'),
                        child: action(
                          '继续导出',
                          () {
                            if (busy) return;
                            Navigator.of(sheetCtx).maybePop();
                            exportBackup();
                          },
                          primary: true,
                          enabled: !busy,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  void openImportConfirmSheet() {
    if (!mounted || busy || importPreview == null || importPayload.isEmpty) {
      return;
    }
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => importConfirmSheet(sheetCtx),
    );
  }

  Widget importConfirmSheet(
    BuildContext sheetCtx,
  ) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final preview = importPreview;
      final importedCount = preview?['imported'] is num
          ? (preview!['imported'] as num).toInt()
          : 0;
      final skippedCount = preview?['skipped'] is num
          ? (preview!['skipped'] as num).toInt()
          : 0;
      final invalidCount = preview?['invalid'] is num
          ? (preview!['invalid'] as num).toInt()
          : 0;
      final canConfirm =
          !busy &&
          preview != null &&
          importPayload.isNotEmpty &&
          importedCount > 0;
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 15),
        child: SingleChildScrollView(
          key: const ValueKey('backup_import_confirm_sheet'),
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
                  Expanded(child: txt('确认导入备份', 18, weight: 7)),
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
                '来源：${importSourceLabel.isEmpty ? "备份数据" : importSourceLabel}'
                '${(preview?["format"] ?? "").toString().isNotEmpty ? "（${preview!["format"]}）" : ""}',
                13,
                color: muted,
              ),
              const SizedBox(height: 8),
              txt(
                '将新增 $importedCount 条记录，跳过重复 $skippedCount 条'
                '${invalidCount > 0 ? "，忽略无效 $invalidCount 条" : ""}。',
                14,
                weight: 6,
              ),
              const SizedBox(height: 10),
              feedbackBanner(
                '导入采用增量合并：重复记录将直接跳过，不会覆盖或删除你本机现有的待办、通知与设置。',
                accent: blue,
                bannerKey: const ValueKey('backup_import_no_overwrite_note'),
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
                    child: KeyedSubtree(
                      key: const ValueKey('backup_import_confirm_btn'),
                      child: action(
                        '确认导入',
                        () {
                          if (!canConfirm) return;
                          Navigator.of(sheetCtx).maybePop();
                          confirmImport();
                        },
                        primary: true,
                        enabled: canConfirm,
                      ),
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
}

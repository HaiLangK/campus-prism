part of 'main.dart';

extension ArchiveState on Task {
  bool get archived => data['archived'] == true;
}

final RegExp _batchProvenanceHeaderRe = RegExp(
  r'^\s*【来源\s*(\d+)(?:[｜|]([^】]*))?】\s*$',
);

class BatchNoticeSource {
  final int index;
  final String taskId;
  final String group;
  final String sender;
  final int received;
  final String body;
  const BatchNoticeSource({
    required this.index,
    required this.taskId,
    required this.group,
    required this.sender,
    required this.received,
    required this.body,
  });

  String get provenanceLabel => [
    if (group.isNotEmpty) group,
    if (sender.isNotEmpty) sender,
    if (received > 0) formatDateTimeShort(received),
  ].join(' · ');

  String get headerLine {
    final label = provenanceLabel;
    return label.isEmpty ? '【来源 $index】' : '【来源 $index｜$label】';
  }
}

class BatchNoticeDraft {
  final List<BatchNoticeSource> sources;
  final String combinedText;
  const BatchNoticeDraft({required this.sources, required this.combinedText});
}

class BatchTextSegment {
  final String text;
  final List<String> provenances;
  final List<int> sourceIndices;
  const BatchTextSegment({
    required this.text,
    required this.provenances,
    required this.sourceIndices,
  });

  String get provenanceSummary => provenances.join('；');
}

class LocalPreviewItem {
  final String previewId;
  final Data draft;
  final String provenance;
  final String evidence;
  final bool fromSteps;
  final bool quietOrChitchat;
  const LocalPreviewItem({
    required this.previewId,
    required this.draft,
    required this.provenance,
    required this.evidence,
    required this.fromSteps,
    required this.quietOrChitchat,
  });
}

String formatPreviewStepTime(Data j) {
  final at = j['at'];
  if (at is! int || at <= 0) return '时间待定';
  final dt = DateTime.fromMillisecondsSinceEpoch(at);
  return '${ymd(dt)} ${j['timed'] == true ? hm(dt) : (j['period'] ?? '全天')}';
}

BatchNoticeDraft buildBatchNoticeDraft(
  Iterable<Task> selected, {
  Iterable<String> selectionOrder = const [],
}) {
  final rankById = <String, int>{};
  var rank = 0;
  for (final id in selectionOrder) {
    rankById.putIfAbsent(id, () => rank++);
  }

  final entries =
      <
        ({
          String taskId,
          String group,
          String sender,
          int received,
          String body,
          int taskRank,
          int partIndex,
        })
      >[];

  var fallbackRank = rank;
  for (final t in selected) {
    final tRank = rankById[t.id] ?? fallbackRank++;
    final parts = t.parts;
    var addedForTask = false;
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      final rawBody = (p['body'] ?? '').toString().trim();
      final body = rawBody.isNotEmpty
          ? rawBody
          : (t.raw.trim().isNotEmpty ? t.raw.trim() : t.name.trim());
      if (body.isEmpty) continue;
      final pSender = (p['sender'] ?? '').toString().trim();
      final pReceived = p['received'] is int ? p['received'] as int : 0;
      entries.add((
        taskId: t.id,
        group: t.group.trim(),
        sender: pSender.isNotEmpty ? pSender : t.author.trim(),
        received: pReceived > 0 ? pReceived : t.received,
        body: body,
        taskRank: tRank,
        partIndex: i,
      ));
      addedForTask = true;
    }
    if (!addedForTask) {
      final fallbackBody = t.raw.trim().isNotEmpty
          ? t.raw.trim()
          : t.name.trim();
      if (fallbackBody.isNotEmpty) {
        entries.add((
          taskId: t.id,
          group: t.group.trim(),
          sender: t.author.trim(),
          received: t.received,
          body: fallbackBody,
          taskRank: tRank,
          partIndex: 0,
        ));
      }
    }
  }

  entries.sort((a, b) {
    if (a.received > 0 && b.received > 0) {
      final cmp = a.received.compareTo(b.received);
      if (cmp != 0) return cmp;
    }
    final rCmp = a.taskRank.compareTo(b.taskRank);
    if (rCmp != 0) return rCmp;
    return a.partIndex.compareTo(b.partIndex);
  });

  final sources = <BatchNoticeSource>[];
  final blocks = <String>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final src = BatchNoticeSource(
      index: i + 1,
      taskId: e.taskId,
      group: e.group,
      sender: e.sender,
      received: e.received,
      body: e.body,
    );
    sources.add(src);
    blocks.add('${src.headerLine}\n${src.body}');
  }

  return BatchNoticeDraft(sources: sources, combinedText: blocks.join('\n\n'));
}

List<BatchTextSegment> extractProvenanceSections(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final sections = <BatchTextSegment>[];
  var currentProv = '';
  int? currentIdx;
  final buf = <String>[];

  void flush() {
    final text = buf.join('\n').trim();
    buf.clear();
    if (text.isEmpty) return;
    sections.add(
      BatchTextSegment(
        text: text,
        provenances: [if (currentProv.isNotEmpty) currentProv],
        sourceIndices: [if (currentIdx != null) currentIdx],
      ),
    );
  }

  for (final line in lines) {
    final m = _batchProvenanceHeaderRe.firstMatch(line);
    if (m != null) {
      flush();
      currentIdx = int.tryParse(m.group(1) ?? '');
      final detail = (m.group(2) ?? '').trim();
      currentProv = detail.isNotEmpty
          ? '来源 ${m.group(1)}｜$detail'
          : '来源 ${m.group(1)}';
      continue;
    }
    buf.add(line);
  }
  flush();
  return sections;
}

List<BatchTextSegment> splitBatchEditableText(
  String raw, {
  String mode = 'auto',
}) {
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');

  if (mode == 'line') {
    final out = <BatchTextSegment>[];
    var currentProv = '';
    int? currentIdx;
    for (final line in lines) {
      final m = _batchProvenanceHeaderRe.firstMatch(line);
      if (m != null) {
        currentIdx = int.tryParse(m.group(1) ?? '');
        final detail = (m.group(2) ?? '').trim();
        currentProv = detail.isNotEmpty
            ? '来源 ${m.group(1)}｜$detail'
            : '来源 ${m.group(1)}';
        continue;
      }
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      out.add(
        BatchTextSegment(
          text: trimmed,
          provenances: [if (currentProv.isNotEmpty) currentProv],
          sourceIndices: [if (currentIdx != null) currentIdx],
        ),
      );
    }
    return out;
  }

  if (mode == 'paragraph') {
    final out = <BatchTextSegment>[];
    var currentProv = '';
    int? currentIdx;
    final buf = <String>[];
    final provs = <String>[];
    final indices = <int>[];

    void addProv(String p, int? idx) {
      if (p.isNotEmpty && !provs.contains(p)) provs.add(p);
      if (idx != null && !indices.contains(idx)) indices.add(idx);
    }

    void flush() {
      final text = buf.join('\n').trim();
      buf.clear();
      if (text.isNotEmpty) {
        out.add(
          BatchTextSegment(
            text: text,
            provenances: List<String>.from(provs),
            sourceIndices: List<int>.from(indices),
          ),
        );
      }
      provs.clear();
      indices.clear();
    }

    for (final line in lines) {
      final m = _batchProvenanceHeaderRe.firstMatch(line);
      if (m != null) {
        currentIdx = int.tryParse(m.group(1) ?? '');
        final detail = (m.group(2) ?? '').trim();
        currentProv = detail.isNotEmpty
            ? '来源 ${m.group(1)}｜$detail'
            : '来源 ${m.group(1)}';
        if (buf.isNotEmpty) addProv(currentProv, currentIdx);
        continue;
      }
      if (line.trim().isEmpty) {
        flush();
        continue;
      }
      addProv(currentProv, currentIdx);
      buf.add(line);
    }
    flush();
    return out;
  }

  // 'auto': strip provenance headers while preserving newlines/blank lines
  // so native Store.parse can merge context or split multi-tasks into `steps`.
  final buf = <String>[];
  final provs = <String>[];
  final indices = <int>[];
  var blankRun = 0;
  for (final line in lines) {
    final m = _batchProvenanceHeaderRe.firstMatch(line);
    if (m != null) {
      final idx = int.tryParse(m.group(1) ?? '');
      final detail = (m.group(2) ?? '').trim();
      final p = detail.isNotEmpty
          ? '来源 ${m.group(1)}｜$detail'
          : '来源 ${m.group(1)}';
      if (!provs.contains(p)) provs.add(p);
      if (idx != null && !indices.contains(idx)) indices.add(idx);
      continue;
    }
    if (line.trim().isEmpty) {
      if (buf.isEmpty) continue;
      blankRun++;
      if (blankRun <= 1) buf.add('');
      continue;
    }
    blankRun = 0;
    buf.add(line);
  }
  final cleaned = buf.join('\n').trim();
  if (cleaned.isEmpty) return const [];
  return [
    BatchTextSegment(text: cleaned, provenances: provs, sourceIndices: indices),
  ];
}

List<LocalPreviewItem> expandParsedPreviewItems(
  Data parsed, {
  required BatchTextSegment segment,
  required List<BatchTextSegment> provenanceSections,
  required List<BatchNoticeSource> batchSources,
  required int startIndex,
  required bool isBatchReview,
  required String fullEditableRaw,
}) {
  final sourceByIndex = {for (final s in batchSources) s.index: s};
  final distinctGroups = [
    for (final s in batchSources)
      if (s.group.isNotEmpty) s.group,
  ].toSet().toList();

  ({String provenance, String group, String sender}) resolveOrigin(
    String snippet,
  ) {
    final matchedProvs = <String>[];
    final matchedIndices = <int>[];
    final probe = snippet.trim();
    if (probe.length >= 2 && provenanceSections.isNotEmpty) {
      for (final sec in provenanceSections) {
        if (sec.text.contains(probe) ||
            (sec.text.length >= 4 && probe.contains(sec.text))) {
          for (final p in sec.provenances) {
            if (!matchedProvs.contains(p)) matchedProvs.add(p);
          }
          for (final i in sec.sourceIndices) {
            if (!matchedIndices.contains(i)) matchedIndices.add(i);
          }
        }
      }
    }
    final provs = matchedProvs.isNotEmpty ? matchedProvs : segment.provenances;
    final indices = matchedIndices.isNotEmpty
        ? matchedIndices
        : segment.sourceIndices;

    String group;
    String sender = '';
    if (indices.length == 1 && sourceByIndex.containsKey(indices.first)) {
      final src = sourceByIndex[indices.first]!;
      group = src.group.isNotEmpty ? src.group : '手动导入';
      sender = src.sender;
    } else if (distinctGroups.length == 1) {
      group = distinctGroups.first;
    } else if (distinctGroups.length > 1) {
      group = '${distinctGroups.first} 等 ${distinctGroups.length} 群';
    } else {
      final parsedGroup = (parsed['group'] ?? '').toString().trim();
      group = parsedGroup.isNotEmpty ? parsedGroup : '手动导入';
    }

    final provenance = provs.isNotEmpty
        ? provs.join('；')
        : (batchSources.isNotEmpty
              ? '来自 ${batchSources.length} 条通知 · $group'
              : '');
    return (provenance: provenance, group: group, sender: sender);
  }

  final rawSteps = (parsed['steps'] as List? ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  final out = <LocalPreviewItem>[];
  if (rawSteps.isNotEmpty) {
    for (var i = 0; i < rawSteps.length; i++) {
      final s = rawSteps[i];
      final stepRaw = (s['raw'] ?? '').toString().trim();
      final stepName = (s['name'] ?? '').toString().trim();
      final origin = resolveOrigin(stepRaw.isNotEmpty ? stepRaw : stepName);
      final rawRecord = [
        if (origin.provenance.isNotEmpty) '【${origin.provenance}】',
        stepRaw.isNotEmpty ? stepRaw : segment.text,
      ].join('\n');
      final stepDraft = <String, dynamic>{
        'name': stepName.isNotEmpty
            ? stepName
            : (stepRaw.isNotEmpty ? stepRaw.split('\n').first.trim() : '未命名待办'),
        'at': s['at'] is int ? s['at'] : parsed['at'],
        'timed': s['timed'] == true,
        if (s['period'] != null) 'period': s['period'],
        'place': (s['place'] ?? parsed['place'] ?? '').toString(),
        'timeKind': (s['timeKind'] ?? 'unknown').toString(),
        'tag': (s['tag'] ?? parsed['tag'] ?? tags.first).toString(),
        'registration': (s['registration'] ?? parsed['registration'] ?? '')
            .toString(),
        'note': (s['note'] ?? '').toString(),
        if (s['confidence'] is num)
          'confidence': (s['confidence'] as num).round(),
        if (s['needsConfirm'] == true) 'needsConfirm': true,
        if ((s['confirmReason'] ?? '').toString().trim().isNotEmpty)
          'confirmReason': s['confirmReason'],
        if (s['deadlineAt'] is int) 'deadlineAt': s['deadlineAt'],
        if (s['eventAt'] is int) 'eventAt': s['eventAt'],
        if (s['endAt'] is int) 'endAt': s['endAt'],
        'group': origin.group,
        if (origin.sender.isNotEmpty) 'sender': origin.sender,
        'source': isBatchReview
            ? '合并拆分提炼'
            : ((parsed['source'] ?? '').toString().trim().isNotEmpty
                  ? parsed['source']
                  : '本地提炼'),
        'inbox': !isBatchReview,
        'raw': rawRecord,
      };
      out.add(
        LocalPreviewItem(
          previewId: 'step_${startIndex + i}',
          draft: stepDraft,
          provenance: origin.provenance,
          evidence: stepRaw.isNotEmpty ? stepRaw : segment.text,
          fromSteps: true,
          quietOrChitchat: s['quiet'] == true || s['isChitchat'] == true,
        ),
      );
    }
    return out;
  }

  final parsedRaw = (parsed['raw'] ?? '').toString().trim();
  final evidence = segment.text.isNotEmpty ? segment.text : parsedRaw;
  final origin = resolveOrigin(evidence);
  final rawRecord = isBatchReview
      ? (origin.provenance.isNotEmpty
            ? '【${origin.provenance}】\n$evidence'
            : (fullEditableRaw.trim().isNotEmpty ? fullEditableRaw : evidence))
      : (parsedRaw.isNotEmpty ? parsedRaw : fullEditableRaw);
  final singleName = (parsed['name'] ?? '').toString().trim();
  final singleDraft =
      <String, dynamic>{
          ...parsed,
          'name': singleName.isNotEmpty
              ? singleName
              : (evidence.isNotEmpty
                    ? evidence.split('\n').first.trim()
                    : '未命名待办'),
          'group': origin.group,
          if (origin.sender.isNotEmpty) 'sender': origin.sender,
          'source': isBatchReview
              ? '合并拆分提炼'
              : ((parsed['source'] ?? '').toString().trim().isNotEmpty
                    ? parsed['source']
                    : '本地提炼'),
          'inbox': !isBatchReview,
          'raw': rawRecord,
        }
        ..remove('id')
        ..remove('steps');

  final quietOrChitchat =
      parsed['quiet'] == true || parsed['isChitchat'] == true;
  out.add(
    LocalPreviewItem(
      previewId: 'item_$startIndex',
      draft: singleDraft,
      provenance: origin.provenance,
      evidence: evidence,
      fromSteps: false,
      quietOrChitchat: quietOrChitchat,
    ),
  );
  return out;
}

extension Management on _Home {
  void openBatchExtract(List<Task> chosen) {
    if (busy || chosen.isEmpty) return;
    final draft = buildBatchNoticeDraft(chosen, selectionOrder: selectedIds);
    if (draft.combinedText.trim().isEmpty) {
      refresh(() => _bindFeedback(nextError: '所选通知没有可提炼的正文'));
      return;
    }
    refresh(() {
      selectedIds.clear();
      revealedId = null;
      pasteSources = draft.sources;
      pasteInitialRaw = draft.combinedText;
      pasteSplitMode = 'auto';
      pastePreviewItems = const [];
      pasteSelectedIds.clear();
      pastePreviewStale = false;
    });
    showForm('paste', {'raw': draft.combinedText}, preservePasteReview: true);
  }

  void resetBatchRawText() {
    if (busy || pasteInitialRaw.isEmpty) return;
    fields['raw']!.text = pasteInitialRaw;
    refresh(() {
      pastePreviewItems = const [];
      pasteSelectedIds.clear();
      pastePreviewStale = false;
      error = '';
      notice = '';
    });
  }

  void togglePastePreviewItem(String previewId) {
    if (busy) return;
    refresh(() {
      if (!pasteSelectedIds.add(previewId)) {
        pasteSelectedIds.remove(previewId);
      }
    });
  }

  void toggleAllPastePreviewItems() {
    if (busy || pastePreviewItems.isEmpty) return;
    final allSelected = pasteSelectedIds.length == pastePreviewItems.length;
    refresh(() {
      pasteSelectedIds.clear();
      if (!allSelected) {
        pasteSelectedIds.addAll(pastePreviewItems.map((e) => e.previewId));
      }
    });
  }

  void editPastePreviewItem(LocalPreviewItem item) {
    if (busy) return;
    final copy = Data.from(item.draft)
      ..remove('id')
      ..remove('steps')
      ..remove('proposal')
      ..remove('aiSteps');
    final hint = copy['needsConfirm'] == true
        ? (copy['confirmReason'] ?? '解析置信度较低，请核对时间与详情').toString()
        : '';
    edit(copy, banner: hint);
  }

  void saveSelectedPastePreview() => run(() async {
    if (pastePreviewStale) throw const FormatException('请重新提炼后再保存');
    final payloads = <Data>[];
    final chosen = pastePreviewItems
        .where((e) => pasteSelectedIds.contains(e.previewId))
        .toList();
    if (chosen.isEmpty) {
      throw const FormatException('请先勾选至少 1 项待办');
    }
    final baseMicros = now.microsecondsSinceEpoch;
    int? firstAt;
    for (var i = 0; i < chosen.length; i++) {
      final d = chosen[i].draft;
      final atMs = d['at'] is int && (d['at'] as int) > 0
          ? d['at'] as int
          : date(0).millisecondsSinceEpoch;
      firstAt ??= atMs;
      final name = (d['name'] ?? '').toString().trim();
      final payload =
          <String, dynamic>{
              ...d,
              'id': '${baseMicros}_$i',
              'name': name.isNotEmpty ? name : '未命名待办',
              'place': (d['place'] ?? '').toString(),
              'note': (d['note'] ?? '').toString(),
              'registration': (d['registration'] ?? '').toString(),
              'at': atMs,
              'timed':
                  d['timed'] == true && d['at'] is int && (d['at'] as int) > 0,
              'created': now.millisecondsSinceEpoch,
              'active': true,
              'userConfirmed': true,
              'needsConfirm': false,
              'confirmReason': '',
              'isChitchat': false,
            }
            ..remove('steps')
            ..remove('proposal')
            ..remove('aiSteps')
            ..remove('date')
            ..remove('time');
      payloads.add(payload);
    }
    await sync('savePreview', {'items': payloads});
    popToRoot();
    switchPage(0);
    final jumpDt = firstAt != null
        ? DateTime.fromMillisecondsSinceEpoch(firstAt)
        : now;
    refresh(() {
      todoView = 0;
      _closeSearch();
      day = difference(jumpDt, now);
      hide = false;
      _bindFeedback(nextNotice: '已加入 ${chosen.length} 项待办');
    });
  });

  void bulk(String op, Iterable<String> ids) => run(() async {
    final snapshot = ids.toList();
    undoTimer?.cancel();
    refresh(() {
      undoPrevious = null;
      revealedId = null;
    });
    await sync('bulk', {'ids': snapshot, 'op': op});
    PrismFeedback.mediumImpact();
    refresh(() => selectedIds.clear());
  });

  Widget managedRow(Task t, List<Task> visible, bool inbox) {
    final selecting = selectedIds.isNotEmpty;
    final chosen = selectedIds.contains(t.id);
    final open = revealedId == t.id && !selecting;
    void choose() {
      if (busy) return;
      if (!selecting) {
        searchFocus.unfocus();
        PrismFeedback.selectionClick();
        selectionScope = visible.map((v) => v.id).toSet();
      }
      refresh(() {
        revealedId = null;
        selectionScope.add(t.id);
        if (!selectedIds.add(t.id)) selectedIds.remove(t.id);
      });
    }

    final command = inbox ? (t.archived ? '移回' : '归档') : (t.done ? '恢复' : '完成');
    final op = inbox
        ? (t.archived ? 'unarchive' : 'archive')
        : (t.done ? 'restore' : 'complete');
    final body = row(t, notice: inbox, showDate: todoView != 0);
    if (selecting) {
      return Semantics(
        selected: chosen,
        button: true,
        child: tap(
          choose,
          AnimatedContainer(
            duration: motionTime(context, 170),
            padding: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: chosen ? blue.withValues(alpha: .075) : base,
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    chosen
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: chosen ? blue : muted,
                    size: 22,
                  ),
                ),
                Expanded(child: IgnorePointer(child: body)),
              ],
            ),
          ),
        ),
      );
    }
    return _SlideRow(
      open: open,
      wide: !inbox && !t.done,
      onOpen: (v) => refresh(() => revealedId = v ? t.id : null),
      actions: () => Row(
        children: [
          Expanded(
            child: action(command, () => bulk(op, [t.id]), primary: true),
          ),
          const SizedBox(width: 6),
          if (!inbox && !t.done) ...[
            Expanded(child: action('延期', () => postpone(t))),
            const SizedBox(width: 6),
          ],
          Expanded(child: action('多选', choose)),
        ],
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: choose,
        onTap: open ? () => refresh(() => revealedId = null) : null,
        child: IgnorePointer(
          ignoring: open,
          child: ColoredBox(color: base, child: body),
        ),
      ),
    );
  }

  Widget managementBar() {
    final inbox = page == 1;
    final all = selectedIds.length == selectionScope.length;
    final chosen = tasks.where((v) => selectedIds.contains(v.id)).toList();
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: pane(
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  tap(
                    () => refresh(() => selectedIds.clear()),
                    Padding(
                      padding: const EdgeInsets.all(9),
                      child: txt('取消', 14, color: muted),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: txt('已选 ${selectedIds.length} 项', 15, weight: 7),
                    ),
                  ),
                  tap(
                    () => refresh(() {
                      if (all) {
                        selectedIds.clear();
                      } else {
                        selectedIds.addAll(selectionScope);
                      }
                    }),
                    Padding(
                      padding: const EdgeInsets.all(9),
                      child: txt(all ? '清空' : '全选', 14, color: blue, weight: 6),
                    ),
                  ),
                ],
              ),
              if (inbox)
                Row(
                  children: [
                    Expanded(
                      child: action(
                        showArchive ? '移回通知箱' : '归档所选',
                        () => bulk(
                          showArchive ? 'unarchive' : 'archive',
                          selectedIds,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: action(
                        chosen.length > 1 ? '合并拆分提炼' : '拆分提炼',
                        () => openBatchExtract(chosen),
                        primary: true,
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    if (chosen.any((v) => v.done))
                      Expanded(
                        child: action('恢复', () => bulk('restore', selectedIds)),
                      ),
                    if (chosen.any((v) => v.done) && chosen.any((v) => !v.done))
                      const SizedBox(width: 8),
                    if (chosen.any((v) => !v.done))
                      Expanded(
                        child: action(
                          '标为完成',
                          () => bulk('complete', selectedIds),
                          primary: true,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        radius: 25,
      ),
    );
  }
}

// Right drags on closed rows belong to the tab pager.
class _LeftDrag extends HorizontalDragGestureRecognizer {
  bool open = false;
  double dx = 0;
  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerDownEvent) dx = 0;
    if (event is PointerMoveEvent) {
      dx += event.delta.dx;
      if (!open && dx > 5) {
        resolve(GestureDisposition.rejected);
        return;
      }
    }
    super.handleEvent(event);
  }
}

class _SlideRow extends StatefulWidget {
  final bool open, wide;
  final ValueChanged<bool> onOpen;
  final Widget child;
  final Widget Function() actions;
  const _SlideRow({
    required this.open,
    required this.wide,
    required this.onOpen,
    required this.child,
    required this.actions,
  });
  @override
  State<_SlideRow> createState() => _SlideState();
}

class _SlideState extends State<_SlideRow> {
  double get extent => widget.wide ? 224.0 : 164.0;
  double? drag;
  @override
  Widget build(BuildContext context) {
    final x = drag ?? (widget.open ? extent : 0);
    void end(double speed) {
      final reveal = speed.abs() > 340 ? speed < 0 : (drag ?? 0) > extent * .36;
      setState(() => drag = null);
      if (reveal && !widget.open) PrismFeedback.selectionClick();
      widget.onOpen(reveal);
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _LeftDrag: GestureRecognizerFactoryWithHandlers<_LeftDrag>(
          () => _LeftDrag(),
          (g) {
            g.open = widget.open;
            g.gestureSettings = const DeviceGestureSettings(touchSlop: 5);
            g.onStart = (_) => setState(() => drag = widget.open ? extent : 0);
            g.onUpdate = (e) => setState(
              () => drag = ((drag ?? 0) - e.delta.dx).clamp(0.0, extent),
            );
            g.onCancel = () {
              if (mounted) setState(() => drag = null);
            };
            g.onEnd = (d) => end(d.primaryVelocity ?? 0);
          },
        ),
      },
      child: ClipRect(
        child: Stack(
          alignment: Alignment.centerRight,
          children: [
            if (x > 0)
              Positioned(
                right: 0,
                width: extent - 6,
                child: ExcludeSemantics(
                  excluding: !widget.open,
                  child: widget.actions(),
                ),
              ),
            AnimatedContainer(
              duration: drag == null ? motionTime(context, 195) : Duration.zero,
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(-x, 0, 0),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

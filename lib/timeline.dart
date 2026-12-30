part of 'main.dart';

void reconcileForwards(List<Task> items) {
  if (!items.any((t) => t.data['forwardOf'] != null)) return;
  final byId = {for (final t in items) t.id: t};
  for (final t in items) {
    final source = byId[t.data['forwardOf']];
    t.hasForwardSource =
        source != null &&
        source.inbox &&
        !source.archived &&
        source.id != t.id &&
        source.rev == t.data['forwardRev'] &&
        source.group != t.group &&
        source.data['quiet'] != true &&
        !t.joined &&
        t.data['arranged'] != true &&
        (t.data['forwardExact'] != true || t.raw.trim() == source.raw.trim());
  }
}

extension ThreadData on Task {
  bool get forwarded => hasForwardSource;
  bool get repeated => data['forwardExact'] == true && forwarded;
  int get received => (data['updated'] ?? data['created'] ?? 0) as int;
  String get rev => data['threadRev'] ?? '';
  String get author => data['sender'] ?? '';
  List<Data> get parts {
    final list = data['timeline'];
    if (list is List && list.isNotEmpty) return list.whereType<Data>().toList();
    return [
      {
        'sender': author,
        'body': raw.isEmpty ? name : raw,
        'received': data['created'] ?? 0,
        'legacy': true,
        'images': images,
      },
    ];
  }

  String get excerpt {
    final title = name.replaceAll(RegExp(r'[.…]+$'), '').trim();
    final content = raw.trim();
    if (content.isEmpty || title.contains(content)) return '';
    return content.startsWith(title)
        ? content.substring(title.length).trimLeft()
        : content;
  }
}

extension ThreadPanel on _Home {
  List<Widget> noticeSummary(Task t) {
    final count = t.parts.length;
    final ai = t.data['autoAi'];
    final priority = ai is Map ? ai['priority'] : null;
    final urgent = RegExp(r'【紧急】|紧急通知|务必于今日|今天截止|今晚截止').hasMatch(t.raw);
    final important =
        priority == 'high' || RegExp(r'【重要】|重要通知|请务必').hasMatch(t.raw);
    final extra = t.steps.isEmpty ? t.excerpt : '';
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              [t.group, if (t.author.isNotEmpty) t.author].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          if (t.data['resolved'] != null)
            badge('已更新', blue)
          else if (t.data['linked'] == true)
            badge(t.data['partial'] == true ? '部分加入' : '已关联', blue)
          else if (t.forwarded && !t.active)
            badge(t.repeated ? '重复转发' : '疑似转发', blue)
          else if (t.category == '结果公示')
            badge('结果公示', muted)
          else if (t.isChitchat)
            badge('闲聊', muted)
          else if (t.active)
            badge('已加入', blue)
          else
            badge(t.category == '通知' ? '待确认' : t.category, amber),
        ],
      ),
      const SizedBox(height: 5),
      Text(
        t.planTitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: ink,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      ),
      if (extra.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            extra,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 13, height: 1.45),
          ),
        ),
      const SizedBox(height: 7),
      Row(
        children: [
          if (count > 1) ...[
            Icon(Icons.forum_outlined, size: 14, color: blue),
            const SizedBox(width: 4),
            txt('$count 条', 12, color: blue, weight: 6),
            const SizedBox(width: 9),
          ],
          Expanded(
            child: Text(
              [
                if (t.steps.isNotEmpty) '${t.steps.length} 项任务',
                if (urgent) '紧急' else if (important) '重要',
                formatDateTimeShort(t.received),
                if (t.images.isNotEmpty) '${t.images.length} 图',
                if (!t.active &&
                    t.steps.isEmpty &&
                    t.data["proposal"] == null &&
                    t.needsConfirm &&
                    t.confirmReason.isNotEmpty)
                  t.confirmReason,
              ].where((v) => v.isNotEmpty).join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> timeline(Task t) {
    final rows = t.parts;
    final source = t.forwarded
        ? tasks.where((v) => v.id == t.data['forwardOf']).firstOrNull
        : null;
    return [
      if (source != null && !t.joined) ...[
        txt(
          t.repeated ? '与另一群的通知相同，已保留两份原文。' : '另一群有相似通知，加入前请核对时间和要求。',
          14,
          color: muted,
        ),
        action('查看来源 · ${source.group}', () {
          popToRoot();
          openDetail(source);
        }),
        const SizedBox(height: 14),
      ],
      Row(
        children: [
          Expanded(child: txt('消息时间线 · ${rows.length}', 15, weight: 6)),
          if (t.data['linked'] != true && t.data['resolved'] == null)
            tap(
              () {
                selection = null;
                candidateLimit = 15;
                pushSecondary('arrange');
              },
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 13,
                  horizontal: 5,
                ),
                child: txt('合并与拆分', 14, color: blue, weight: 6),
              ),
            ),
        ],
      ),
      if (t.inbox && !t.joined && t.data['resolved'] == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: action(
            '正文不全？粘贴完整通知',
            () => showForm('paste', {
              'raw': t.raw,
            }, banner: '请用群聊全文替换预览，再提炼为新待办。原通知会保留。'),
            enabled: !busy,
          ),
        ),
      for (final (i, r) in rows.indexed)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 18,
                child: Column(
                  children: [
                    const SizedBox(height: 5),
                    Icon(
                      Icons.circle,
                      size: 8,
                      color: i == rows.length - 1 ? blue : muted,
                    ),
                    if (i != rows.length - 1)
                      Expanded(child: Container(width: 1, color: hairline)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(
                        [
                          if ((r['sender'] ?? '') != '') r['sender'],
                          formatDateTimeShort(r['received'] ?? 0),
                          if (r['legacy'] == true) '历史记录',
                          if ((r['images'] as List?)?.isNotEmpty == true) '含附图',
                        ].where((v) => v != '').join(' · '),
                        12,
                        color: muted,
                      ),
                      const SizedBox(height: 4),
                      txt(r['body'] ?? '', 15),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> arrangement(Task t) {
    final rows = t.parts;
    final choices = _inbox
        .where(
          (v) =>
              v.id != t.id &&
              !v.joined &&
              v.data['resolved'] == null &&
              v.group == t.group &&
              !v.active &&
              !v.done,
        )
        .take(candidateLimit + 1)
        .toList();
    final picked = selection;
    Widget option(String caption, String text, Data payload) {
      final selected =
          picked != null &&
          picked['index'] == payload['index'] &&
          picked['other'] == payload['other'];
      return tap(
        () => refresh(
          () => selection = selected
              ? null
              : {...payload, 'id': t.id, 'idRev': t.rev},
        ),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: hairline, width: .5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: txt(caption, 12, color: muted)),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 21,
                    color: selected ? blue : muted,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                text,
                maxLines: selected ? null : 3,
                overflow: selected ? null : TextOverflow.ellipsis,
                style: TextStyle(color: ink, fontSize: 15),
              ),
              if (selected) ...[
                const SizedBox(height: 12),
                action(
                  payload['operation'] == 'join' ? '确认合并' : '确认拆出',
                  () => run(() async {
                    await sync('arrange', picked);
                    if (mounted) {
                      popToRoot();
                      switchPage(1);
                      refresh(() => inboxFilter = 0);
                    }
                  }),
                  primary: true,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return [
      txt(t.name, 18, weight: 7),
      const SizedBox(height: 8),
      txt('保留当前待办及提醒。拆出的消息进入待确认。手动整理后，这些通知不再自动合并。', 13, color: muted),
      if (rows.length > 1) ...[
        const SizedBox(height: 22),
        txt('拆出一条消息', 15, weight: 6, color: blue),
        for (final (i, r) in rows.indexed)
          option(
            '${i + 1} · ${r["sender"] ?? ""}  ${formatDateTimeShort(r["received"] ?? 0)}',
            r['body'] ?? '',
            {'operation': 'split', 'index': i},
          ),
      ],
      const SizedBox(height: 22),
      txt('合并同群待确认通知', 15, weight: 6, color: blue),
      if (choices.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: txt('暂无其他可合并的通知', 14, color: muted),
        ),
      for (final v in choices.take(candidateLimit))
        option(
          '${v.author}  ${formatDateTimeShort(v.received)}',
          v.raw.isEmpty ? v.name : v.raw,
          {'operation': 'join', 'other': v.id, 'otherRev': v.rev},
        ),
      if (choices.length > candidateLimit)
        action('显示更多', () => refresh(() => candidateLimit += 15)),
    ];
  }
}

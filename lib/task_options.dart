part of 'main.dart';

const taskRepeatModes = <String>[
  'none',
  'daily',
  'weekly',
  'monthly',
  'custom',
];

const taskWeekdayNames = <String>['一', '二', '三', '四', '五', '六', '日'];

const taskRemindLeadOptions = <int>[0, 10, 15, 30, 60, 120, 1440];

const taskCategoryEmojis = <String>[
  '📌',
  '📚',
  '🧪',
  '🎨',
  '🏃',
  '🎵',
  '💼',
  '✈️',
  '🍽️',
  '💡',
  '🎯',
  '❤️',
];

const taskCategoryColors = <int>[
  0xff008869,
  0xff5754cc,
  0xffd8503c,
  0xffb06a0c,
  0xffa14cac,
  0xff007aff,
  0xff2e9e5b,
  0xffe04882,
  0xff5c6f84,
];

class TaskCategoryPreset {
  final String name;
  final String icon;
  final int color;
  final bool builtIn;

  const TaskCategoryPreset({
    required this.name,
    required this.icon,
    required this.color,
    this.builtIn = false,
  });
}

String normalizeRepeatMode(Object? raw) {
  final s = (raw ?? '').toString().trim();
  return taskRepeatModes.contains(s) ? s : 'none';
}

List<int> normalizeRepeatDays(Object? raw) {
  if (raw is! List) return const <int>[];
  final set = <int>{};
  for (final item in raw) {
    final v = item is int ? item : (item is num ? item.toInt() : null);
    if (v != null && v >= 1 && v <= 7) set.add(v);
  }
  final out = set.toList()..sort();
  return out;
}

String repeatSummaryLabel(String mode, List<int> days) {
  final m = normalizeRepeatMode(mode);
  if (m == 'none') return '不重复';
  if (m == 'daily') return '每天';
  if (m == 'weekly') return '每周';
  if (m == 'monthly') return '每月';
  final clean = normalizeRepeatDays(days);
  if (clean.isEmpty) return '自定义';
  if (clean.length == 7) return '周一至周日';
  if (clean.length == 5 &&
      clean[0] == 1 &&
      clean[1] == 2 &&
      clean[2] == 3 &&
      clean[3] == 4 &&
      clean[4] == 5) {
    return '工作日';
  }
  if (clean.length == 2 && clean[0] == 6 && clean[1] == 7) return '周末';
  if (clean.length == 1) return '每周${taskWeekdayNames[clean.first - 1]}';
  return '周${clean.map((d) => taskWeekdayNames[d - 1]).join('、')}';
}

List<Data> normalizeSubtasks(Object? raw) {
  if (raw is! List) return const <Data>[];
  final out = <Data>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final title = (item['title'] ?? '').toString().trim();
    if (title.isEmpty) continue;
    out.add(<String, dynamic>{'title': title, 'done': item['done'] == true});
  }
  return out;
}

String subtasksSummaryLabel(List<Data> subtasks) {
  if (subtasks.isEmpty) return '无子任务';
  final done = subtasks.where((e) => e['done'] == true).length;
  return done > 0 ? '$done/${subtasks.length} 已完成' : '${subtasks.length} 项';
}

List<int>? parseRemindLeads(Object? raw) {
  if (raw is! List) return null;
  final set = <int>{};
  for (final item in raw) {
    final v = item is int ? item : (item is num ? item.toInt() : null);
    if (v != null && taskRemindLeadOptions.contains(v)) set.add(v);
  }
  if (set.isEmpty) return null;
  final out = set.toList()..sort();
  return out;
}

/// Returns active reminder leads for display/editing.
/// Returns `null` for default mode, empty list `[]` for off mode, or a
/// sorted non-empty list of lead minutes for custom/multi reminders.
List<int>? effectiveRemindLeads(Data map) {
  final leads = parseRemindLeads(map['remindLeads']);
  if (leads != null) return leads;
  final legacy = map['remindMinutes'];
  if (legacy is! int) return null;
  if (legacy < 0) return const <int>[];
  return <int>[legacy];
}

String shortRemindLeadLabel(int minutes) => switch (minutes) {
  0 => '准时',
  10 => '10分钟',
  15 => '15分钟',
  30 => '30分钟',
  60 => '1小时',
  120 => '2小时',
  1440 => '1天',
  _ => '$minutes分钟',
};

String remindLeadChipLabel(int minutes) =>
    minutes == 0 ? '准时' : reminderLeadLabel(minutes);

String remindSummaryLabel(Data map) {
  final leads = effectiveRemindLeads(map);
  if (leads == null) return '跟随默认';
  if (leads.isEmpty) return '不提醒';
  if (leads.length == 1) return reminderLeadLabel(leads.first);
  String token(int m) => m == 0 ? '准时' : '前${shortRemindLeadLabel(m)}';
  if (leads.length == 2) return leads.map(token).join('、');
  return '${leads.take(2).map(token).join('、')} 等 ${leads.length} 项';
}

int defaultCategoryColor(String name) {
  final idx = tags.indexOf(name);
  if (idx >= 0) return colors[idx];
  return taskCategoryColors[name.hashCode.abs() % taskCategoryColors.length];
}

Color adaptCategoryColor(
  int argb, {
  required bool dark,
  required bool monochrome,
  required Color ink,
}) {
  if (monochrome) return ink;
  final c = Color(argb);
  return dark ? Color.lerp(c, Colors.white, .46)! : c;
}

TaskCategoryPreset currentCategoryOf(Data map) {
  final rawName = (map['tag'] ?? '').toString().trim();
  final name = rawName.isEmpty ? tags.first : rawName;
  final icon = (map['tagIcon'] ?? '').toString().trim();
  final rawColor = map['tagColor'];
  final color = rawColor is int ? rawColor : defaultCategoryColor(name);
  final builtIn = tags.contains(name) && icon.isEmpty && rawColor is! int;
  return TaskCategoryPreset(
    name: name,
    icon: icon,
    color: color,
    builtIn: builtIn,
  );
}

List<TaskCategoryPreset> collectCategoryPresets(
  Iterable<Task> allTasks, {
  Data? currentDraft,
}) {
  final out = <TaskCategoryPreset>[
    for (var i = 0; i < tags.length; i++)
      TaskCategoryPreset(
        name: tags[i],
        icon: '',
        color: colors[i],
        builtIn: true,
      ),
  ];
  final customByName = <String, TaskCategoryPreset>{};

  void inspect(Data map) {
    final name = (map['tag'] ?? '').toString().trim();
    if (name.isEmpty) return;
    final icon = (map['tagIcon'] ?? '').toString().trim();
    final rawColor = map['tagColor'];
    final isBuiltInName = tags.contains(name);
    if (!isBuiltInName) {
      customByName[name] = TaskCategoryPreset(
        name: name,
        icon: icon,
        color: rawColor is int ? rawColor : defaultCategoryColor(name),
      );
    } else if (icon.isNotEmpty || rawColor is int) {
      final idx = out.indexWhere((p) => p.name == name);
      if (idx >= 0) {
        out[idx] = TaskCategoryPreset(
          name: name,
          icon: icon,
          color: rawColor is int ? rawColor : out[idx].color,
          builtIn: true,
        );
      }
    }
  }

  for (final t in allTasks) {
    inspect(t.data);
  }
  if (currentDraft != null) {
    inspect(currentDraft);
  }
  out.addAll(customByName.values);
  return out;
}

bool hasCustomCategory(Data map) {
  final name = (map['tag'] ?? '').toString().trim();
  final icon = (map['tagIcon'] ?? '').toString().trim();
  final hasColor = map['tagColor'] is int;
  if (icon.isNotEmpty || hasColor) return true;
  return name.isNotEmpty && !tags.contains(name);
}

extension TaskOptions on _Home {
  Widget taskOptions() {
    final dateText = value('date');
    final parsedDate = DateTime.tryParse(dateText);
    final fallbackAt = draft['at'] is int
        ? DateTime.fromMillisecondsSinceEpoch(draft['at'] as int)
        : now;
    final defaultWeekday = (parsedDate ?? fallbackAt).weekday;

    return tile(
      _TaskOptionsCard(
        key: ValueKey('task_options_${draft['id'] ?? 'new'}'),
        draft: draft,
        allTasks: tasks,
        defaultWeekday: defaultWeekday,
        allDay: value('time').isEmpty,
        dark: dark,
        monochrome: widget.colorStyle == ColorStyle.monochrome,
        scheme: scheme,
        ink: ink,
        muted: muted,
        blue: blue,
        coral: coral,
        paper: paper,
        hairline: hairline,
        subtleFill: subtleFill,
        onChanged: () => refresh(() {}),
      ),
    );
  }

  Widget taskExtras(Task t) {
    final repeatMode = normalizeRepeatMode(t.data['repeat']);
    final repeatDays = normalizeRepeatDays(t.data['repeatDays']);
    final subtasks = normalizeSubtasks(t.data['subtasks']);
    final multiLeads = parseRemindLeads(t.data['remindLeads']);
    final customCat = hasCustomCategory(t.data);

    final hasRepeat = repeatMode != 'none';
    final hasSubtasks = subtasks.isNotEmpty;
    final hasMultiRemind = multiLeads != null && multiLeads.isNotEmpty;

    if (!hasRepeat && !hasSubtasks && !hasMultiRemind && !customCat) {
      return const SizedBox.shrink();
    }

    final mono = widget.colorStyle == ColorStyle.monochrome;
    final cat = currentCategoryOf(t.data);
    final catColor = adaptCategoryColor(
      cat.color,
      dark: dark,
      monochrome: mono,
      ink: ink,
    );
    final doneCount = subtasks.where((e) => e['done'] == true).length;
    final allDone = hasSubtasks && doneCount == subtasks.length;
    final progress = hasSubtasks ? doneCount / subtasks.length : 0.0;

    void toggleDetailSubtask(int index) {
      if (busy) return;
      final full = normalizeSubtasks(t.data['subtasks']);
      if (index < 0 || index >= full.length) return;
      final next = <Data>[
        for (var i = 0; i < full.length; i++)
          <String, dynamic>{
            'title': full[i]['title'],
            'done': i == index
                ? full[i]['done'] != true
                : full[i]['done'] == true,
          },
      ];
      HapticFeedback.selectionClick();
      run(() => sync('save', <String, dynamic>{...t.data, 'subtasks': next}));
    }

    return tile(
      Column(
        key: const ValueKey('task_extras_tile'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (customCat || hasRepeat || hasMultiRemind)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (customCat)
                  Container(
                    key: const ValueKey('detail_custom_category'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: dark ? .20 : .12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (cat.icon.isNotEmpty) ...[
                          Text(cat.icon, style: const TextStyle(fontSize: 12)),
                          const SizedBox(width: 4),
                        ] else ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: catColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            cat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: catColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hasRepeat)
                  Container(
                    key: const ValueKey('detail_repeat_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: blue.withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.repeat_rounded, size: 13, color: blue),
                        const SizedBox(width: 4),
                        txt(
                          '重复 · ${repeatSummaryLabel(repeatMode, repeatDays)}',
                          12,
                          color: blue,
                          weight: 6,
                        ),
                      ],
                    ),
                  ),
                if (hasMultiRemind && !t.timed)
                  badge(taskReminderSummary(t), blue)
                else if (hasMultiRemind)
                  for (final m in multiLeads) badge(reminderLeadLabel(m), blue),
              ],
            ),
          if ((customCat || hasRepeat || hasMultiRemind) && hasSubtasks) ...[
            const SizedBox(height: 12),
            Container(height: 0.75, color: hairline),
            const SizedBox(height: 12),
          ],
          if (hasSubtasks) ...[
            Row(
              children: [
                Icon(
                  Icons.playlist_add_check_rounded,
                  size: 18,
                  color: allDone ? green : blue,
                ),
                const SizedBox(width: 6),
                Expanded(child: txt('子任务清单', 14, weight: 7)),
                badge(
                  allDone ? '全部完成' : '$doneCount/${subtasks.length}',
                  allDone ? green : blue,
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 4,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: subtleFill),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress.clamp(0.0, 1.0),
                      child: ColoredBox(color: allDone ? green : blue),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < subtasks.length; i++) ...[
              if (i > 0) Container(height: 0.5, color: hairline),
              Semantics(
                checked: subtasks[i]['done'] == true,
                button: true,
                label: subtasks[i]['title'] as String,
                child: tap(
                  () => toggleDetailSubtask(i),
                  Padding(
                    key: ValueKey('detail_subtask_$i'),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(
                          subtasks[i]['done'] == true
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: subtasks[i]['done'] == true ? blue : muted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: txt(
                            subtasks[i]['title'] as String,
                            14,
                            strike: subtasks[i]['done'] == true,
                            color: subtasks[i]['done'] == true ? muted : ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SubtaskEntry {
  final int uid;
  final TextEditingController controller;
  bool done;

  _SubtaskEntry({
    required this.uid,
    required this.controller,
    required this.done,
  });
}

class _TaskOptionsCard extends StatefulWidget {
  final Data draft;
  final List<Task> allTasks;
  final int defaultWeekday;
  final bool allDay;
  final bool dark;
  final bool monochrome;
  final ColorScheme scheme;
  final Color ink;
  final Color muted;
  final Color blue;
  final Color coral;
  final Color paper;
  final Color hairline;
  final Color subtleFill;
  final VoidCallback onChanged;

  const _TaskOptionsCard({
    super.key,
    required this.draft,
    required this.allTasks,
    required this.defaultWeekday,
    required this.allDay,
    required this.dark,
    required this.monochrome,
    required this.scheme,
    required this.ink,
    required this.muted,
    required this.blue,
    required this.coral,
    required this.paper,
    required this.hairline,
    required this.subtleFill,
    required this.onChanged,
  });

  @override
  State<_TaskOptionsCard> createState() => _TaskOptionsCardState();
}

class _TaskOptionsCardState extends State<_TaskOptionsCard> {
  final Set<String> _expanded = <String>{};
  final List<_SubtaskEntry> _entries = <_SubtaskEntry>[];
  final TextEditingController _newSubtaskCtrl = TextEditingController();
  final TextEditingController _customTagCtrl = TextEditingController();
  int _uidSeq = 0;

  bool _customEditorOpen = false;
  String _customEmoji = taskCategoryEmojis.first;
  int _customColor = taskCategoryColors.first;

  @override
  void initState() {
    super.initState();
    _loadSubtasksFromDraft();
    _syncCustomCategoryFields();
  }

  @override
  void didUpdateWidget(covariant _TaskOptionsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.draft, widget.draft)) {
      _loadSubtasksFromDraft();
      _syncCustomCategoryFields();
    }
  }

  @override
  void dispose() {
    for (final e in _entries) {
      e.controller.dispose();
    }
    _newSubtaskCtrl.dispose();
    _customTagCtrl.dispose();
    super.dispose();
  }

  void _loadSubtasksFromDraft() {
    for (final e in _entries) {
      e.controller.dispose();
    }
    _entries.clear();
    final list = normalizeSubtasks(widget.draft['subtasks']);
    for (final item in list) {
      _entries.add(
        _SubtaskEntry(
          uid: ++_uidSeq,
          controller: TextEditingController(text: item['title'] as String),
          done: item['done'] == true,
        ),
      );
    }
  }

  void _syncCustomCategoryFields() {
    final cur = currentCategoryOf(widget.draft);
    if (!cur.builtIn) {
      _customTagCtrl.text = cur.name;
      _customEmoji = cur.icon;
      _customColor = cur.color;
    } else {
      _customTagCtrl.clear();
      _customEmoji = taskCategoryEmojis.first;
      _customColor = cur.color;
    }
  }

  void _toggleSection(String id) {
    setState(() {
      if (!_expanded.remove(id)) _expanded.add(id);
    });
  }

  void _commitSubtasks() {
    final next = <Data>[
      for (final e in _entries)
        if (e.controller.text.trim().isNotEmpty)
          <String, dynamic>{'title': e.controller.text.trim(), 'done': e.done},
    ];
    if (next.isEmpty) {
      widget.draft.remove('subtasks');
    } else {
      widget.draft['subtasks'] = next;
    }
    widget.onChanged();
  }

  void _addSubtask() {
    final title = _newSubtaskCtrl.text.trim();
    if (title.isEmpty) {
      _newSubtaskCtrl.clear();
      return;
    }
    _newSubtaskCtrl.clear();
    setState(() {
      _entries.add(
        _SubtaskEntry(
          uid: ++_uidSeq,
          controller: TextEditingController(text: title),
          done: false,
        ),
      );
    });
    _commitSubtasks();
  }

  void _removeSubtask(int index) {
    if (index < 0 || index >= _entries.length) return;
    setState(() {
      final removed = _entries.removeAt(index);
      removed.controller.dispose();
    });
    _commitSubtasks();
  }

  void _toggleSubtaskDone(int index) {
    if (index < 0 || index >= _entries.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _entries[index].done = !_entries[index].done;
    });
    _commitSubtasks();
  }

  void _moveSubtask(int from, int to) {
    if (from == to ||
        from < 0 ||
        from >= _entries.length ||
        to < 0 ||
        to >= _entries.length) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      final item = _entries.removeAt(from);
      _entries.insert(to, item);
    });
    _commitSubtasks();
  }

  void _selectCategoryPreset(TaskCategoryPreset preset) {
    widget.draft['tag'] = preset.name;
    if (preset.builtIn &&
        preset.icon.isEmpty &&
        preset.color == defaultCategoryColor(preset.name)) {
      widget.draft.remove('tagIcon');
      widget.draft.remove('tagColor');
    } else {
      if (preset.icon.isNotEmpty) {
        widget.draft['tagIcon'] = preset.icon;
      } else {
        widget.draft.remove('tagIcon');
      }
      widget.draft['tagColor'] = preset.color;
    }
    setState(() => _customEditorOpen = false);
    widget.onChanged();
  }

  void _applyCustomCategory() {
    final name = _customTagCtrl.text.trim();
    if (name.isEmpty) return;
    widget.draft['tag'] = name;
    if (_customEmoji.isNotEmpty) {
      widget.draft['tagIcon'] = _customEmoji;
    } else {
      widget.draft.remove('tagIcon');
    }
    widget.draft['tagColor'] = _customColor;
    setState(() => _customEditorOpen = false);
    widget.onChanged();
  }

  void _selectRepeatMode(String mode) {
    widget.draft['repeat'] = mode;
    if (mode == 'custom') {
      final existing = normalizeRepeatDays(widget.draft['repeatDays']);
      widget.draft['repeatDays'] = existing.isNotEmpty
          ? existing
          : <int>[widget.defaultWeekday.clamp(1, 7)];
    } else {
      widget.draft.remove('repeatDays');
    }
    setState(() {});
    widget.onChanged();
  }

  void _toggleRepeatDay(int isoDay) {
    final current = normalizeRepeatDays(widget.draft['repeatDays']);
    final next = current.toSet();
    if (next.contains(isoDay)) {
      if (next.length <= 1) return;
      next.remove(isoDay);
    } else {
      next.add(isoDay);
    }
    final sorted = next.toList()..sort();
    widget.draft['repeat'] = 'custom';
    widget.draft['repeatDays'] = sorted;
    setState(() {});
    widget.onChanged();
  }

  void _setRepeatDaysPreset(List<int> days) {
    widget.draft['repeat'] = 'custom';
    widget.draft['repeatDays'] = List<int>.from(days);
    setState(() {});
    widget.onChanged();
  }

  void _selectRemindDefault() {
    widget.draft.remove('remindLeads');
    widget.draft.remove('remindMinutes');
    setState(() {});
    widget.onChanged();
  }

  void _selectRemindOff() {
    widget.draft.remove('remindLeads');
    widget.draft['remindMinutes'] = -1;
    setState(() {});
    widget.onChanged();
  }

  void _toggleRemindLead(int minutes) {
    final current = effectiveRemindLeads(widget.draft);
    final set = current == null ? <int>{} : current.toSet();
    if (!set.remove(minutes)) {
      set.add(minutes);
    }
    final sorted = set.where(taskRemindLeadOptions.contains).toList()..sort();
    if (sorted.isEmpty) {
      widget.draft.remove('remindLeads');
      widget.draft.remove('remindMinutes');
    } else {
      widget.draft['remindLeads'] = sorted;
      widget.draft['remindMinutes'] = sorted.first;
    }
    setState(() {});
    widget.onChanged();
  }

  Text _labelText(
    String text,
    double size, {
    Color? color,
    int weight = 5,
    bool strike = false,
  }) => Text(
    text,
    style: TextStyle(
      color: color ?? widget.ink,
      fontSize: size,
      fontWeight: FontWeight.values[weight - 1],
      height: 1.35,
      decoration: strike ? TextDecoration.lineThrough : null,
    ),
  );

  Widget _chip({
    Key? chipKey,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Widget? leading,
    Color? accentColor,
  }) {
    final tint = accentColor ?? widget.blue;
    final bg = selected
        ? (accentColor != null
              ? tint.withValues(alpha: widget.dark ? .24 : .15)
              : tint)
        : widget.subtleFill;
    final fg = selected
        ? (accentColor != null ? tint : widget.scheme.onPrimary)
        : widget.ink;
    return GestureDetector(
      key: chipKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: bg,
          border: selected && accentColor != null
              ? Border.all(color: tint.withValues(alpha: .55), width: 1)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading, const SizedBox(width: 5)],
            _labelText(label, 12, color: fg, weight: 6),
          ],
        ),
      ),
    );
  }

  Widget _expandableRow({
    required String id,
    required Key headerKey,
    required IconData icon,
    required String title,
    required Widget summary,
    required bool active,
    required Widget Function() bodyBuilder,
  }) {
    final open = _expanded.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          key: headerKey,
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggleSection(id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: active ? widget.blue : widget.muted,
                  ),
                  const SizedBox(width: 8),
                  _labelText(title, 15, weight: 6),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: summary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: GlyphIcon(
                      Glyphs.chevronDown,
                      size: 15,
                      color: widget.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: open
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: bodyBuilder(),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildCategoryBody() {
    final presets = collectCategoryPresets(
      widget.allTasks,
      currentDraft: widget.draft,
    );
    final current = currentCategoryOf(widget.draft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in presets)
              _chip(
                chipKey: ValueKey('category_chip_${preset.name}'),
                label: preset.name,
                selected: preset.name == current.name,
                accentColor: adaptCategoryColor(
                  preset.color,
                  dark: widget.dark,
                  monochrome: widget.monochrome,
                  ink: widget.ink,
                ),
                leading: preset.icon.isNotEmpty
                    ? Text(preset.icon, style: const TextStyle(fontSize: 12))
                    : Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: adaptCategoryColor(
                            preset.color,
                            dark: widget.dark,
                            monochrome: widget.monochrome,
                            ink: widget.ink,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                onTap: () => _selectCategoryPreset(preset),
              ),
            _chip(
              chipKey: const ValueKey('category_custom_toggle'),
              label: _customEditorOpen ? '收起自定义' : '+ 自定义',
              selected: _customEditorOpen,
              onTap: () => setState(() {
                _customEditorOpen = !_customEditorOpen;
                if (_customEditorOpen && _customTagCtrl.text.isEmpty) {
                  final cur = currentCategoryOf(widget.draft);
                  if (!cur.builtIn) {
                    _customTagCtrl.text = cur.name;
                    _customEmoji = cur.icon;
                    _customColor = cur.color;
                  }
                }
              }),
            ),
          ],
        ),
        if (_customEditorOpen) ...[
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('category_custom_editor'),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: widget.subtleFill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _labelText('自定义分类名称', 12, color: widget.muted, weight: 6),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: widget.paper,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TextField(
                    key: const ValueKey('category_custom_name'),
                    controller: _customTagCtrl,
                    maxLines: 1,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _applyCustomCategory(),
                    style: TextStyle(color: widget.ink, fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: '例如：社团活动、实验室',
                      border: NoInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _labelText('图标（可选）', 12, color: widget.muted, weight: 6),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    GestureDetector(
                      key: const ValueKey('category_emoji_none'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _customEmoji = ''),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _customEmoji.isEmpty
                              ? widget.blue.withValues(alpha: .16)
                              : widget.paper,
                          borderRadius: BorderRadius.circular(9),
                          border: _customEmoji.isEmpty
                              ? Border.all(color: widget.blue, width: 1)
                              : null,
                        ),
                        child: _labelText(
                          '无',
                          12,
                          color: _customEmoji.isEmpty
                              ? widget.blue
                              : widget.muted,
                          weight: 6,
                        ),
                      ),
                    ),
                    for (final emoji in taskCategoryEmojis)
                      GestureDetector(
                        key: ValueKey('category_emoji_$emoji'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _customEmoji = emoji),
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 34,
                            minHeight: 34,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _customEmoji == emoji
                                ? widget.blue.withValues(alpha: .16)
                                : widget.paper,
                            borderRadius: BorderRadius.circular(9),
                            border: _customEmoji == emoji
                                ? Border.all(color: widget.blue, width: 1)
                                : null,
                          ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 15),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _labelText('标签颜色', 12, color: widget.muted, weight: 6),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final argb in taskCategoryColors)
                      GestureDetector(
                        key: ValueKey(
                          'category_color_${argb.toRadixString(16)}',
                        ),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _customColor = argb),
                        child: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Color(argb),
                            shape: BoxShape.circle,
                            border: _customColor == argb
                                ? Border.all(color: widget.ink, width: 2)
                                : null,
                          ),
                          child: _customColor == argb
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _customEditorOpen = false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: widget.paper,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          alignment: Alignment.center,
                          child: _labelText(
                            '取消',
                            13,
                            color: widget.muted,
                            weight: 6,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElasticPress(
                        child: GestureDetector(
                          key: const ValueKey('category_custom_apply'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _applyCustomCategory,
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: widget.blue,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            alignment: Alignment.center,
                            child: _labelText(
                              '应用分类',
                              13,
                              color: widget.scheme.onPrimary,
                              weight: 6,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRemindBody() {
    final leads = effectiveRemindLeads(widget.draft);
    final isDefault = leads == null;
    final isOff = leads != null && leads.isEmpty;
    final selectedSet = leads == null ? const <int>{} : leads.toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _chip(
              chipKey: const ValueKey('remind_chip_default'),
              label: '跟随默认',
              selected: isDefault,
              onTap: _selectRemindDefault,
            ),
            _chip(
              chipKey: const ValueKey('remind_chip_off'),
              label: '不提醒',
              selected: isOff,
              onTap: _selectRemindOff,
            ),
            for (final m in taskRemindLeadOptions)
              _chip(
                chipKey: ValueKey('remind_chip_$m'),
                label: remindLeadChipLabel(m),
                selected: selectedSet.contains(m),
                onTap: () => _toggleRemindLead(m),
              ),
          ],
        ),
        const SizedBox(height: 6),
        _labelText(
          isOff
              ? '本条待办不会触发本地通知提醒'
              : isDefault
              ? '将跟随设置页中的默认提前提醒时间'
              : widget.allDay
              ? '全天待办提前 1 天在前晚 20:00 提醒，其他选项合并为当天一次。'
              : '支持多选，按所选提前量分别提醒（已选 ${selectedSet.length} 项）',
          12,
          color: widget.muted,
        ),
      ],
    );
  }

  Widget _buildRepeatBody() {
    final mode = normalizeRepeatMode(widget.draft['repeat']);
    final days = normalizeRepeatDays(widget.draft['repeatDays']);
    const modeItems = <(String, String)>[
      ('none', '不重复'),
      ('daily', '每天'),
      ('weekly', '每周'),
      ('monthly', '每月'),
      ('custom', '自定义'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in modeItems)
              _chip(
                chipKey: ValueKey('repeat_mode_${item.$1}'),
                label: item.$2,
                selected: mode == item.$1,
                onTap: () => _selectRepeatMode(item.$1),
              ),
          ],
        ),
        if (mode == 'custom') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              for (var d = 1; d <= 7; d++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: d == 1 ? 0 : 4),
                    child: Semantics(
                      label: '周${taskWeekdayNames[d - 1]}',
                      selected: days.contains(d),
                      button: true,
                      child: GestureDetector(
                        key: ValueKey('repeat_day_$d'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _toggleRepeatDay(d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: days.contains(d)
                                ? widget.blue
                                : widget.subtleFill,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: _labelText(
                            taskWeekdayNames[d - 1],
                            13,
                            color: days.contains(d)
                                ? widget.scheme.onPrimary
                                : widget.ink,
                            weight: 6,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip(
                chipKey: const ValueKey('repeat_preset_weekdays'),
                label: '工作日',
                selected:
                    days.length == 5 &&
                    days[0] == 1 &&
                    days[1] == 2 &&
                    days[2] == 3 &&
                    days[3] == 4 &&
                    days[4] == 5,
                onTap: () => _setRepeatDaysPreset(const [1, 2, 3, 4, 5]),
              ),
              _chip(
                chipKey: const ValueKey('repeat_preset_weekend'),
                label: '周末',
                selected: days.length == 2 && days[0] == 6 && days[1] == 7,
                onTap: () => _setRepeatDaysPreset(const [6, 7]),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSubtasksBody() {
    final canReorder = _entries.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _entries.length; i++)
          _buildSubtaskRow(i, canReorder),
        if (_entries.isNotEmpty) const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: widget.subtleFill,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: TextField(
                  key: const ValueKey('subtask_add_input'),
                  controller: _newSubtaskCtrl,
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addSubtask(),
                  style: TextStyle(color: widget.ink, fontSize: 14),
                  decoration: const InputDecoration(
                    hintText: '添加子任务…',
                    border: NoInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElasticPress(
              child: GestureDetector(
                key: const ValueKey('subtask_add_btn'),
                behavior: HitTestBehavior.opaque,
                onTap: _addSubtask,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: widget.blue.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: _labelText('添加', 13, color: widget.blue, weight: 6),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSubtaskRow(int i, bool canReorder) {
    final entry = _entries[i];
    final rowContent = DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != i,
      onAcceptWithDetails: (details) => _moveSubtask(details.data, i),
      builder: (ctx, candidateData, rejectedData) {
        final hovering = candidateData.isNotEmpty;
        return Container(
          key: ValueKey('subtask_row_${entry.uid}'),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: hovering
                ? widget.blue.withValues(alpha: .12)
                : widget.subtleFill,
            borderRadius: BorderRadius.circular(11),
            border: hovering
                ? Border.all(color: widget.blue, width: 1.2)
                : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (canReorder)
                Draggable<int>(
                  data: i,
                  axis: Axis.vertical,
                  onDragStarted: () => HapticFeedback.selectionClick(),
                  feedback: DefaultTextStyle(
                    style: TextStyle(
                      color: widget.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: widget.paper,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: widget.blue.withValues(alpha: .45),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: widget.ink.withValues(alpha: .14),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlyphIcon(
                              Glyphs.dragHandle,
                              size: 14,
                              color: widget.blue,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                entry.controller.text.trim().isEmpty
                                    ? '子任务'
                                    : entry.controller.text.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  childWhenDragging: SizedBox(
                    width: 24,
                    height: 28,
                    child: Center(
                      child: GlyphIcon(
                        Glyphs.dragHandle,
                        size: 14,
                        color: widget.blue.withValues(alpha: .4),
                      ),
                    ),
                  ),
                  child: Semantics(
                    label: '拖动排序',
                    child: SizedBox(
                      key: ValueKey('subtask_drag_$i'),
                      width: 24,
                      height: 28,
                      child: Center(
                        child: GlyphIcon(
                          Glyphs.dragHandle,
                          size: 14,
                          color: widget.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              Semantics(
                checked: entry.done,
                button: true,
                label: '完成子任务',
                child: GestureDetector(
                  key: ValueKey('subtask_tick_$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleSubtaskDone(i),
                  child: SizedBox(
                    width: 28,
                    height: 30,
                    child: Center(
                      child: Icon(
                        entry.done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 19,
                        color: entry.done ? widget.blue : widget.muted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  key: ValueKey('subtask_input_$i'),
                  controller: entry.controller,
                  maxLines: 1,
                  onChanged: (_) => _commitSubtasks(),
                  style: TextStyle(
                    color: entry.done ? widget.muted : widget.ink,
                    fontSize: 14,
                    decoration: entry.done ? TextDecoration.lineThrough : null,
                  ),
                  decoration: const InputDecoration(
                    hintText: '子任务内容',
                    border: NoInputBorder(),
                    isCollapsed: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              if (canReorder) ...[
                Semantics(
                  label: '上移子任务',
                  button: true,
                  child: GestureDetector(
                    key: ValueKey('subtask_up_$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: i > 0 ? () => _moveSubtask(i, i - 1) : null,
                    child: SizedBox(
                      width: 24,
                      height: 28,
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 18,
                        color: i > 0
                            ? widget.muted
                            : widget.muted.withValues(alpha: .3),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  label: '下移子任务',
                  button: true,
                  child: GestureDetector(
                    key: ValueKey('subtask_down_$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: i < _entries.length - 1
                        ? () => _moveSubtask(i, i + 1)
                        : null,
                    child: SizedBox(
                      width: 24,
                      height: 28,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: i < _entries.length - 1
                            ? widget.muted
                            : widget.muted.withValues(alpha: .3),
                      ),
                    ),
                  ),
                ),
              ],
              Semantics(
                label: '删除子任务',
                button: true,
                child: GestureDetector(
                  key: ValueKey('subtask_remove_$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _removeSubtask(i),
                  child: SizedBox(
                    width: 26,
                    height: 28,
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: widget.coral.withValues(alpha: .85),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    return rowContent;
  }

  @override
  Widget build(BuildContext context) {
    final category = currentCategoryOf(widget.draft);
    final catColor = adaptCategoryColor(
      category.color,
      dark: widget.dark,
      monochrome: widget.monochrome,
      ink: widget.ink,
    );
    final repeatMode = normalizeRepeatMode(widget.draft['repeat']);
    final repeatDays = normalizeRepeatDays(widget.draft['repeatDays']);
    final remindSummary = remindSummaryLabel(widget.draft);
    final remindLeads = effectiveRemindLeads(widget.draft);
    final remindActive = remindLeads != null && remindLeads.isNotEmpty;
    final subtaskList = normalizeSubtasks(widget.draft['subtasks']);

    return Column(
      key: const ValueKey('task_options_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _expandableRow(
          id: 'category',
          headerKey: const ValueKey('task_opt_category_header'),
          icon: Icons.local_offer_outlined,
          title: '分类标签',
          active: !category.builtIn,
          summary: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (category.icon.isNotEmpty) ...[
                Text(category.icon, style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 4),
              ] else ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: catColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: catColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          bodyBuilder: _buildCategoryBody,
        ),
        Container(height: 0.75, color: widget.hairline),
        _expandableRow(
          id: 'remind',
          headerKey: const ValueKey('task_opt_remind_header'),
          icon: remindLeads != null && remindLeads.isEmpty
              ? Icons.notifications_off_outlined
              : Icons.notifications_active_outlined,
          title: '本条提醒',
          active: remindActive,
          summary: Text(
            remindSummary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: remindActive ? widget.blue : widget.muted,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          bodyBuilder: _buildRemindBody,
        ),
        Container(height: 0.75, color: widget.hairline),
        _expandableRow(
          id: 'repeat',
          headerKey: const ValueKey('task_opt_repeat_header'),
          icon: Icons.repeat_rounded,
          title: '重复',
          active: repeatMode != 'none',
          summary: Text(
            repeatSummaryLabel(repeatMode, repeatDays),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: repeatMode != 'none' ? widget.blue : widget.muted,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          bodyBuilder: _buildRepeatBody,
        ),
        Container(height: 0.75, color: widget.hairline),
        _expandableRow(
          id: 'subtasks',
          headerKey: const ValueKey('task_opt_subtasks_header'),
          icon: Icons.playlist_add_check_rounded,
          title: '子任务',
          active: _entries.isNotEmpty,
          summary: Text(
            subtasksSummaryLabel(subtaskList),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: _entries.isNotEmpty ? widget.blue : widget.muted,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          bodyBuilder: _buildSubtasksBody,
        ),
      ],
    );
  }
}

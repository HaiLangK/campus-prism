part of 'main.dart';

extension PlanFields on Task {
  String get category => data['category'] ?? '通知';
  bool get joined => active || data['linked'] == true;
  String get planTitle =>
      steps.isEmpty ? name : steps.map((v) => v['name']).join(' · ');
  bool get pendingReview =>
      (!joined || data['partial'] == true) &&
      data['quiet'] != true &&
      !repeated;
  List<Data> get steps =>
      (data['steps'] as List? ?? []).whereType<Data>().toList();
}

typedef _PlanResolvedTime = ({
  int at,
  bool timed,
  bool preservedDate,
  bool preservedPm,
  bool preservedClock,
});

typedef _PlanCandidate = ({
  Task task,
  int score,
  List<String> reasons,
  _PlanResolvedTime? resolved,
});

final _planPmHint = RegExp(r'下午|晚上|晚间|傍晚|明晚|今晚');
final _planDomainAnchors = RegExp(
  r'期末|期中|补考|缓考|考试|测验|讲座|报告会|论坛|班会|答辩|面试|宣讲|竞赛|比赛|奖学金|助学金|评优|体测|体检|选课|调课|补课|实验课|实验报告|高数|高等数学|大物|线代|英语|四六级|作业|论文|毕设|实习|志愿|招募|社会实践|报到|缴费|评选|立项',
);
final _planBoilerplate = RegExp(
  r'请各位同学|各位同学|请同学们|同学们|请大家|各位|大家|所有人|全员|注意一下|请注意|注意|提醒一下|通知一下|温馨提示|重要通知|紧急通知|关于|本次|原定|相关|一下|时间|日期|地点|场地|教室|改成|改为|改到|改至|改在|换成|换到|调成|调到|挪到|延期|延后|顺延|推迟|提前|取消|不再|作废|了|的|在|到|至|为|成|请',
);
final _planBracketTopic = RegExp(r'(?:【([^】]{2,28})】|\[([^\]]{2,28})\])');
const _planGenericBrackets = {
  '通知',
  '公告',
  '重要',
  '紧急',
  '重要通知',
  '紧急通知',
  '转发',
  '补充',
  '更正',
  '附件',
  '补充说明',
  '变更',
  '变更通知',
  '提醒',
  '温馨提示',
  '学院通知',
};

int? _planAsInt(Object? v) => v is int ? v : (v is num ? v.toInt() : null);

String _planBracketOf(String text) {
  for (final m in _planBracketTopic.allMatches(text)) {
    final label = (m.group(1) ?? m.group(2) ?? '').trim();
    if (label.length >= 2 && !_planGenericBrackets.contains(label)) {
      return label;
    }
  }
  return '';
}

Set<String> _planBigrams(String text) {
  final clean = text
      .replaceAll(_planBoilerplate, ' ')
      .replaceAll(RegExp(r'[^\u4e00-\u9fa5A-Za-z0-9]+'), ' ');
  final out = <String>{};
  for (final token in clean.split(RegExp(r'\s+'))) {
    if (token.length < 2) continue;
    if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(token)) {
      out.add(token.toLowerCase());
    } else {
      for (int i = 0; i + 1 < token.length; i++) {
        out.add(token.substring(i, i + 2));
      }
    }
  }
  return out;
}

bool _planTargetIsPm(Task target) {
  if (target.timed) return target.at.hour >= 12;
  final period = (target.data['period'] ?? '').toString();
  if (period == '下午' || period == '晚上' || period == '傍晚') return true;
  return _planPmHint.hasMatch(target.raw);
}

int? _planResolveHour(Data p, Task target) {
  final rawHour = _planAsInt(p['hour']);
  if (rawHour == null || rawHour < 0 || rawHour > 23) return null;
  final period = (p['period'] ?? '').toString();
  final bareClock = p['bareClock'] == true;
  final cue = (p['cue'] ?? '').toString();
  if (period.isNotEmpty) {
    if (rawHour < 12 &&
        (period == '下午' ||
            period == '晚上' ||
            period == '晚间' ||
            period == '傍晚' ||
            (period == '中午' && rawHour >= 1 && rawHour <= 3))) {
      return rawHour + 12;
    }
    if (rawHour == 12 && period == '凌晨') return 0;
    return rawHour;
  }
  if (!bareClock) return rawHour;
  if (rawHour == 12) return 12;
  final targetIsPm = _planTargetIsPm(target);
  if (targetIsPm) {
    final pmHour = rawHour + 12;
    if (cue.startsWith('提前') &&
        target.timed &&
        rawHour < target.at.hour &&
        pmHour > target.at.hour) {
      return rawHour;
    }
    if (target.timed &&
        target.at.hour >= 12 &&
        target.at.hour <= 16 &&
        rawHour == 11) {
      return 11;
    }
    return pmHour;
  }
  return (rawHour >= 1 && rawHour <= 5) ? rawHour + 12 : rawHour;
}

_PlanResolvedTime? _planResolveTime(Data p, Task target) {
  if (p['type'] != '时间' || p['ambiguous'] == true) return null;
  final targetAtMs = _planAsInt(target.data['at']) ?? 0;
  final hasTargetAt = targetAtMs > 0;
  final shiftMinutes = _planAsInt(p['shiftMinutes']) ?? 0;
  final shiftDays = _planAsInt(p['shiftDays']) ?? 0;
  if (shiftMinutes != 0 || shiftDays != 0) {
    if (!hasTargetAt) return null;
    if (shiftMinutes != 0) {
      if (!target.timed) return null;
      final next = target.at.add(Duration(minutes: shiftMinutes));
      return (
        at: next.millisecondsSinceEpoch,
        timed: true,
        preservedDate: true,
        preservedPm: false,
        preservedClock: false,
      );
    }
    final next = DateTime(
      target.at.year,
      target.at.month,
      target.at.day + shiftDays,
      target.at.hour,
      target.at.minute,
    );
    return (
      at: next.millisecondsSinceEpoch,
      timed: target.timed,
      preservedDate: false,
      preservedPm: false,
      preservedClock: target.timed,
    );
  }

  if (p['clockOnly'] == true) {
    if (!hasTargetAt) return null;
    final minute = _planAsInt(p['minute']) ?? 0;
    if (minute < 0 || minute > 59) return null;
    final resolvedHour = _planResolveHour(p, target);
    if (resolvedHour == null) return null;
    final next = DateTime(
      target.at.year,
      target.at.month,
      target.at.day,
      resolvedHour,
      minute,
    );
    return (
      at: next.millisecondsSinceEpoch,
      timed: true,
      preservedDate: true,
      preservedPm:
          p['bareClock'] == true &&
          resolvedHour >= 13 &&
          _planTargetIsPm(target),
      preservedClock: false,
    );
  }

  final y = _planAsInt(p['targetYear']) ?? 0;
  final mo = _planAsInt(p['targetMonth']) ?? 0;
  final d = _planAsInt(p['targetDay']) ?? 0;
  final hasExplicitDate = y > 0 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31;

  if (hasExplicitDate && p['dateOnly'] == true) {
    if (target.timed && hasTargetAt) {
      final next = DateTime(y, mo, d, target.at.hour, target.at.minute);
      return (
        at: next.millisecondsSinceEpoch,
        timed: true,
        preservedDate: false,
        preservedPm: false,
        preservedClock: true,
      );
    }
    final fallback = _planAsInt(p['at']) ?? 0;
    if (fallback > 0) {
      return (
        at: fallback,
        timed: false,
        preservedDate: false,
        preservedPm: false,
        preservedClock: false,
      );
    }
    return null;
  }

  if (hasExplicitDate && p['bareClock'] == true) {
    final minute = _planAsInt(p['minute']) ?? 0;
    if (minute < 0 || minute > 59) return null;
    final resolvedHour = _planResolveHour(p, target);
    if (resolvedHour == null) return null;
    final next = DateTime(y, mo, d, resolvedHour, minute);
    return (
      at: next.millisecondsSinceEpoch,
      timed: true,
      preservedDate: false,
      preservedPm: resolvedHour >= 13 && _planTargetIsPm(target),
      preservedClock: false,
    );
  }

  final directAt = _planAsInt(p['at']) ?? 0;
  if (directAt > 0) {
    return (
      at: directAt,
      timed: p['timed'] == true,
      preservedDate: false,
      preservedPm: false,
      preservedClock: false,
    );
  }
  return null;
}

String _planFormatTime(int millis, bool timed, [Object? period]) {
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${ymd(dt)} ${timed ? hm(dt) : (period ?? "全天")}';
}

String _planContextSuffix(Data p, _PlanResolvedTime r) {
  if ((_planAsInt(p['shiftMinutes']) ?? 0) != 0 ||
      (_planAsInt(p['shiftDays']) ?? 0) != 0) {
    return '（按原时间顺延）';
  }
  if (r.preservedDate && r.preservedPm) return '（沿用原日期与下午）';
  if (r.preservedDate) return '（沿用原日期）';
  if (r.preservedPm) return '（沿用下午时段）';
  if (r.preservedClock) return '（沿用原时间）';
  return '';
}

Data? _planLatestActiveChange(Task t) {
  final list = t.data['changes'];
  if (list is! List || list.isEmpty) return null;
  for (int i = list.length - 1; i >= 0; i--) {
    final row = list[i];
    if (row is Map && row['undone'] != true) {
      return Map<String, dynamic>.from(row);
    }
  }
  return null;
}

bool _planCanUndo(Task t, Data? log) {
  if (!t.active || log == null) return false;
  if ((log['id'] ?? '').toString().isEmpty) return false;
  if (log['undone'] == true) return false;
  if ((_planAsInt(t.data['at']) ?? 0) != (_planAsInt(log['after']) ?? -1)) {
    return false;
  }
  if (t.timed != (log['newTimed'] == true)) return false;
  if ((t.data['place'] ?? '').toString() !=
      (log['newPlace'] ?? '').toString()) {
    return false;
  }
  if (t.note != (log['newNote'] ?? '').toString()) return false;
  if (t.done != (log['newDone'] == true)) return false;
  if ((t.data['cancelled'] == true) != (log['newCancelled'] == true)) {
    return false;
  }
  if (t.endAt != (_planAsInt(log['newEndAt']) ?? 0)) return false;
  if (t.deadlineAt != (_planAsInt(log['newDeadlineAt']) ?? 0)) return false;
  if (t.eventAt != (_planAsInt(log['newEventAt']) ?? 0)) return false;
  return true;
}

extension Plans on _Home {
  void updatePlan(
    Task t,
    Data payload, {
    bool isCancel = false,
    String undoType = '',
  }) => run(() async {
    await sync('plan', {'id': t.id, 'rev': t.rev, ...payload});
    final op = payload['op'];
    final msg = switch (op) {
      'add' => '已加入待办，可逐项设置提醒',
      'undo' => undoType == '取消' ? '已撤销取消，待办与提醒已恢复' : '已撤销变更，待办与提醒已恢复',
      _ => isCancel ? '已取消待办，提醒已停止，可在待办中撤销' : '变更已确认，提醒已同步',
    };
    refresh(() {
      chosenSteps.clear();
      proposalTarget = null;
      _bindFeedback(nextNotice: msg);
    });
  });

  String stepTime(Data j) {
    final dt = DateTime.fromMillisecondsSinceEpoch(j['at']);
    return '${ymd(dt)} ${j['timed'] == true ? hm(dt) : (j["period"] ?? "全天")}';
  }

  List<_PlanCandidate> _rankChangeCandidates(
    Task noticeTask,
    Data p,
    Map<String, Task> byId,
  ) {
    final group = (noticeTask.data['group'] ?? '').toString();
    if (group.isEmpty) return const [];
    final noticeTs = noticeTask.received > 0
        ? noticeTask.received
        : now.millisecondsSinceEpoch;
    final noticeDate = DateTime.fromMillisecondsSinceEpoch(noticeTs);
    final noticeRaw = noticeTask.raw;
    final noticeBracket = _planBracketOf(noticeRaw);
    final noticeDomains = _planDomainAnchors
        .allMatches(noticeRaw)
        .map((m) => m.group(0)!)
        .toSet();
    final noticeBigrams = _planBigrams(noticeRaw);
    final pType = (p['type'] ?? '').toString();
    final out = <_PlanCandidate>[];

    for (final v in tasks) {
      if (v.id == noticeTask.id ||
          !v.active ||
          v.done ||
          v.data['cancelled'] == true) {
        continue;
      }
      if ((v.data['group'] ?? '').toString() != group) continue;

      var score = 0;
      final reasons = <String>[];
      final taskAuthor = v.author.isNotEmpty
          ? v.author
          : (byId[v.data['parent']]?.author ?? '');
      if (noticeTask.author.isNotEmpty && taskAuthor.isNotEmpty) {
        if (noticeTask.author == taskAuthor) {
          score += 18;
          reasons.add('同发送者');
        } else {
          score -= 6;
        }
      }

      final dayRegex = RegExp('(?<!\\d)${v.at.month}月${v.at.day}(?!\\d)');
      final dayDiff = difference(v.at, noticeDate);
      final dateHit =
          dayRegex.hasMatch(noticeRaw) ||
          (dayDiff == 0 && RegExp(r'今天|今日|今晚').hasMatch(noticeRaw)) ||
          (dayDiff == 1 && RegExp(r'明天|明日|明早|明晚').hasMatch(noticeRaw)) ||
          (dayDiff == 2 && noticeRaw.contains('后天'));
      if (dateHit) {
        score += 24;
        reasons.add('日期吻合');
      }

      final rawPlace = (v.data['place'] ?? '').toString().trim().replaceFirst(
        RegExp(r'^[在于]+'),
        '',
      );
      if (rawPlace.length >= 2 && noticeRaw.contains(rawPlace)) {
        score += 20;
        reasons.add('地点吻合');
      }

      final taskFull = '${v.name}\n${v.raw}';
      final taskBracket = _planBracketOf(taskFull);
      var topicScore = 0;
      if (noticeBracket.isNotEmpty && taskBracket.isNotEmpty) {
        if (noticeBracket == taskBracket ||
            noticeBracket.contains(taskBracket) ||
            taskBracket.contains(noticeBracket)) {
          topicScore += 30;
        } else {
          topicScore -= 25;
        }
      } else if (taskBracket.isNotEmpty && noticeRaw.contains(taskBracket)) {
        topicScore += 26;
      }
      final taskDomains = _planDomainAnchors
          .allMatches(taskFull)
          .map((m) => m.group(0)!)
          .toSet();
      if (noticeDomains.isNotEmpty && taskDomains.isNotEmpty) {
        if (noticeDomains.intersection(taskDomains).isNotEmpty) {
          topicScore += 18;
        } else if (topicScore <= 0) {
          topicScore -= 20;
        }
      }
      if (noticeBigrams.isNotEmpty) {
        final overlap = noticeBigrams
            .intersection(_planBigrams(taskFull))
            .length;
        if (overlap > 0) topicScore += (overlap * 6).clamp(0, 20);
      }
      if (topicScore > 0) {
        score += topicScore.clamp(0, 35);
        reasons.add('主题匹配');
      } else if (topicScore < 0) {
        score += topicScore.clamp(-25, 0);
      }

      final taskTs = v.received;
      final delta = noticeTs - taskTs;
      if (delta >= 0 && delta <= 15 * 60 * 1000) {
        score += 22;
        reasons.add('刚刚发布');
      } else if (delta > 15 * 60 * 1000 && delta <= 2 * 60 * 60 * 1000) {
        score += 16;
        reasons.add('近期消息');
      } else if (delta > 2 * 60 * 60 * 1000 && delta <= 24 * 60 * 60 * 1000) {
        score += 10;
        reasons.add('今日相关');
      } else if (delta > 24 * 60 * 60 * 1000 &&
          delta <= 3 * 24 * 60 * 60 * 1000) {
        score += 4;
      } else if (delta < 0) {
        score -= 4;
      }

      final resolved = pType == '时间' ? _planResolveTime(p, v) : null;
      final taskAtMs = _planAsInt(v.data['at']) ?? 0;
      if (pType == '时间' && p['clockOnly'] == true) {
        if (v.timed && taskAtMs >= noticeTs - 24 * 60 * 60 * 1000) {
          score += 6;
        }
        if (resolved != null && resolved.at == taskAtMs) {
          score -= 8;
        }
      } else if (pType == '地点') {
        final targetPlace = (p['value'] ?? '').toString().trim();
        if (targetPlace.isNotEmpty &&
            (v.data['place'] ?? '').toString().trim() == targetPlace) {
          score -= 8;
        }
      }

      out.add((task: v, score: score, reasons: reasons, resolved: resolved));
    }

    out.sort((a, b) {
      final sCmp = b.score.compareTo(a.score);
      if (sCmp != 0) return sCmp;
      final rCmp = b.task.received.compareTo(a.task.received);
      if (rCmp != 0) return rCmp;
      final aDist = ((_planAsInt(a.task.data['at']) ?? 0) - noticeTs).abs();
      final bDist = ((_planAsInt(b.task.data['at']) ?? 0) - noticeTs).abs();
      return aDist.compareTo(bDist);
    });
    return out;
  }

  void _openUndoChangeSheet(Task t, Data change) {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => _undoChangeSheet(sheetCtx, t, change),
    );
  }

  Widget _undoChangeSheet(
    BuildContext sheetCtx,
    Task t,
    Data change,
  ) => ValueListenableBuilder<int>(
    valueListenable: uiRev,
    builder: (ctx, _, _) {
      final type = (change['type'] ?? '').toString();
      final isCancel = type == '取消';
      final oldPlaceRaw = (change['oldPlace'] ?? '').toString().trim();
      final oldPlaceLabel = oldPlaceRaw.isEmpty ? '未指定地点' : oldPlaceRaw;
      final newPlaceRaw = (change['newPlace'] ?? '').toString().trim();
      final newPlaceLabel = newPlaceRaw.isEmpty ? '未指定地点' : newPlaceRaw;
      final desc = switch (type) {
        '取消' => '将撤销对「${t.name}」的取消状态，恢复为未完成待办并重新同步提醒。原取消通知将回到待确认。',
        '时间' =>
          '将把「${t.name}」的时间从 ${formatDateTimeShort(_planAsInt(change['after']) ?? 0, now: now)} 恢复为 ${formatDateTimeShort(_planAsInt(change['before']) ?? 0, now: now)}，并重新同步提醒。原变更通知将回到待确认。',
        '地点' =>
          '将把「${t.name}」的地点从「$newPlaceLabel」恢复为「$oldPlaceLabel」。原变更通知将回到待确认。',
        _ => '将把「${t.name}」的备注恢复为该变更应用前的内容。原变更通知将回到待确认。',
      };
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 15),
        child: Padding(
          key: const ValueKey('undo_change_sheet'),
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
                  Expanded(
                    child: txt(isCancel ? '确认撤销取消' : '确认撤销变更', 18, weight: 7),
                  ),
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
              txt(desc, 14, color: muted),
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
                      '确认撤销',
                      () {
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        updatePlan(t, {
                          'op': 'undo',
                          'changeId': change['id'],
                          'expectedAt': t.data['at'],
                          'expectedPlace': (t.data['place'] ?? '').toString(),
                          'expectedDone': t.done,
                          'expectedCancelled': t.data['cancelled'] == true,
                        }, undoType: type);
                      },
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

  List<Widget> planDetails(Task t) {
    final steps = t.steps;
    final byId = {for (final v in tasks) v.id: v};
    final remaining = steps.where((s) => !byId.containsKey(s['id'])).toList();
    final parent = byId[t.data['parent']];
    final p = t.data['proposal'] is Map
        ? Map<String, dynamic>.from(t.data['proposal'] as Map)
        : null;
    final history = (t.data['changes'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final latestActive = _planLatestActiveChange(t);
    final latestUndoable = _planCanUndo(t, latestActive);
    final showTopCancelUndo =
        t.active &&
        t.data['cancelled'] == true &&
        latestActive != null &&
        latestActive['type'] == '取消';
    void visit(Task v) {
      popToRoot();
      openDetail(v);
    }

    return [
      if (parent != null) action('查看原通知', () => visit(parent)),
      if (t.data['cancelled'] == true) ...[
        const SizedBox(height: 8),
        txt('已取消 · 已停止提醒', 14, color: coral, weight: 6),
        if (showTopCancelUndo)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: latestUndoable
                ? action(
                    '撤销取消并恢复待办',
                    () => _openUndoChangeSheet(t, latestActive),
                    primary: true,
                    enabled: !busy,
                  )
                : txt('该待办此后已被手动修改，无法一键撤销取消，可点下方「恢复待办」', 12, color: muted),
          ),
      ],
      if (t.category == '结果公示') txt('结果公示 · 仅保留通知，不安排提醒', 14, color: muted),
      if (t.category == '自愿报名') txt('自愿报名 · 确认参加后再安排提醒', 14, color: blue),
      if (steps.isNotEmpty) ...[
        const SizedBox(height: 16),
        txt('关联任务 · ${steps.length}', 17, weight: 7),
        const SizedBox(height: 6),
        txt('点选任务加入待办，也可打开已加入的任务单独调整提醒。', 13, color: muted),
        for (final s in steps)
          tap(
            () {
              final id = s['id'] as String;
              final existing = byId[id];
              if (existing != null) {
                visit(existing);
                return;
              }
              refresh(() {
                if (!chosenSteps.add(id)) chosenSteps.remove(id);
              });
            },
            tile(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    byId.containsKey(s['id'])
                        ? Icons.check_circle_rounded
                        : chosenSteps.contains(s['id'])
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: blue,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt(byId[s['id']]?.name ?? s['name'], 16, weight: 6),
                        const SizedBox(height: 5),
                        txt(
                          '${stepTime(byId[s['id']]?.data ?? s)} · ${byId[s['id']]?.data['cancelled'] == true
                              ? "已取消"
                              : byId[s['id']]?.done == true
                              ? "已完成"
                              : byId.containsKey(s['id'])
                              ? "已加入"
                              : timeKindLabel(s['timeKind'])}',
                          13,
                          color: blue,
                        ),
                        const SizedBox(height: 4),
                        txt(
                          '${s["raw"]} · 置信度 ${s["confidence"]}%',
                          12,
                          color: muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (remaining.isNotEmpty)
          action(
            chosenSteps.isEmpty
                ? '全部加入（${remaining.length}）'
                : '加入所选（${chosenSteps.length}）',
            () => updatePlan(t, {
              'op': 'add',
              'ids': [
                for (final s in remaining)
                  if (chosenSteps.isEmpty || chosenSteps.contains(s['id']))
                    s['id'],
              ],
            }),
            primary: true,
          ),
      ],
      if (p != null) ...changeDetails(t, p, byId),
      if (history.isNotEmpty) ...[
        const SizedBox(height: 18),
        txt('变更记录', 16, weight: 6),
        for (final h in history.reversed) ...[
          tile(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: txt(
                        '${formatDateTimeShort(_planAsInt(h["when"]) ?? 0, now: now)} · ${h["type"] ?? "变更"}',
                        13,
                        color: h['undone'] == true
                            ? muted
                            : h['type'] == '取消'
                            ? coral
                            : blue,
                        weight: 6,
                      ),
                    ),
                    badge(
                      h['undone'] == true
                          ? '已撤销'
                          : h['type'] == '取消'
                          ? '已取消'
                          : '已生效',
                      h['undone'] == true
                          ? muted
                          : h['type'] == '取消'
                          ? coral
                          : blue,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (h['type'] == '时间')
                  txt(
                    '${formatDateTimeShort(_planAsInt(h["before"]) ?? 0, now: now)} → ${formatDateTimeShort(_planAsInt(h["after"]) ?? 0, now: now)}',
                    14,
                    color: h['undone'] == true ? muted : ink,
                  ),
                if (h['type'] == '地点')
                  txt(
                    '${((h["oldPlace"] ?? '') as String).isEmpty ? "未指定地点" : h["oldPlace"]} → ${h["newPlace"] ?? ""}',
                    14,
                    color: h['undone'] == true ? muted : ink,
                  ),
                if (h['type'] == '取消')
                  txt(
                    h['undone'] == true ? '已撤销取消并恢复待办' : '已取消待办并停止提醒',
                    14,
                    color: h['undone'] == true ? muted : coral,
                  ),
                if ((h['evidence'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  txt((h['evidence'] ?? '').toString(), 14, color: muted),
                ],
                if (t.active &&
                    !showTopCancelUndo &&
                    latestActive != null &&
                    (h['id'] ?? '').toString().isNotEmpty &&
                    h['id'] == latestActive['id'] &&
                    h['undone'] != true) ...[
                  const SizedBox(height: 10),
                  if (latestUndoable)
                    action(
                      h['type'] == '取消' ? '撤销取消并恢复待办' : '撤销此变更',
                      () => _openUndoChangeSheet(t, h),
                      enabled: !busy,
                    )
                  else
                    txt('该待办此后已被手动修改，已停用一键撤销以防覆盖', 12, color: muted),
                ],
              ],
            ),
          ),
        ],
      ],
    ];
  }

  List<Widget> changeDetails(Task t, Data p, Map<String, Task> byId) {
    if (t.data['resolved'] != null) {
      final resolvedTask = byId[t.data['resolved']];
      return [
        const SizedBox(height: 12),
        txt('已处理 · ${resolvedTask?.name ?? "原待办已移除"}', 14, color: blue),
        if (resolvedTask != null) ...[
          const SizedBox(height: 10),
          action('查看已更新待办', () {
            popToRoot();
            openDetail(resolvedTask);
          }, enabled: !busy),
        ],
      ];
    }

    final ranked = _rankChangeCandidates(t, p, byId);
    final type = (p['type'] ?? '说明').toString();
    _PlanCandidate? activeCandidate;
    if (proposalTarget != null) {
      for (final c in ranked) {
        if (c.task.id == proposalTarget) {
          activeCandidate = c;
          break;
        }
      }
    }
    final previewCandidate =
        activeCandidate ?? (ranked.isNotEmpty ? ranked.first : null);

    final String summaryValue;
    if (type == '时间') {
      final res = previewCandidate?.resolved;
      if (res != null) {
        final formatted = _planFormatTime(res.at, res.timed, p['period']);
        final suffix = _planContextSuffix(p, res);
        summaryValue = '$formatted$suffix';
      } else if (_planAsInt(p['at']) != null &&
          (_planAsInt(p['at']) ?? 0) > 0) {
        summaryValue = stepTime(p);
      } else if (p['clockOnly'] == true) {
        summaryValue = '${p["value"] ?? ""}（选择待办后沿用原日期与时段）';
      } else if ((_planAsInt(p['shiftMinutes']) ?? 0) != 0 ||
          (_planAsInt(p['shiftDays']) ?? 0) != 0) {
        summaryValue = '${p["value"] ?? ""}（选择待办后按原时间顺延）';
      } else {
        summaryValue = '时间不明确，请直接编辑待办';
      }
    } else if (type == '取消') {
      summaryValue = '取消对应待办并停止提醒（确认后可在待办详情中撤销）';
    } else if (type == '地点') {
      final placeVal = (p['value'] ?? '').toString().trim();
      summaryValue = placeVal.isEmpty ? '地点不明确，请直接编辑待办' : placeVal;
    } else {
      summaryValue = '追加到对应待办的备注';
    }

    return [
      const SizedBox(height: 14),
      txt('变更建议 · $type', 17, weight: 7),
      const SizedBox(height: 8),
      txt(summaryValue, 15, color: type == '取消' ? coral : blue, weight: 6),
      const SizedBox(height: 8),
      txt(
        ranked.isEmpty ? '本群暂无可更新的待办' : '已按同群、发送者与上下文排序，请核对后选择并确认',
        13,
        color: muted,
      ),
      for (final (idx, c) in ranked.take(candidateLimit).toList().indexed)
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tap(
                () => refresh(
                  () => proposalTarget = proposalTarget == c.task.id
                      ? null
                      : c.task.id,
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              txt(c.task.name, 15, weight: 6),
                              if (idx == 0 && c.score > 0) badge('建议目标', blue),
                            ],
                          ),
                          if (c.reasons.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            txt(c.reasons.join(' · '), 12, color: blue),
                          ],
                          const SizedBox(height: 4),
                          txt(
                            '${stepTime(c.task.data)} · ${c.task.place}',
                            13,
                            color: muted,
                          ),
                          const SizedBox(height: 4),
                          if (type == '时间' && c.resolved != null)
                            txt(
                              '预计更新：${stepTime(c.task.data)} → ${_planFormatTime(c.resolved!.at, c.resolved!.timed, p["period"])}${_planContextSuffix(p, c.resolved!)}',
                              13,
                              color: blue,
                              weight: 6,
                            )
                          else if (type == '地点' &&
                              (p['value'] ?? '').toString().trim().isNotEmpty)
                            txt(
                              '预计更新：${c.task.place} → ${p["value"]}',
                              13,
                              color: blue,
                              weight: 6,
                            )
                          else if (type == '取消')
                            txt('预计操作：标为已取消并停止提醒', 13, color: coral, weight: 6)
                          else if (type != '时间')
                            txt('预计更新：追加变更原文到待办备注', 13, color: blue),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      proposalTarget == c.task.id
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: blue,
                    ),
                  ],
                ),
              ),
              if (proposalTarget == c.task.id &&
                  (type != '时间' || c.resolved != null) &&
                  (type != '地点' ||
                      (p['value'] ?? '').toString().trim().isNotEmpty)) ...[
                const SizedBox(height: 12),
                action(
                  type == '取消' ? '确认取消这项待办' : '确认更新这项待办',
                  () => updatePlan(t, {
                    'op': 'apply',
                    'target': c.task.id,
                    'oldAt': c.task.data['at'],
                    'oldPlace': (c.task.data['place'] ?? '').toString(),
                    'oldNote': c.task.note,
                    'oldTimed': c.task.timed,
                    if (type == '时间' && c.resolved != null)
                      'expectedAt': c.resolved!.at,
                  }, isCancel: type == '取消'),
                  danger: type == '取消',
                  primary: type != '取消',
                  enabled: !busy,
                ),
              ],
            ],
          ),
        ),
      if (ranked.length > candidateLimit)
        action('显示更多', () => refresh(() => candidateLimit += 15)),
    ];
  }
}

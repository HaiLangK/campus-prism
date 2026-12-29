import com.campus.noticetodo.analyzer.*;
import com.campus.noticetodo.service.*;
import java.time.*;
import java.util.*;

public class CheckCampus {
    public static void main(String[] args) {
        ZoneId shanghai = ZoneId.of("Asia/Shanghai");
        LocalDate baseDay = LocalDate.of(2026, 12, 26);

        // 1. 原有群通知解析、去重、合并与规则提取测试
        String title = "吴健雄学院通知群（2条消息）", target = "吴健雄";
        if (NoticeParser.INSTANCE.parse(title, "", "校内通知", "外语学院") != null)
            throw new AssertionError("unrelated group");
        var msg = NoticeParser.INSTANCE.parse(title, "", "辅导员：【讲座】明天下午三点", target);
        if (msg == null || !msg.getSender().equals("辅导员"))
            throw new AssertionError("sender");
        for(String announcement: new String[]{"@全体成员 合成评审结果已出","答辩结果公示","[群文件]"}) {
            var info=RuleBasedAnalyzer.INSTANCE.analyze(announcement,"测试学院",baseDay,shanghai);
            if(info.isChitchat() || !info.getNeedsConfirmation())throw new AssertionError("announcement: "+announcement);
        }
        var fileMsg = NoticeParser.INSTANCE.parse(title, "", "[特别关心] 测试老师: [群文件]", target);
        if (!fileMsg.getSender().equals("测试老师") || !fileMsg.getBody().equals("[群文件]"))
            throw new AssertionError("special-care sender");
        var fileFilter = NoticeAttachmentFilter.INSTANCE;
        for (long delta : new long[]{6001L, 60000L, 60001L}) {
            var mode = fileFilter.canDelayedMerge("模拟群","老师",100L,"[群文件]",0,
                "模拟群","老师",100L+delta,1,0,false,"【通知】评审结果已出",60000L);
            if (mode != (delta<=60000L ? DelayedMergeMode.HYDRATE_GROUP_FILE : DelayedMergeMode.NONE))
                throw new AssertionError("file window " + delta);
        }
        for(String other : new String[]{"", "另一位老师"}) {
            if(fileFilter.canDelayedMerge("模拟群","老师",100L,"评审结果已出",0,
                "模拟群",other,9000L,1,0,false,"[群文件]",60000L)!=DelayedMergeMode.NONE)
                throw new AssertionError("file sender mismatch");
        }
        var box = new NoticeInbox();
        var a = box.accept(msg, null, 1000, b -> null);
        var b = box.accept(msg, null, 2000, n -> null);
        if (a != b) throw new AssertionError("dedupe text");
        var c = box.accept(new IncomingNotice(msg.getGroup(), "辅导员", "地点：九龙湖大礼堂"), null, 3000, n -> null);
        if (box.claim(a) || !box.claim(c) || c.getTextSnippets().size() != 2)
            throw new AssertionError("aggregate");
        var t = RuleBasedAnalyzer.INSTANCE.analyze("【前沿讲座】明天下午3点半，地点：九龙湖大礼堂", "学院", baseDay, shanghai);
        System.out.println(t);
        if (!t.getSuggestedCategory().equals("学院讲座") || !t.getLocation().contains("九龙湖") || t.getStartTimeMillis() == 0)
            throw new AssertionError("rule analyzer");

        // 2. 通知附图头像过滤与消息接收判断
        var filter = NoticeAttachmentFilter.INSTANCE;
        if (filter.isAcceptableImage(new ImageMetrics(64, 64, false, false)))
            throw new AssertionError("tiny icon should be rejected");
        if (filter.isAcceptableImage(new ImageMetrics(128, 128, false, false)))
            throw new AssertionError("128 square avatar should be rejected");
        if (filter.isAcceptableImage(new ImageMetrics(256, 256, false, false)))
            throw new AssertionError("256 square avatar should be rejected");
        if (filter.isAcceptableImage(new ImageMetrics(360, 360, true, false)))
            throw new AssertionError("circular transparent avatar should be rejected");
        if (filter.isAcceptableImage(new ImageMetrics(800, 600, false, true)))
            throw new AssertionError("sameAsLargeIcon should be rejected");
        if (!filter.isAcceptableImage(new ImageMetrics(1080, 1440, false, false)))
            throw new AssertionError("poster image should be accepted");
        if (!filter.isAcceptableImage(new ImageMetrics(600, 600, false, false)))
            throw new AssertionError("opaque square poster should be accepted");
        if (filter.shouldAcceptNotification("[3条新消息]", false))
            throw new AssertionError("count-only notification should be rejected");
        if (filter.shouldAcceptNotification("[图片]", false))
            throw new AssertionError("image placeholder without image should be rejected");
        if (!filter.shouldAcceptNotification("[图片]", true))
            throw new AssertionError("image placeholder with image should be accepted");
        if (filter.shouldAcceptNotification("[动画表情]", true))
            throw new AssertionError("sticker placeholder should be rejected");

        // 3. 图片先行与后续主题文本合并、同图哈希去重
        var imgBox = new NoticeInbox();
        var imgOnly = imgBox.accept(new IncomingNotice("模拟学院群", "辅导员", "[图片]"), "/mock/img1.jpg", "sha_a", 1000L, emitted -> null);
        var dupImg = imgBox.accept(new IncomingNotice("模拟学院群", "辅导员", "[图片]"), "/mock/img1_dup.jpg", "sha_a", 2000L, emitted -> null);
        if (imgOnly != dupImg) throw new AssertionError("duplicate image hash should dedupe");
        var merged = imgBox.accept(new IncomingNotice("模拟学院群", "辅导员", "【学院讲座】明天下午3点"), null, null, 3500L, emitted -> null);
        if (merged.getImagePaths().size() != 1 || merged.getTextSnippets().size() != 1)
            throw new AssertionError("image-first should merge with following topic text");
        if (!imgBox.claim(merged)) throw new AssertionError("claim merged");

        // 4. 延迟合并判断（60 秒窗口内追加附图 / 图片占位回填 / 防止新主题错误合并）
        if (filter.canDelayedMerge("模拟群", "辅导员", 10_000L, "明天下午讲座", 0, "模拟群", "辅导员", 35_000L, 0, 1, true, 60_000L)
            != DelayedMergeMode.APPEND_TO_EXISTING)
            throw new AssertionError("delayed append image failed");
        if (filter.canDelayedMerge("模拟群", "辅导员", 10_000L, "[图片]", 1, "模拟群", "辅导员", 30_000L, 1, 0, false, 60_000L)
            != DelayedMergeMode.HYDRATE_IMAGE_PLACEHOLDER)
            throw new AssertionError("delayed hydrate placeholder failed");
        if (filter.canDelayedMerge("模拟群", "辅导员", 10_000L, "明天下午讲座", 0, "模拟群", "辅导员", 90_000L, 0, 1, true, 60_000L)
            != DelayedMergeMode.NONE)
            throw new AssertionError("expired window should not merge");
        if (filter.canDelayedMerge("模拟群A", "辅导员", 10_000L, "明天下午讲座", 0, "模拟群B", "辅导员", 20_000L, 0, 1, true, 60_000L)
            != DelayedMergeMode.NONE)
            throw new AssertionError("different group should not merge");
        if (filter.canDelayedMerge("模拟群", "辅导员", 10_000L, "【学院讲座】明天下午3点", 0, "模拟群", "辅导员", 25_000L, 1, 0, false, "【期末考试】12月30日上午9点", 60_000L)
            != DelayedMergeMode.NONE)
            throw new AssertionError("distinct new topic should NOT mismerge");

        // 5. Android 日历插入参数规范（定时事件与全天事件 UTC 零点对齐）
        long localStart = ZonedDateTime.of(2026, 12, 26, 14, 30, 0, 0, shanghai).toInstant().toEpochMilli();
        var timedSpec = CalendarIntentSpec.INSTANCE.fromItem(
            "模拟课程考试", "带学生证", "明天14:30考试", "教三-201", "模拟班群", localStart, 0L, true, shanghai
        );
        if (timedSpec.getAllDay() || timedSpec.getEndMillis() - timedSpec.getBeginMillis() != 3_600_000L)
            throw new AssertionError("timed calendar default duration");
        if (!timedSpec.getLocation().equals("教三-201"))
            throw new AssertionError("timed calendar location");

        long localMidnight = ZonedDateTime.of(2026, 12, 26, 0, 0, 0, 0, shanghai).toInstant().toEpochMilli();
        var allDaySpec = CalendarIntentSpec.INSTANCE.fromItem(
            "提交奖学金材料", "", "", "未指定地点", "手动添加", localMidnight, 0L, false, shanghai
        );
        long expectedUtcBegin = LocalDate.of(2026, 12, 26).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli();
        long expectedUtcEnd = LocalDate.of(2026, 12, 27).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli();
        if (!allDaySpec.getAllDay() || allDaySpec.getBeginMillis() != expectedUtcBegin || allDaySpec.getEndMillis() != expectedUtcEnd)
            throw new AssertionError("all-day calendar UTC boundary");
        if (!allDaySpec.getLocation().isEmpty())
            throw new AssertionError("placeholder location should be cleared");

        // 6. 旧版数据兼容字段映射与去重指纹（仅模拟数据）
        Map<String, Object> legacyMap = new LinkedHashMap<>();
        legacyMap.put("title", "模拟旧版学术讲座");
        legacyMap.put("summary", "邀请校外教授做学术报告");
        legacyMap.put("rawContent", "【讲座】12月28日15:00于九龙湖大礼堂举行");
        legacyMap.put("location", "九龙湖大礼堂");
        legacyMap.put("startTimeMillis", localStart);
        legacyMap.put("endTimeMillis", localStart + 5_400_000L);
        legacyMap.put("category", "学术讲座");
        legacyMap.put("groupName", "模拟旧版通知群");
        legacyMap.put("senderName", "教务老师");
        legacyMap.put("isCompleted", 1);
        legacyMap.put("parseSource", "Rule");

        var mapped = LegacyRecordMapper.INSTANCE.mapRecord(legacyMap, false, true, localStart, shanghai);
        if (mapped == null) throw new AssertionError("legacy mapping returned null");
        if (!mapped.getName().equals("模拟旧版学术讲座") || !mapped.getTag().equals("学院讲座"))
            throw new AssertionError("legacy tag/name mapping");
        if (!mapped.getDone() || !mapped.getSource().equals("本地规则") || !mapped.getTimed())
            throw new AssertionError("legacy flags mapping");
        if (mapped.getEndAt() != localStart + 5_400_000L)
            throw new AssertionError("legacy endAt mapping");
        if (!mapped.getId().startsWith("legacy_"))
            throw new AssertionError("deterministic legacy id");

        var invalid = LegacyRecordMapper.INSTANCE.mapRecord(Collections.singletonMap("note", "无标题无原文"), false, true, localStart, shanghai);
        if (invalid != null) throw new AssertionError("invalid record should be null");

        String fp1 = LegacyRecordMapper.INSTANCE.fingerprint("模拟旧版学术讲座", localStart, "原文", "群A");
        String fp2 = LegacyRecordMapper.INSTANCE.fingerprint("  模拟旧版学术讲座 ", localStart, "原文", "群a");
        if (!fp1.equals(fp2)) throw new AssertionError("fingerprint normalization");

        // 7. v0.4.0 智能待办解析：截止 vs 活动分离、报名要求、模糊时间/冲突待确认、闲聊过滤、防小数误识别
        var dual = RuleBasedAnalyzer.INSTANCE.analyze(
            "【竞赛宣讲】请于12月27日18:00前扫码填写问卷报名，宣讲会将于12月29日14:30-16:00在九龙湖大礼堂举行",
            "模拟学院群", baseDay, shanghai
        );
        long expDeadline = ZonedDateTime.of(2026, 12, 27, 18, 0, 0, 0, shanghai).toInstant().toEpochMilli();
        long expEvent = ZonedDateTime.of(2026, 12, 29, 14, 30, 0, 0, shanghai).toInstant().toEpochMilli();
        if (dual.getDeadlineMillis() != expDeadline || dual.getEventStartMillis() != expEvent)
            throw new AssertionError("dual deadline/event separation failed: " + dual);
        if (!dual.getTimeKind().equals("deadline") || dual.getStartTimeMillis() != expDeadline)
            throw new AssertionError("primary milestone should pick earlier deadline: " + dual);
        if (!dual.getLocation().contains("九龙湖大礼堂") || !dual.getRegistrationInfo().contains("扫码"))
            throw new AssertionError("location/registration extraction failed: " + dual);
        if (dual.getNeedsConfirmation() || dual.isChitchat())
            throw new AssertionError("clear dual notice should not need confirmation: " + dual);

        var vague = RuleBasedAnalyzer.INSTANCE.analyze(
            "【学术报告】近期将在学院报告厅举行，具体时间另行通知",
            "模拟学院群", baseDay, shanghai
        );
        if (vague.getStartTimeMillis() != 0L || !vague.getTimeKind().equals("unknown") || !vague.getNeedsConfirmation())
            throw new AssertionError("vague time must enter needsConfirmation without guessing: " + vague);

        var conflict = RuleBasedAnalyzer.INSTANCE.analyze(
            "【班会通知】暂定12月28日14:00召开，或12月29日15:00举行，请大家留意",
            "模拟班群", baseDay, shanghai
        );
        if (!conflict.getNeedsConfirmation() || conflict.getConfirmReason().isEmpty())
            throw new AssertionError("conflicting times must enter needsConfirmation: " + conflict);

        for (String chat : new String[]{"收到", "谢谢老师辛苦了", "好的！", "哈哈哈哈", "1"}) {
            var chatRes = RuleBasedAnalyzer.INSTANCE.analyze(chat, "模拟班群", baseDay, shanghai);
            if (!chatRes.isChitchat() || chatRes.isActionable() || !chatRes.getNeedsConfirmation())
                throw new AssertionError("chitchat not detected: " + chat + " -> " + chatRes);
        }

        var decimalSafe = RuleBasedAnalyzer.INSTANCE.analyze(
            "【奖学金提示】绩点3.5以上同学请前往教三-201咨询，截止时间待定",
            "模拟学院群", baseDay, shanghai
        );
        if (decimalSafe.getStartTimeMillis() != 0L || !decimalSafe.getLocation().contains("教三-201") || !decimalSafe.getNeedsConfirmation())
            throw new AssertionError("decimal 3.5 should not be misparsed as March 5: " + decimalSafe);

        // 8. v0.4.0 后台可靠性、队列恢复、防重投去重与诊断状态
        var rel = NoticeReliability.INSTANCE;
        String cfp1 = rel.contentFingerprint("模拟学院群", "辅导员", "明天  下午3点\n开会", List.of("hashB", "hashA"));
        String cfp2 = rel.contentFingerprint("  模拟学院群", "辅导员", "明天 下午3点 开会", List.of("hasha", "hashb"));
        if (!cfp1.equals(cfp2)) throw new AssertionError("contentFingerprint normalization");
        if (!rel.isDuplicateWithinWindow(100_000L, 100_000L + 60_000L, NoticeReliability.DEDUP_WINDOW_MS))
            throw new AssertionError("dedup within window");
        if (rel.isDuplicateWithinWindow(100_000L, 100_000L + NoticeReliability.DEDUP_WINDOW_MS + 1L, NoticeReliability.DEDUP_WINDOW_MS))
            throw new AssertionError("dedup outside window");

        // 恢复窗口严格不读历史消息
        long nowMs = 1_700_000_000_000L;
        long targetSetAt = nowMs - 600_000L;
        long disconnectedAt = nowMs - 300_000L;
        if (rel.shouldRecoverActiveNotification(targetSetAt - 1000L, nowMs, targetSetAt, disconnectedAt, 0L))
            throw new AssertionError("must never recover notification before targetSetAt");
        if (!rel.shouldRecoverActiveNotification(disconnectedAt + 10_000L, nowMs, targetSetAt, disconnectedAt, 0L))
            throw new AssertionError("should recover notification posted after disconnect");

        if (!rel.isEnabledListenerListContaining("com.other/.S:com.campus.campus_prism/.CampusListener", "com.campus.campus_prism", "com.campus.campus_prism.CampusListener"))
            throw new AssertionError("listener short name check");
        if (!rel.isHyperOsOrMiui("Xiaomi", "Redmi", "OS2.0"))
            throw new AssertionError("HyperOS detection");

        var health = new ListenerHealthSnapshot("模拟学院", true, false, true, false, 2, 1000L, 2000L, 1500L, 1);
        if (!health.getStatusCode().equals("DISCONNECTED"))
            throw new AssertionError("health disconnected status");

        // NoticeInbox drainAll for process-kill/disconnect persistence
        var drainBox = new NoticeInbox();
        drainBox.accept(new IncomingNotice("模拟群", "辅导员", "【作业】明晚截止"), null, 1000L, e -> null);
        if (drainBox.drainAll().size() != 1 || !drainBox.drainAll().isEmpty())
            throw new AssertionError("inbox drainAll");

        // 9. v0.4.0 本地提醒规划与防重复提醒
        var rCfg = new ReminderConfig(true, 30, 8, 30);
        long eventAt = ZonedDateTime.of(2026, 12, 27, 15, 0, 0, 0, shanghai).toInstant().toEpochMilli();
        long nowBefore = ZonedDateTime.of(2026, 12, 27, 12, 0, 0, 0, shanghai).toInstant().toEpochMilli();
        var plan = ReminderPlanner.INSTANCE.planForTask(
            "task-1", "学院讲座", "九龙湖报告厅", "event", eventAt, true, true, false, null, rCfg, nowBefore, Collections.emptySet(), shanghai
        );
        if (plan == null || plan.getTriggerAtMillis() != eventAt - 30 * 60_000L)
            throw new AssertionError("timed reminder lead time");

        // 同 triggerKey 已触发后不得重复触发
        var dupPlan = ReminderPlanner.INSTANCE.planForTask(
            "task-1", "学院讲座", "九龙湖报告厅", "event", eventAt, true, true, false, null, rCfg, nowBefore, Set.of(plan.getTriggerKey()), shanghai
        );
        if (dupPlan != null) throw new AssertionError("fired reminder must not schedule again");

        // 已完成或单条关闭提醒不得触发
        if (ReminderPlanner.INSTANCE.planForTask("task-1", "学院讲座", "", "event", eventAt, true, true, true, null, rCfg, nowBefore, Collections.emptySet(), shanghai) != null)
            throw new AssertionError("done task must not remind");
        if (ReminderPlanner.INSTANCE.planForTask("task-1", "学院讲座", "", "event", eventAt, true, true, false, -1, rCfg, nowBefore, Collections.emptySet(), shanghai) != null)
            throw new AssertionError("disabled task must not remind");

        // 全天任务在当日早上 08:30 提醒
        long allDayAt = ZonedDateTime.of(2026, 12, 28, 0, 0, 0, 0, shanghai).toInstant().toEpochMilli();
        long expectedMorning = ZonedDateTime.of(2026, 12, 28, 8, 30, 0, 0, shanghai).toInstant().toEpochMilli();
        var allDayPlan = ReminderPlanner.INSTANCE.planForTask(
            "task-allday", "提交表格", "", "deadline", allDayAt, false, true, false, null, rCfg, nowBefore, Collections.emptySet(), shanghai
        );
        if (allDayPlan == null || allDayPlan.getTriggerAtMillis() != expectedMorning)
            throw new AssertionError("all-day morning reminder time");

        // 10. v0.3.0 -> v0.4.0 升级兼容 + 模拟进程回收/断连恢复与去重/防误合并序列回归
        Map<String, Object> v030Item = new LinkedHashMap<>();
        v030Item.put("id", "v030-keep-1");
        v030Item.put("name", "v0.3.0 保留待办");
        v030Item.put("place", "四牌楼大礼堂");
        v030Item.put("note", "已有笔记");
        v030Item.put("raw", "【通知】12月28日14:00四牌楼大礼堂开会");
        v030Item.put("at", eventAt);
        v030Item.put("timed", true);
        v030Item.put("created", localStart);
        v030Item.put("tag", "事务通知");
        v030Item.put("source", "本地规则");
        v030Item.put("group", "吴健雄学院通知群");
        v030Item.put("inbox", true);
        v030Item.put("active", true);
        v030Item.put("done", false);
        var upgraded = LegacyRecordMapper.INSTANCE.mapRecord(v030Item, false, true, nowBefore, shanghai);
        if (upgraded == null || !upgraded.getId().equals("v030-keep-1") || !upgraded.getActive() || upgraded.getDone())
            throw new AssertionError("v0.3.0 item upgrade compatibility failed");

        // 模拟：进程回收前接收两条不同主题通知（不应误合并）+ 恢复后系统重投同一通知（应去重）
        List<NoticeBatch> committed = new ArrayList<>();
        var recoveryBox = new NoticeInbox();
        recoveryBox.accept(
            new IncomingNotice("模拟学院群", "辅导员", "【讲座】12月28日15:00在九龙湖报告厅举行"),
            null, null, 10_000L, emitted -> { committed.add(emitted); return null; }
        );
        recoveryBox.accept(
            new IncomingNotice("模拟学院群", "辅导员", "【作业】请于12月29日23:59前提交实验报告"),
            null, null, 12_000L, emitted -> { committed.add(emitted); return null; }
        );
        // 第二条新主题应立即将第一条刷出，避免两条无关通知被误合并为同一条待办
        if (committed.size() != 1)
            throw new AssertionError("new topic must flush previous batch without mismerging");
        // 模拟进程被回收：将内存中尚未提交的第二条 drain 出来持久化，重启后补提交
        committed.addAll(recoveryBox.drainAll());
        if (committed.size() != 2)
            throw new AssertionError("process kill recovery must preserve 2 separate batches");
        // 模拟恢复后系统重投第一条通知：内容指纹一致，应判定为重复
        String fpOriginal = rel.contentFingerprint("模拟学院群", "辅导员", committed.get(0).getTextSnippets().get(0), Collections.emptyList());
        String fpRedelivered = rel.contentFingerprint("模拟学院群", "辅导员", "【讲座】12月28日15:00在九龙湖报告厅举行", Collections.emptyList());
        if (!fpOriginal.equals(fpRedelivered) || !rel.isDuplicateWithinWindow(10_000L, 40_000L, NoticeReliability.DEDUP_WINDOW_MS))
            throw new AssertionError("redelivered notification after recovery must be deduplicated");

        // 11. 多群多关键词同时监听与互不串群隔离测试
        String multiTarget = "吴健雄学院\n计算机班群, 数学实验班；教务通知、吴健雄学院";
        List<String> parsedKeywords = NoticeTargetMatcher.INSTANCE.parseKeywords(multiTarget);
        if (parsedKeywords.size() != 4)
            throw new AssertionError("expected 4 deduped keywords, got " + parsedKeywords);
        var mGroupA = NoticeParser.INSTANCE.parse("吴健雄学院2026级通知群", "", "辅导员：【讲座】明晚19:00", multiTarget);
        var mGroupB = NoticeParser.INSTANCE.parse("计算机班群（5条消息）", "", "班长：【作业】周五截止", multiTarget);
        var mGroupC = NoticeParser.INSTANCE.parse("闲聊灌水群", "", "同学：今晚吃什么", multiTarget);
        if (mGroupA == null || mGroupB == null || mGroupC != null)
            throw new AssertionError("multi-keyword matching failed");
        var multiBox = new NoticeInbox();
        var batchA = multiBox.accept(mGroupA, null, 10_000L, e -> null);
        var batchB = multiBox.accept(mGroupB, null, 11_000L, e -> null);
        if (batchA.getGroupName().equals(batchB.getGroupName()) || multiBox.drainAll().size() != 2)
            throw new AssertionError("concurrent multi-group batches must stay isolated");

        System.out.println("CheckCampus PASS (v0.4.0)");
    }
}

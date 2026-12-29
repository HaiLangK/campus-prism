part of 'main.dart';

extension ManualControls on _Home {
  Widget manualUsageControls() {
    final usage = config['manualUsage'] as Map? ?? const {};
    final limit = usage['limit'] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt('手动提炼 · 今日已请求 ${usage['count'] ?? 0} 次', 14, weight: 7),
          const SizedBox(height: 4),
          txt('每日上限按本机请求计数，包含重试。', 12, color: muted),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cap in [10, 30, 100, 0])
                Semantics(
                  button: true,
                  selected: limit == cap,
                  child: tap(
                    () {
                      if (!busy && limit != cap)
                        run(() => sync('settings', {'manualLimit': cap}));
                    },
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: limit == cap ? blue : subtleFill,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: txt(
                        cap == 0 ? '不限' : '$cap',
                        13,
                        color: limit == cap ? scheme.onPrimary : ink,
                        weight: 6,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

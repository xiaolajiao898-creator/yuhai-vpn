import '../../ui/ui.dart';

/// 「有新版本」面板。必须升级时没有「以后再说」。
class UpdatePrompt extends StatelessWidget {
  const UpdatePrompt({
    super.key,
    required this.version,
    required this.notes,
    required this.forced,
    required this.onUpgrade,
    this.onLater,
    this.progress,
  });

  final String version;
  final String notes;
  final bool forced;
  final VoidCallback onUpgrade;
  final VoidCallback? onLater;

  /// 0–1 时显示下载进度，代替按钮。
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = progress;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle('新版本 $version',
            note: notes.isEmpty ? '有一个新的安装包可以升级。' : notes),
        if (forced && p == null) ...[
          YhCard(
            color: skin.coralSoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text('现在这个版本已经不能用了，需要先升级。',
                style: YhType.body.copyWith(fontSize: 14, color: skin.coral)),
          ),
          const SizedBox(height: 14),
        ],
        if (p != null) ...[
          Semantics(
            value: '${(p * 100).round()}%',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Container(
                height: 9,
                color: skin.card2,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                    widthFactor: p.clamp(.02, 1),
                    child: const ColoredBox(
                        color: YhSkin.limeEdge, child: SizedBox.expand())),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(p == 0 ? '正在准备下载' : '正在下载 ${(p * 100).round()}%',
              textAlign: TextAlign.center,
              style: YhType.body.copyWith(color: skin.ink2)),
        ] else ...[
          YhButton('现在升级', onTap: onUpgrade),
          if (!forced && onLater != null) ...[
            const SizedBox(height: 4),
            YhLink('以后再说', onTap: onLater),
          ],
        ],
      ],
    );
  }
}

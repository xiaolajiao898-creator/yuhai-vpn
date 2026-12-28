import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../icons.dart';
import '../tokens.dart';
import 'bits.dart';
import 'button.dart';
import 'card.dart';

/// 空页面、出错、加载中三种情况，说清楚现在怎么了、下一步点哪里。
class YhEmpty extends StatelessWidget {
  const YhEmpty({
    super.key,
    required this.title,
    this.body,
    this.icon = YhIcons.info,
    this.action,
    this.onAction,
    this.bad = false,
  });
  final String title;
  final String? body, action;
  final IconData icon;
  final VoidCallback? onAction;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
      child: Column(children: [
        RoundIcon(icon,
            size: 60,
            color: bad ? skin.coral : skin.sea,
            background: bad ? skin.coralSoft : skin.seaSoft),
        const SizedBox(height: 16),
        Text(title,
            textAlign: TextAlign.center,
            style: YhType.title.copyWith(fontSize: 18, color: skin.ink)),
        if (body != null) ...[
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(body!,
                textAlign: TextAlign.center,
                style: YhType.body.copyWith(
                    fontSize: 14, height: 1.6, color: skin.ink2)),
          ),
        ],
        if (action != null) ...[
          const SizedBox(height: 20),
          // 空页面和出错时，这就是页面上最该点的按钮。
          YhButton(action!,
              onTap: onAction, expand: false, size: YhButtonSize.medium),
        ],
      ]),
    );
  }
}

class YhLoadError extends StatelessWidget {
  const YhLoadError(
      {super.key, required this.onRetry, this.title = '没能加载出来', this.body});
  final VoidCallback onRetry;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) => YhEmpty(
        icon: YhIcons.wifiSlash,
        bad: true,
        title: title,
        body: body ?? '检查一下网络，再试一次。',
        action: '重试',
        onAction: onRetry,
      );
}

/// 列表占位。
class YhListSkeleton extends StatelessWidget {
  const YhListSkeleton({super.key, this.rows = 5, this.avatar = true});
  final int rows;
  final bool avatar;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '正在加载',
        child: YhList(children: [
          for (var i = 0; i < rows; i++)
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(children: [
                if (avatar) ...[
                  const Skeleton(width: 38, height: 38, radius: 19),
                  const SizedBox(width: 13),
                ],
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Skeleton(width: 90 + (i % 3) * 26),
                        const SizedBox(height: 8),
                        Skeleton(width: 60 + (i % 2) * 30, height: 11),
                      ]),
                ),
                const Skeleton(width: 44),
              ]),
            ),
        ]),
      );
}

/// 三种状态的统一写法。
class YhAsync<T> extends StatelessWidget {
  const YhAsync(
      {super.key,
      required this.value,
      required this.builder,
      required this.onRetry,
      this.loading,
      this.errorTitle = '没能加载出来',
      this.errorBody});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback onRetry;
  final Widget? loading;
  final String errorTitle;
  final String Function(Object error)? errorBody;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnRefresh: true,
        skipError: value.hasValue,
        data: builder,
        loading: () => loading ?? const YhListSkeleton(),
        error: (e, _) => YhLoadError(
            onRetry: onRetry, title: errorTitle, body: errorBody?.call(e)),
      );
}

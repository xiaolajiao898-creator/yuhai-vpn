import 'package:flutter_riverpod/flutter_riverpod.dart';

extension Reload on WidgetRef {
  /// 重新取一次数据，等它有结果。返回有没有成功；出错时页面自己会显示重试入口。
  Future<bool> reload<T>(AutoDisposeFutureProvider<T> provider) async {
    invalidate(provider);
    try {
      await read(provider.future);
      return true;
    } catch (_) {
      return false;
    }
  }
}

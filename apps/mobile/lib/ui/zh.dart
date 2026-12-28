import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'material.dart';

/// 系统控件里要显示或读出来的几句话。只有输入框的菜单和许可页会用到，
/// 所以没有引入整套本地化包。
class _Zh extends DefaultMaterialLocalizations {
  const _Zh();
  @override
  String get copyButtonLabel => '复制';
  @override
  String get cutButtonLabel => '剪切';
  @override
  String get pasteButtonLabel => '粘贴';
  @override
  String get selectAllButtonLabel => '全选';
  @override
  String get shareButtonLabel => '分享';
  @override
  String get lookUpButtonLabel => '查询';
  @override
  String get searchWebButtonLabel => '搜索';
  @override
  String get backButtonTooltip => '返回';
  @override
  String get closeButtonLabel => '关闭';
  @override
  String get closeButtonTooltip => '关闭';
  @override
  String get modalBarrierDismissLabel => '关闭';
  @override
  String get licensesPageTitle => '开源许可';
  @override
  String get viewLicensesButtonLabel => '查看许可';
  @override
  String licensesPackageDetailText(int licenseCount) => '$licenseCount 份许可';
}

class ZhLocalizations extends LocalizationsDelegate<MaterialLocalizations> {
  const ZhLocalizations();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Zh());
  @override
  bool shouldReload(ZhLocalizations old) => false;
}

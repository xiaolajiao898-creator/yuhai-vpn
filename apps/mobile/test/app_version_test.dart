import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/app/app_version.dart';

void main() {
  test('版本号拼成「版本名+构建号」，只留可打印字符，最多 32 位', () {
    expect(formatAppVersion('1.0.5', '160'), '1.0.5+160');
    expect(formatAppVersion(' 1.0.5 ', ''), '1.0.5');
    expect(formatAppVersion('1.0.5\n', '16\u00000'), '1.0.5+160');
    expect(formatAppVersion('', ''), unknownAppVersion);
    expect(formatAppVersion('9' * 40, '1').length, 32);
  });

  test('构建号取 + 后面的数字，取不到为 0', () {
    expect(buildNumberOf('1.0.5+160'), 160);
    expect(buildNumberOf('unknown'), 0);
    expect(buildNumberOf('1.0.5+abc'), 0);
  });

  test('没有覆盖时不再冒充 1.0.0+100', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(appVersionProvider), unknownAppVersion);
    final overridden = ProviderContainer(
      overrides: [appVersionProvider.overrideWithValue('1.0.5+160')],
    );
    addTearDown(overridden.dispose);
    expect(overridden.read(appVersionProvider), '1.0.5+160');
  });
}

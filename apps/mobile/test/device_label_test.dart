import 'package:flutter_test/flutter_test.dart';
import 'package:yuhai_vpn/core/platform/device_label.dart';

void main() {
  test('设备名：有型号就用型号；以前只报了系统名的，换成能看懂的说法', () {
    expect(deviceLabel(name: 'Redmi K70', platform: 'ANDROID'), 'Redmi K70');
    expect(deviceLabel(name: 'android', model: 'Pixel 9', platform: 'ANDROID'),
        'Pixel 9');
    expect(deviceLabel(name: 'android', model: 'android', platform: 'ANDROID'),
        '安卓手机');
    expect(deviceLabel(name: 'windows', platform: 'WINDOWS'), 'Windows 电脑');
    expect(deviceLabel(name: ' ', platform: 'IOS'), 'iPhone');
    expect(deviceLabel(), '我的设备');
  });

  test('Windows 的名字和版本从系统给的一长串里取', () {
    const v11 = '"Windows 11 Pro" 10.0 (Build 22631)';
    expect(windowsName(v11), 'Windows 11');
    expect(systemVersion(v11), '10.0.22631');
    expect(windowsName('"Windows Server 2022 Datacenter" 10.0 (Build 20348)'),
        'Windows Server 2022');
    expect(windowsName('?'), 'Windows');
    expect(systemVersion('UP1A.231005.007 something'), 'UP1A.231005.007');
    expect(systemVersion('x' * 80).length, 32);
  });
}

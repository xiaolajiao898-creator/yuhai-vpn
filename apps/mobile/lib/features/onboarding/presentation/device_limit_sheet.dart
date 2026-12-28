import '../../../core/platform/device_label.dart';
import '../../../core/format.dart';
import '../../../ui/ui.dart';

/// 设备数量满了：选一台移除，这台才能登录。关掉表示这次不登录。
Future<String?> pickDeviceToRemove(
    BuildContext context, List<Map<String, dynamic>> devices,
    {int limit = 0}) {
  return showYhSheet<String>(context, builder: (sheet) {
    final skin = sheet.skin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(limit > 0 ? '$limit 台设备都用满了' : '设备数量满了',
            note: '选一台不用的移除，这台就能登录。被移除的那台会退出账户。'),
        for (final d in devices)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Pressable(
              onTap: () => Navigator.of(sheet).pop(d['id']?.toString()),
              label: '移除 ${_name(d)}，${_seen(d)}',
              radius: YhRadius.field,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                    color: skin.card2,
                    borderRadius: BorderRadius.circular(YhRadius.field)),
                child: Row(children: [
                  Icon(_desk(d) ? YhIcons.desktop : YhIcons.deviceMobile,
                      size: 24, color: skin.sea),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_name(d),
                              style: YhType.item.copyWith(color: skin.ink)),
                          Text(_seen(d),
                              style:
                                  YhType.note.copyWith(color: skin.ink2)),
                        ]),
                  ),
                  const SizedBox(width: 10),
                  Text('移除',
                      style: YhType.section
                          .copyWith(fontSize: 14, color: skin.coral)),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 8),
        YhButton('先不登录',
            kind: YhButtonKind.quiet,
            size: YhButtonSize.medium,
            onTap: () => Navigator.of(sheet).pop()),
      ],
    );
  });
}

bool _desk(Map<String, dynamic> d) =>
    const {'WINDOWS', 'MACOS', 'LINUX'}.contains('${d['platform']}'.toUpperCase());

String _name(Map<String, dynamic> d) => deviceLabel(
    name: d['display_name']?.toString(),
    model: d['model']?.toString(),
    platform: d['platform']?.toString());

String _seen(Map<String, dynamic> d) {
  final t = parseTime(d['last_seen_at']);
  return t == null ? '还没有用过' : '${agoText(t)} 用过';
}

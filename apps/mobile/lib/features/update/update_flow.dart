import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/app_tray.dart';
import '../../platform/vpn/vpn_engine.dart';
import 'update_download.dart';
import 'update_policy.dart';
import '../../ui/ui.dart';
import 'update_prompt.dart';

const updateChannel = MethodChannel('yuhai/update');

/// 启动 5 秒后查一次，之后每 12 小时再查。只在正式包里自动查，避免测试被定时器拖住。
class UpdateScheduler extends StatefulWidget {
  const UpdateScheduler(
      {super.key, required this.child, required this.navigator, this.engine});
  final Widget child;
  final VpnEngine? engine;

  /// 弹窗要挂在导航器里面。这个组件包在导航器外面，自己的 context 弹不出来。
  final GlobalKey<NavigatorState> navigator;

  @override
  State<UpdateScheduler> createState() => _UpdateSchedulerState();
}

class _UpdateSchedulerState extends State<UpdateScheduler> {
  @override
  void initState() {
    super.initState();
    if (!kReleaseMode) return;
    Future<void>.delayed(const Duration(seconds: 5), _check);
    _timer =
        Stream<void>.periodic(const Duration(hours: 12)).listen((_) => _check());
  }

  void _check() {
    final inside = widget.navigator.currentContext;
    if (mounted && inside != null) {
      checkForUpdate(inside, engine: widget.engine);
    }
  }

  StreamSubscription<void>? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> checkForUpdate(BuildContext context, {VpnEngine? engine, bool manual = false, HttpClient? client}) async {
  final platform = kIsWeb
      ? ''
      : Platform.isAndroid
          ? 'android'
          : Platform.isWindows
              ? 'windows'
              : '';
  if (platform.isEmpty) {
    if (manual && context.mounted) {
      showToast(context, '这个系统还不能在应用里升级');
    }
    return;
  }
  final int local;
  final AppReleaseInfo? answer;
  try {
    final info = await PackageInfo.fromPlatform();
    local = int.tryParse(info.buildNumber) ?? 0;
    answer = await fetchLatest(platform, client: client);
  } catch (_) {
    // 断网、服务器没回应、内容不对，都只在用户自己点的时候提示。
    if (manual && context.mounted) {
      showToast(context, '暂时查不到新版本，请稍后再试');
    }
    return;
  }
  final latest = answer;
  if (!context.mounted || latest == null) return;
  final kind = decideUpdate(localBuild: local, latest: latest);
  if (kind == UpdateKind.current) {
    if (manual) {
      showToast(context, '已经是最新版本', tone: ToastTone.good);
    }
    return;
  }
  final forced = kind == UpdateKind.forced;
  if (!context.mounted) return;
  await showYhSheet<void>(
    context,
    dismissible: !forced,
    builder: (sheet) => PopScope(
      canPop: !forced,
      child: UpdatePrompt(
        version: latest.version,
        notes: latest.notes,
        forced: forced,
        onLater: forced ? null : () => Navigator.of(sheet).pop(),
        onUpgrade: () => _upgrade(sheet, latest, engine),
      ),
    ),
  );
}

Future<AppReleaseInfo?> fetchLatest(String platform, {HttpClient? client}) async {
  final uri = Uri.parse('https://api.yhvpn.io/v1/app/latest?platform=$platform');
  if (!releaseUrlAllowed(uri)) throw const UpdateRejected('更新地址无效');
  final http = client ?? HttpClient();
  final own = client == null;
  Future<AppReleaseInfo?> read() async {
    final request = await http.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) throw const UpdateRejected('暂时无法检查更新');
    return AppReleaseInfo.parse(jsonDecode(body));
  }

  try {
    // 有的网络会让请求一直没有回音。等 12 秒就算查不到，不让人点了之后干等。
    return await read().timeout(const Duration(seconds: 12));
  } finally {
    if (own) http.close(force: true);
  }
}

Future<void> _upgrade(BuildContext context, AppReleaseInfo latest, VpnEngine? engine) async {
  final progress = ValueNotifier<double>(0);
  unawaited(showYhSheet<void>(
    context,
    dismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (_, value, __) => UpdatePrompt(
          version: latest.version,
          notes: '下载好会自动开始安装，请不要关掉 App。',
          forced: true,
          progress: value,
          onUpgrade: () {},
        ),
      ),
    ),
  ));
  try {
    final uri = Uri.parse(latest.url);
    final dir = await _updateDirectory();
    final name = releaseFileName(uri);
    final file = await downloadRelease(
      url: uri,
      sha256: latest.sha256,
      directory: dir,
      fileName: name,
      onProgress: (got, total) => progress.value = total == 0 ? 0 : got / total,
    );
    await engine?.disconnect();
    if (Platform.isWindows) {
      await Process.start(file.path, windowsInstallerArgs, mode: ProcessStartMode.detached);
      // 安装程序要换掉正在用的文件。这里自己先退出，不指望系统来关；
      // 装完由安装程序把新版本打开（见 windows/packaging/yuhai.iss 的 [Run]）。
      await Future<void>.delayed(const Duration(seconds: 1));
      try {
        await AppTray.quit();
        await Future<void>.delayed(const Duration(seconds: 2));
      } catch (_) {}
      exit(0);
    } else if (Platform.isAndroid) {
      await updateChannel.invokeMethod<void>('installApk', {'path': file.path, 'certSha256': latest.certSha256});
    }
  } on UpdateRejected catch (error) {
    if (context.mounted) showToast(context, error.message, tone: ToastTone.bad);
  } catch (_) {
    if (context.mounted) {
      showToast(context, '升级没有完成，请稍后再试', tone: ToastTone.bad);
    }
  } finally {
    progress.dispose();
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

Future<Directory> _updateDirectory() async {
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) return Directory('$local\\YuhaiVPN\\updates');
  }
  if (Platform.isAndroid) {
    final path = await updateChannel.invokeMethod<String>('updateDir');
    if (path != null && path.isNotEmpty) return Directory(path);
  }
  return Directory('${Directory.systemTemp.path}${Platform.pathSeparator}YuhaiVPN${Platform.pathSeparator}updates');
}

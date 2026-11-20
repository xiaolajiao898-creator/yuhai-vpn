import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/session_store.dart';

/// 一条连接诊断：失败时一条，连上后也一条（stage=connected），后台按线路、国家、版本算成功率。
/// 文本在交进来之前已经去掉私钥（见 redactTunnelText）。
class DiagnosticReport {
  const DiagnosticReport({
    required this.accountNo,
    required this.deviceId,
    required this.stage,
    this.errorCode = '',
    this.errorText = '',
    this.serviceState = '',
    this.logSummary = '',
    this.lineId = '',
    this.countryCode = '',
    this.elapsedMs = 0,
    required this.at,
  });

  /// 记下是哪个账户、哪台设备的：补发时换了账户就丢掉，不拿别人的会话去发。
  final String accountNo;
  final String deviceId;
  final String stage;
  final String errorCode;
  final String errorText;
  final String serviceState;
  final String logSummary;
  final String lineId;
  final String countryCode;
  final int elapsedMs;
  final DateTime at;

  bool belongsTo(Session session) =>
      session.accountNo == accountNo && session.deviceId == deviceId;

  /// 发给 POST /v1/connect/diagnostics 的请求体。补发的在日志摘要末尾注明原发生时间。
  Map<String, dynamic> body({bool queued = false}) => {
    'stage': stage,
    'error_code': errorCode,
    'error_text': errorText,
    'service_state': serviceState,
    'log_summary': queued
        ? '${logSummary.isEmpty ? '' : '$logSummary\n'}[补发] 原发生时间 ${at.toUtc().toIso8601String()}'
        : logSummary,
    if (lineId.isNotEmpty) 'line_id': lineId,
    if (countryCode.isNotEmpty) 'country_code': countryCode,
    'elapsed_ms': elapsedMs < 0 ? 0 : elapsedMs,
  };

  Map<String, dynamic> toJson() => {
    'account_no': accountNo,
    'device_id': deviceId,
    'stage': stage,
    'error_code': errorCode,
    'error_text': errorText,
    'service_state': serviceState,
    'log_summary': logSummary,
    'line_id': lineId,
    'country_code': countryCode,
    'elapsed_ms': elapsedMs,
    'at': at.toUtc().toIso8601String(),
  };

  static DiagnosticReport? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    final at = DateTime.tryParse(text('at'));
    final elapsed = raw['elapsed_ms'];
    if (at == null || text('account_no').isEmpty || text('stage').isEmpty) {
      return null;
    }
    return DiagnosticReport(
      accountNo: text('account_no'),
      deviceId: text('device_id'),
      stage: text('stage'),
      errorCode: text('error_code'),
      errorText: text('error_text'),
      serviceState: text('service_state'),
      logSummary: text('log_summary'),
      lineId: text('line_id'),
      countryCode: text('country_code'),
      elapsedMs: elapsed is int ? elapsed : 0,
      at: at,
    );
  }
}

/// 存放没发出去的诊断。测试里换成内存实现。
abstract class OutboxStorage {
  Future<String?> read();
  Future<void> write(String? value);
}

class PrefsOutboxStorage implements OutboxStorage {
  static const _key = 'yh.connect_diagnostics.outbox.v1';
  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);
  @override
  Future<void> write(String? value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, value);
    }
  }
}

typedef DiagnosticSender = Future<void> Function(
  Session session,
  Map<String, dynamic> body,
);

/// 诊断发件箱：先试着直接发；发不出去（隧道坏着、断网保护拦着、服务端限流）就存在本机，
/// 下次连上、断开恢复网络或重新打开 App 时补发。最多存 [capacity] 条、保留 [maxAge]，
/// 再多就丢最旧的。存储读写失败都不影响连接。
class DiagnosticOutbox {
  DiagnosticOutbox(
    this._storage, {
    this.capacity = 20,
    this.maxAge = const Duration(days: 3),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final OutboxStorage _storage;
  final int capacity;
  final Duration maxAge;
  final DateTime Function() _now;
  Future<void> _tail = Future<void>.value();

  /// 同一时刻只做一件事，免得两次补发把同一条发两遍或互相覆盖存储。
  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// 直接发一条；失败就放进发件箱。返回是否当场发出。
  /// 「连上了」的那条是刚连上时发的，网络正好；万一没发出去就算了，不占发件箱的位置。
  Future<bool> send(
    DiagnosticReport report,
    Session session,
    DiagnosticSender sender,
  ) async {
    try {
      await sender(session, report.body());
      return true;
    } catch (_) {
      if (report.stage == 'connected') return false;
      await _serial(() async {
        final queued = await _load();
        queued.add(report);
        await _save(queued);
      });
      return false;
    }
  }

  /// 把存着的诊断按先后补发。别的账户的、过期的直接丢；发到第一条失败就停，剩下的下次再发。
  /// 返回这次补发出去的条数。
  Future<int> flush(Session session, DiagnosticSender sender) =>
      _serial(() async {
        final queued = await _load();
        if (queued.isEmpty) return 0;
        var sent = 0;
        final rest = <DiagnosticReport>[];
        var stopped = false;
        for (final report in queued) {
          if (!report.belongsTo(session)) continue;
          if (stopped) {
            rest.add(report);
            continue;
          }
          try {
            await sender(session, report.body(queued: true));
            sent++;
          } catch (_) {
            stopped = true;
            rest.add(report);
          }
        }
        await _save(rest);
        return sent;
      });

  Future<int> pending() => _serial(() async => (await _load()).length);

  Future<List<DiagnosticReport>> _load() async {
    try {
      final raw = await _storage.read();
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final cutoff = _now().subtract(maxAge);
      return [
        for (final item in decoded)
          if (DiagnosticReport.fromJson(item) case final report?)
            if (report.at.isAfter(cutoff)) report,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<DiagnosticReport> reports) async {
    final keep = reports.length > capacity
        ? reports.sublist(reports.length - capacity)
        : reports;
    try {
      await _storage.write(
        keep.isEmpty ? null : jsonEncode([for (final r in keep) r.toJson()]),
      );
    } catch (_) {}
  }
}

final diagnosticOutboxProvider = Provider<DiagnosticOutbox>(
  (_) => DiagnosticOutbox(PrefsOutboxStorage()),
);

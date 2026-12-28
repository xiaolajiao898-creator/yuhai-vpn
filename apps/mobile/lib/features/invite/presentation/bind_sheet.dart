import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/network/api_client.dart';
import '../../../ui/ui.dart';
import '../data/invite_api.dart';
import 'invite_clipboard.dart';

/// 列表里的一句话。
String? bindSummary(InviteInfo i) => switch (i.bindStatus) {
      'BOUND' => '已绑定',
      'PAID' => '付过款，不能补填',
      'EXPIRED' => '过了期限',
      'BLOCKED' => '暂时不能填',
      'AVAILABLE' when i.acceptsBinding => null,
      _ => '还没开放',
    };

Future<void> showBindSheet(BuildContext context) =>
    showYhSheet<void>(context, builder: (_) => const _BindSheet());

/// 填好友的邀请码。每个账户只能填一次，提交前再确认一遍。
class _BindSheet extends ConsumerStatefulWidget {
  const _BindSheet();
  @override
  ConsumerState<_BindSheet> createState() => _BindSheetState();
}

class _BindSheetState extends ConsumerState<_BindSheet> {
  final _code = TextEditingController();
  var _busy = false, _confirming = false, _pasting = false, _bound = false;
  var _edits = 0;
  var _method = 'MANUAL';
  String? _error, _done, _payload, _key;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// 只在用户点了「粘贴」之后才读剪贴板。
  Future<void> _paste() async {
    if (_pasting || _busy) return;
    final edits = _edits;
    setState(() {
      _pasting = true;
      _error = null;
    });
    try {
      final text = await ref.read(inviteClipboardProvider).readText();
      if (!mounted || edits != _edits || _busy || _bound) return;
      final code = text == null ? null : parseInviteCode(text);
      setState(() {
        if (code == null) {
          _error = '剪贴板里没有邀请码，请手动输入';
        } else {
          _code.text = code;
          _method = 'CLIPBOARD';
        }
      });
    } catch (_) {
      if (mounted && edits == _edits) {
        setState(() => _error = '读不到剪贴板，请手动输入');
      }
    } finally {
      if (mounted) setState(() => _pasting = false);
    }
  }

  void _next() {
    final info = ref.read(inviteInfoProvider).valueOrNull;
    if (_busy || info?.acceptsBinding != true) return;
    final code = parseInviteCode(_code.text);
    if (code == null) {
      setState(() => _error = '邀请码是 6 位，不含 0、1、I、L、O');
      return;
    }
    if (code == info!.code.toUpperCase()) {
      setState(() => _error = '不能填自己的邀请码');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _error = null;
      _confirming = true;
    });
  }

  Future<void> _submit() async {
    final info = ref.read(inviteInfoProvider).valueOrNull;
    final code = parseInviteCode(_code.text);
    if (_busy || code == null) return;
    if (info?.acceptsBinding != true) {
      setState(() {
        _confirming = false;
        _error = '状态刚刚变了，请关掉再打开看看';
      });
      return;
    }
    // 同一个码重试时用同一个编号，服务端不会重复处理。
    final payload = '$code|$_method';
    if (_payload != payload) {
      _payload = payload;
      _key = const Uuid().v4();
    }
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(inviteApiProvider)
          .bind(code: code, method: _method, idempotencyKey: _key!);
      if (!mounted) return;
      if (!result.bound) throw StateError('Binding was not confirmed');
      setState(() {
        _bound = true;
        _done = result.description;
      });
      ref.invalidate(inviteInfoProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _error = switch (e.code) {
          40402 => '没有这个邀请码，请核对后再填',
          40903 => '这个账户已经填过邀请码了',
          40904 => '过了期限，或者已经付过款，不能再填',
          42201 => '不能填自己的邀请码',
          40304 => '现在不能填，请稍后再看',
          40901 => '上一次的请求还没结束，请关掉再打开重试',
          42901 => '试得太快了，请过一会儿再来',
          _ => '还没有确认绑上，请检查网络再试',
        };
      });
      if (const {40903, 40904, 40304}.contains(e.code)) {
        ref.invalidate(inviteInfoProvider);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _confirming = false;
          _error = '还没有确认绑上，请检查网络再试';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(inviteInfoProvider).valueOrNull;
    if (_bound) {
      return _message(
          '绑好了',
          _done?.isNotEmpty == true ? _done! : '邀请关系已经记下，以后不能改。',
          good: true);
    }
    if (info == null) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: YhSpinner(size: 26)));
    }
    if (!info.acceptsBinding) {
      final (title, body) = switch (info.bindStatus) {
        'BOUND' => ('已经绑定过了', '每个账户只能绑定一次，不能再改。'),
        'PAID' => ('不能补填了', '邀请码要在第一次付款之前填。'),
        'EXPIRED' => ('过了期限', '这个账户已经超过了补填邀请码的时间。'),
        'BLOCKED' => ('暂时不能填', '这个账户现在不符合绑定的条件。'),
        _ => ('还没开放', '开放之后，就能在这里填好友的邀请码。'),
      };
      return _message(title, body);
    }
    if (_confirming) {
      final skin = context.skin;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle('绑定这个邀请码？',
              note: info.rewardsEnabled
                  ? '每个账户只能绑一次，绑定后不能改。奖励以规则和实际发放为准。'
                  : '每个账户只能绑一次，绑定后不能改。奖励还没开放，现在只记下邀请关系。'),
          YhCard(
            color: skin.card2,
            child: Center(
              child: Text(parseInviteCode(_code.text) ?? '',
                  style: YhType.number(30,
                      weight: FontWeight.w700,
                      color: skin.ink,
                      spacing: .1)),
            ),
          ),
          const SizedBox(height: 16),
          YhButton('确定绑定', busy: _busy, onTap: _submit),
          const SizedBox(height: 10),
          YhButton('再检查一下',
              kind: YhButtonKind.quiet,
              size: YhButtonSize.medium,
              onTap: _busy ? null : () => setState(() => _confirming = false)),
        ],
      );
    }
    final end = info.bindDeadline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle('填好友的邀请码',
            note: end == null
                ? '每个账户只能填一次。'
                : '每个账户只能填一次，${dateTimeText(end)} 之前都可以填。'),
        YhField(
          key: const ValueKey('invite-bind-code'),
          label: '邀请码',
          controller: _code,
          hint: '6 位字母或数字',
          mono: true,
          filled: context.skin.card2,
          error: _error,
          enabled: !_busy,
          maxLength: 32,
          capital: TextCapitalization.characters,
          action: TextInputAction.done,
          onChanged: (_) {
            _edits++;
            setState(() {
              _method = 'MANUAL';
              _error = null;
            });
          },
          onSubmitted: (_) => _next(),
          trailing: YhLink(_pasting ? '读取中' : '粘贴',
              size: 14, onTap: _pasting ? null : _paste),
        ),
        const SizedBox(height: 18),
        YhButton('下一步',
            onTap: _code.text.trim().isEmpty ? null : _next),
      ],
    );
  }

  Widget _message(String title, String body, {bool good = false}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(title, note: body),
          YhButton('好的',
              kind: good ? YhButtonKind.primary : YhButtonKind.quiet,
              onTap: () => Navigator.of(context).pop()),
        ],
      );
}

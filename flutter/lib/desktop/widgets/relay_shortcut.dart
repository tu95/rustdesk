import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart'
    show checkUnlockPinDialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';

import 'relay_profiles.dart';

const _option = 'relay-server';
const _listKey = 'desktop-relay-profiles-v1';

class RelayShortcut extends StatelessWidget {
  const RelayShortcut({super.key});

  bool get _available =>
      !isWeb &&
      !bind.isDisableSettings() &&
      bind.mainGetBuildinOption(key: kOptionHideNetworkSetting) != 'Y' &&
      bind.mainGetBuildinOption(key: kOptionHideServerSetting) != 'Y' &&
      !isOptionFixed(_option);

  RelayProfiles _read() => RelayProfiles.load(
      bind.mainGetOptionSync(key: _option),
      bind.mainGetLocalOption(key: _listKey));

  Future<void> _open(BuildContext context) async {
    if (!context.mounted || !_available) return;
    final initial = _read();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RelayPicker(
        initial: initial,
        tr: translate,
        validateServer: (address) =>
            bind.mainTestIfValidServer(server: address, testWithProxy: true),
        save: (next) async {
          if (!_available ||
              bind.mainGetOptionSync(key: _option) != initial.active) {
            throw StateError('Network settings changed');
          }
          final oldData = bind.mainGetLocalOption(key: _listKey);
          final data = jsonEncode(next.entries);
          if (data != oldData) {
            await bind.mainSetLocalOption(key: _listKey, value: data);
            if (bind.mainGetLocalOption(key: _listKey) != data) {
              throw StateError('Relay list not saved');
            }
          }
          try {
            if (initial.active != next.active) {
              await bind.mainSetOption(key: _option, value: next.active);
              if (bind.mainGetOptionSync(key: _option) != next.active) {
                throw StateError('Relay option not saved');
              }
            }
          } catch (_) {
            if (oldData != data) {
              await bind.mainSetLocalOption(key: _listKey, value: oldData);
            }
            rethrow;
          }
          relaySettingsRevision.value++;
        },
      ),
    );
  }

  // Match the installed app's Network Settings unlock policy.
  Future<void> _unlock(BuildContext context) async {
    if (bind.mainIsInstalled()) {
      final pin = bind.mainGetUnlockPin();
      if (pin.isNotEmpty && !isUnlockPinDisabled()) {
        checkUnlockPinDialog(pin, () => _open(context));
        return;
      }
      if (!await callMainCheckSuperUserPermission()) return;
    }
    if (context.mounted) await _open(context);
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: relaySettingsRevision,
      builder: (context, _, __) {
        final profiles = _read();
        final auto = translate('Auto');
        final current = profiles.active.isEmpty
            ? auto
            : profiles.entries.firstWhere(profiles.selected).label;
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Tooltip(
            message: profiles.active.isEmpty
                ? translate('relay_picker_tip')
                : profiles.active,
            child: OutlinedButton(
              onPressed: () => _unlock(context),
              child: Row(children: [
                const Icon(Icons.dns_outlined, size: 16),
                const SizedBox(width: 8),
                Flexible(
                    child: Text(translate('Relay Server'),
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(current,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
                const Icon(Icons.arrow_drop_down, size: 18),
              ]),
            ),
          ),
        );
      },
    );
  }
}

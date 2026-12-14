import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart'
    show checkUnlockPinDialog;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';

import 'relay_book.dart';
import 'relay_profiles.dart';

const _bookKey = 'desktop-peer-relays-v2';

bool get relayAvailable =>
    isDesktop &&
    !isWeb &&
    !bind.isDisableSettings() &&
    bind.mainGetBuildinOption(key: kOptionHideNetworkSetting) != 'Y' &&
    bind.mainGetBuildinOption(key: kOptionHideServerSetting) != 'Y' &&
    !isOptionFixed('relay-server') &&
    !isOptionFixed(_bookKey);

RelayBook? _cached;
bool _damaged = false;

RelayBook get _book {
  if (_cached != null) return _cached!;
  try {
    return _cached = RelayBook.load(bind.mainGetLocalOption(key: _bookKey),
        legacy: bind.mainGetLocalOption(key: 'desktop-relay-profiles-v1'),
        native: bind.mainGetOptionSync(key: 'relay-server'));
  } catch (_) {
    _damaged = true;
    return _cached = RelayBook([], {});
  }
}

// Serialize read/modify/write operations, including two quick connect clicks.
Future<void> _tail = Future.value();
Future<void> _update(RelayBook Function(RelayBook) change) {
  final operation = _tail.then((_) async {
    final before = _book;
    if (_damaged || !relayAvailable) {
      throw StateError('Relay settings unavailable');
    }
    final next = change(before);
    if (identical(next, before)) return;
    final data = next.encode();
    if (data != before.encode() ||
        bind.mainGetLocalOption(key: _bookKey).isEmpty) {
      await bind.mainSetLocalOption(key: _bookKey, value: data);
      if (bind.mainGetLocalOption(key: _bookKey) != data) {
        throw StateError('Relay settings not saved');
      }
    }
    _cached = next;
    relaySettingsRevision.value++;
  });
  _tail = operation.catchError((Object _) {});
  return operation;
}

Future<void> rememberFirstRelay(String raw) async {
  if (!relayAvailable) return;
  final id = relayPeerId(raw);
  if (id.isEmpty || _book.peers.containsKey(id)) return;
  final known = await bind.mainPeerExists(id: id);
  await _update((book) => book.firstConnection(id, known: known));
}

Future<void> forgetPeerRelays(Iterable<String> ids) async {
  if (!relayAvailable) return;
  try {
    await _update((book) => book.forget(ids));
  } catch (_) {
    showToast(translate('Failed'));
  }
}

String relayLabel(String? id) => _book.label(id, translate('relay_none'));

Future<void> _open(BuildContext context, String? id) async {
  if (!context.mounted || !relayAvailable) return;
  final original = _book;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => RelayPicker(
      initial: original.picker(id),
      peerId: id == null ? null : relayPeerId(id),
      tr: translate,
      validateServer: (address) =>
          bind.mainTestIfValidServer(server: address, testWithProxy: true),
      save: (next) => _update((book) {
        if (!identical(book, original)) throw StateError('Relay list changed');
        return book.select(id, next);
      }),
    ),
  );
}

// Preserve the installed app's Network Settings unlock policy.
Future<void> chooseRelay(BuildContext context, [String? id]) async {
  if (!relayAvailable) return;
  if (bind.mainIsInstalled()) {
    final pin = bind.mainGetUnlockPin();
    if (pin.isNotEmpty && !isUnlockPinDisabled()) {
      checkUnlockPinDialog(pin, () => _open(context, id));
      return;
    }
    if (!await callMainCheckSuperUserPermission()) return;
  }
  if (context.mounted) await _open(context, id);
}

class RelayShortcut extends StatelessWidget {
  final String? peerId;
  const RelayShortcut({super.key, this.peerId});

  @override
  Widget build(BuildContext context) {
    if (!relayAvailable) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: relaySettingsRevision,
      builder: (context, _, __) {
        final address = _book.choice(peerId);
        final label = relayLabel(peerId);
        final tooltip = address.isEmpty ? translate('relay_none_tip') : address;
        if (peerId != null) {
          return RelayBadge(
            label: label,
            tooltip: tooltip,
            selected: address.isNotEmpty,
            onTap: () => chooseRelay(context, peerId),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Tooltip(
            message: translate('relay_first_tip'),
            child: OutlinedButton(
              onPressed: () => chooseRelay(context),
              child: Row(children: [
                const Icon(Icons.dns_outlined, size: 16),
                const SizedBox(width: 8),
                Flexible(
                    child: Text(translate('relay_first'),
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(label,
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

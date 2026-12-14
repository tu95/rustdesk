import 'dart:convert';

import 'relay_profiles.dart';

// Keep the ID server namespace, drop display formatting and never store a
// connection URL's query (which can include a server key).
String relayPeerId(String raw) {
  final compact = raw.split('?').first.replaceAll(RegExp(r'\s'), '');
  final parts = compact.split('@');
  final id = parts.first.replaceFirst(RegExp(r'[/\\]r$'), '');
  if (id.isEmpty) return '';
  return parts.length > 1 ? '$id@${parts[1]}' : id;
}

/// A single serialized value keeps the shared node list and bindings in sync.
/// An empty entry is an explicit choice of no preferred relay.
class RelayBook {
  final List<RelayProfile> profiles;
  final Map<String, String> peers;
  final String pending;

  RelayBook(this.profiles, this.peers, [this.pending = '']);

  factory RelayBook.load(String raw, {String legacy = '', String native = ''}) {
    if (raw.isEmpty) {
      return RelayBook(RelayProfiles.load(native, legacy).entries, {});
    }
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final profiles =
        RelayProfiles.load('', jsonEncode(data['profiles'])).entries;
    final peers = Map<String, String>.from(data['peers'] as Map);
    final nodes = profiles.map((e) => e.address).toSet();
    peers.updateAll((_, v) => nodes.contains(v) ? v : '');
    return RelayBook(profiles, peers);
  }

  // The one-shot selection only lives in the main window.
  String encode() => jsonEncode({'profiles': profiles, 'peers': peers});

  String choice(String? peer) =>
      peer == null ? pending : peers[relayPeerId(peer)] ?? '';

  String label(String? peer, String none) {
    final address = choice(peer);
    for (final entry in profiles) {
      if (entry.address == address) return entry.label;
    }
    return none;
  }

  RelayProfiles picker(String? peer) => RelayProfiles(choice(peer), profiles);

  RelayBook select(String? peer, RelayProfiles next) {
    final bindings = {...peers};
    var draft = pending;
    // A single picker operation edits one entry in place or removes it.
    for (var i = 0; i < profiles.length; i++) {
      final old = profiles[i].address;
      if (next.entries.any((p) => p.address == old)) continue;
      final value =
          next.entries.length == profiles.length ? next.entries[i].address : '';
      bindings.updateAll((_, v) => v == old ? value : v);
      if (draft == old) draft = value;
    }
    if (peer == null) {
      draft = next.active;
    } else {
      bindings[relayPeerId(peer)] = next.active;
    }
    return RelayBook(next.entries, bindings, draft);
  }

  RelayBook firstConnection(String input, {required bool known}) {
    final id = relayPeerId(input);
    if (id.isEmpty || known || peers.containsKey(id)) return this;
    return RelayBook(profiles, {...peers, id: pending});
  }

  RelayBook forget(Iterable<String> ids) {
    final next = {...peers};
    for (final id in ids) {
      next.remove(relayPeerId(id));
    }
    if (next.length == peers.length) return this;
    return RelayBook(profiles, next, pending);
  }
}

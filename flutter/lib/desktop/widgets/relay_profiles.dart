import 'dart:convert';

import 'package:flutter/material.dart';

class RelayProfile {
  final String address;
  final String name;
  const RelayProfile(this.address, [this.name = '']);

  String get label => name.isEmpty ? address : name;
  String get id => address.toLowerCase();

  Map<String, String> toJson() => {'address': address, 'name': name};
}

/// The native option is authoritative. Include an existing Settings entry
/// without writing anything until the user actually changes the selection.
class RelayProfiles {
  final String active;
  final List<RelayProfile> entries;

  RelayProfiles(this.active, this.entries);

  factory RelayProfiles.load(String active, String data) {
    final profiles = <String, RelayProfile>{};
    if (data.isNotEmpty) {
      try {
        final list = jsonDecode(data);
        if (list is List) {
          for (final item in list) {
            if (item is! Map || item['address'] is! String) continue;
            final address = (item['address'] as String).trim();
            if (address.isEmpty) continue;
            final name = item['name'];
            final entry = RelayProfile(address, name is String ? name : '');
            profiles[entry.id] = entry;
          }
        }
      } on FormatException {
        // A damaged local list must never reset the network option.
      }
    }
    if (active.isNotEmpty) {
      profiles.putIfAbsent(active.toLowerCase(), () => RelayProfile(active));
    }
    return RelayProfiles(active, profiles.values.toList());
  }

  bool selected(RelayProfile entry) => entry.id == active.toLowerCase();

  String? validate(String address, RelayProfile? original) {
    if (address.isEmpty || address.contains(RegExp(r'[\s/@?#\\]'))) {
      return 'Invalid format';
    }
    if (entries.any((e) => e != original && e.id == address.toLowerCase())) {
      return 'Already exists';
    }
    // RustDesk also accepts bare IPv6. Native validation handles DNS and proxies.
    if (address.startsWith('[') || ':'.allMatches(address).length == 1) {
      final port = address.split(':').last;
      if (!RegExp(r'^[0-9]{1,5}$').hasMatch(port) ||
          int.parse(port) < 1 ||
          int.parse(port) > 65535) {
        return 'Invalid port';
      }
    }
    return null;
  }

  RelayProfiles edit(RelayProfile? original, RelayProfile? replacement) {
    final next = [...entries];
    if (original == null) {
      next.add(replacement!);
    } else if (replacement == null) {
      next.remove(original);
    } else {
      next[next.indexOf(original)] = replacement;
    }
    final change = original == null || selected(original);
    return RelayProfiles(change ? replacement?.address ?? '' : active, next);
  }
}

typedef RelayText = String Function(String);

class RelayPicker extends StatefulWidget {
  final RelayProfiles initial;
  final String? peerId;
  final RelayText tr;
  final Future<String> Function(String) validateServer;
  final Future<void> Function(RelayProfiles) save;

  const RelayPicker({
    super.key,
    required this.initial,
    this.peerId,
    required this.tr,
    required this.validateServer,
    required this.save,
  });

  @override
  State<RelayPicker> createState() => _RelayPickerState();
}

class _RelayPickerState extends State<RelayPicker> {
  late final profiles = widget.initial;
  RelayText get tr => widget.tr;
  bool busy = false;
  String? error;

  Future<void> commit(RelayProfiles next) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.save(next);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = tr('Failed');
        });
      }
    }
  }

  Future<void> edit([RelayProfile? original]) async {
    final entry = await showDialog<RelayProfile>(
      context: context,
      builder: (_) => _RelayEditor(
        picker: widget,
        original: original,
      ),
    );
    if (mounted && entry != null) await commit(profiles.edit(original, entry));
  }

  Future<void> remove(RelayProfile entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Confirm Delete')),
        content: Text([
          entry.label,
          if (entry.name.isNotEmpty) entry.address,
          tr('relay_delete_active_tip')
        ].join('\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (mounted && confirmed == true) await commit(profiles.edit(entry, null));
  }

  Widget row(RelayProfile entry) {
    final auto = entry.address.isEmpty;
    final selected = profiles.selected(entry);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      selected: selected,
      leading:
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off),
      title: Text(auto ? tr('relay_none') : entry.label,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: entry.name.isEmpty
          ? null
          : Text(entry.address, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: () => selected
          ? Navigator.pop(context)
          : commit(RelayProfiles(entry.address, profiles.entries)),
      trailing: auto || widget.peerId != null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: tr('Edit'),
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: () => edit(entry)),
              IconButton(
                  tooltip: tr('Delete'),
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => remove(entry)),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.peerId == null
            ? tr('relay_first')
            : "${tr('Relay Server')} · ${widget.peerId}"),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: AbsorbPointer(
            absorbing: busy,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  tr(widget.peerId == null
                      ? 'relay_first_tip'
                      : 'relay_picker_tip'),
                  style: Theme.of(context).textTheme.bodySmall),
              row(const RelayProfile('')),
              for (final entry in profiles.entries) row(entry),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(tr('Close'))),
          ElevatedButton.icon(
              onPressed: busy ? null : () => edit(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add'))),
        ],
      );
}

class _RelayEditor extends StatefulWidget {
  final RelayPicker picker;
  final RelayProfile? original;
  const _RelayEditor({required this.picker, required this.original});

  @override
  State<_RelayEditor> createState() => _RelayEditorState();
}

class _RelayEditorState extends State<_RelayEditor> {
  late String address = widget.original?.address ?? '';
  late String name = widget.original?.name ?? '';
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (busy) return;
    final value = address.trim();
    final picker = widget.picker;
    final invalid = picker.initial.validate(value, widget.original);
    if (invalid != null) {
      setState(() => error = picker.tr(invalid));
      return;
    }
    setState(() => busy = true);
    String message;
    try {
      message = await picker.validateServer(value);
    } catch (_) {
      message = 'Failed';
    }
    if (!mounted) return;
    if (message.isEmpty) {
      Navigator.pop(context, RelayProfile(value, name.trim()));
    } else {
      setState(() {
        error = picker.tr(message);
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.picker.tr;
    final apply = widget.original == null ||
        widget.picker.initial.selected(widget.original!);
    return AlertDialog(
      title: Text(tr('Relay Server')),
      scrollable: true,
      content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              enabled: !busy,
              initialValue: name,
              maxLength: 48,
              decoration: InputDecoration(
                  labelText: tr('Name'),
                  hintText: tr('relay_name_hint'),
                  counterText: ''),
              onChanged: (v) => name = v,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextFormField(
              autofocus: true,
              enabled: !busy,
              initialValue: address,
              maxLength: 300,
              decoration: InputDecoration(
                  labelText: tr('Relay Server'),
                  hintText: 'relay.example.com:21117',
                  errorText: error,
                  errorMaxLines: 3,
                  counterText: ''),
              onChanged: (v) => address = v,
              onFieldSubmitted: (_) => submit(),
            ),
            if (busy) const LinearProgressIndicator(),
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        ElevatedButton(
            onPressed: busy ? null : submit,
            child: Text(tr(apply ? 'relay_save_apply' : 'Save'))),
      ],
    );
  }
}

class RelayBadge extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  const RelayBadge(
      {super.key,
      required this.label,
      required this.tooltip,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected ? colors.primary : colors.onSurface.withAlpha(173);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withAlpha(selected ? 28 : 15),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(children: [
              Icon(selected ? Icons.dns_outlined : Icons.remove_circle_outline,
                  size: 13, color: color),
              const SizedBox(width: 5),
              Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: color))),
              Icon(Icons.expand_more, size: 15, color: color),
            ]),
          ),
        ),
      ),
    );
  }
}

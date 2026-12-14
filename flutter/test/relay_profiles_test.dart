import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/relay_profiles.dart';
import 'package:flutter_hbb/desktop/widgets/relay_book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('empty by default, native settings survive a damaged list', () {
    expect(RelayProfiles.load('', '').entries, isEmpty);
    final current = RelayProfiles.load('old:21117', '{');
    expect(current.entries.single.address, 'old:21117');
    expect(current.selected(current.entries.single), isTrue);
  });

  test('save, reload, edit inactive, edit active, remove and restore auto', () {
    const a = RelayProfile('a:21117', 'East');
    const b = RelayProfile('b', 'West');
    final saved = RelayProfiles.load('', '').edit(null, a).edit(null, b);
    final loaded = RelayProfiles.load(saved.active, jsonEncode(saved.entries));
    expect(loaded.active, 'b');
    expect(loaded.entries.first.label, 'East');
    final changed = loaded.edit(loaded.entries.first, const RelayProfile('c'));
    expect(changed.active, 'b');
    final edited = changed.edit(changed.entries.last, const RelayProfile('d'));
    expect(edited.active, 'd');
    final removed = edited.edit(edited.entries.last, null);
    expect(removed.active, '');
    expect(removed.entries.single.address, 'c');
  });

  test('validate format, ports, DNS names, IPv6 and duplicates', () {
    final model = RelayProfiles.load('hk:21117', '');
    for (final v in [
      '',
      ' ',
      'https://host',
      'a:0',
      'a:65536',
      'a:',
      'a:abc',
      'user@host',
      'HK:21117'
    ]) {
      expect(model.validate(v, null), isNotNull, reason: v);
    }
    for (final v in [
      'relay.example.com',
      'localhost:1',
      '[::1]:65535',
      '::1',
      '127.0.0.1:21117'
    ]) {
      expect(model.validate(v, null), isNull, reason: v);
    }
    expect(model.validate('hk:21117', model.entries.single), isNull);
  });

  Future<void> open(WidgetTester tester, RelayProfiles model,
      Future<void> Function(RelayProfiles) save) async {
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => RelayPicker(
                            initial: model,
                            tr: (s) => s,
                            validateServer: (s) async =>
                                s == 'bad' ? 'Invalid format' : '',
                            save: save)),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('add validates with native callback then activates',
      (tester) async {
    RelayProfiles? saved;
    await open(tester, RelayProfiles.load('', ''), (next) async {
      saved = next;
    });
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '  Tokyo  ');
    await tester.enterText(find.byType(TextFormField).last, 'bad');
    await tester.tap(find.text('relay_save_apply'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid format'), findsOneWidget);
    expect(saved, isNull);
    await tester.enterText(find.byType(TextFormField).last, ' foo:21117 ');
    await tester.tap(find.text('relay_save_apply'));
    await tester.pumpAndSettle();
    expect(saved!.active, 'foo:21117');
    expect(saved!.entries.single.name, 'Tokyo');
    expect(find.byType(RelayPicker), findsNothing);
  });

  testWidgets('switch, auto and confirmed deletion', (tester) async {
    RelayProfiles saved =
        RelayProfiles.load('east', '').edit(null, const RelayProfile('west'));
    Future<void> save(RelayProfiles next) async {
      saved = next;
    }

    await open(tester, saved, save);
    await tester.tap(find.text('east'));
    await tester.pumpAndSettle();
    expect(saved.active, 'east');
    await open(tester, saved, save);
    await tester.tap(find.text('relay_none'));
    await tester.pumpAndSettle();
    expect(saved.active, '');
    expect(saved.entries, hasLength(2));
    await open(tester, saved, save);
    await tester.tap(find.byTooltip('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(saved.entries.single.address, 'west');
  });
  const east = RelayProfile('east.example:21117', 'Tokyo');
  const west = RelayProfile('west.example', 'Paris');
  RelayBook fresh() => RelayBook([east, west], {});

  test('first use binds one ID, persists on restart, never changes known peers',
      () {
    var b = fresh().select(null, RelayProfiles(east.address, fresh().profiles));
    expect(b.firstConnection('old', known: true), same(b));
    b = b.firstConnection('123 456/r', known: false);
    expect(b.pending, '');
    expect(b.label('123456', '-'), 'Tokyo');
    b = b.select(null, RelayProfiles(west.address, b.profiles));
    b = b.firstConnection('123456', known: false);
    expect(b.pending, west.address);
    b = b.firstConnection('222', known: false);
    b = RelayBook.load(b.encode());
    expect(b.label('123456', '-'), 'Tokyo');
    expect(b.label('222', '-'), 'Paris');
    expect(b.pending, '');
    b = b.select('222', RelayProfiles('', b.profiles));
    b = RelayBook.load(b.encode());
    expect(b.choice('222'), '');
    expect(b.choice('123456'), east.address);
    expect(b.forget(['123 456']).peers.containsKey('123456'), isFalse);
  });

  test(
      'server namespace, no query persistence, migration without bulk assignment',
      () {
    final b = RelayBook.load('',
        legacy: jsonEncode([east, west]), native: east.address);
    expect(b.peers, isEmpty);
    expect(b.pending, '');
    final bound = b.select(
        '123/r@one?key=ignore', RelayProfiles(east.address, b.profiles));
    expect(bound.choice('123@one'), east.address);
    expect(bound.choice('123@two'), '');
    expect(bound.choice('123'), '');
    expect(bound.encode(), isNot(contains('ignore')));
  });

  test('renaming, changing and deleting nodes update only their users', () {
    var b = RelayBook([east, west],
        {'a': east.address, 'b': east.address, 'c': west.address});
    const changed = RelayProfile('other', 'Osaka');
    b = b.select(null, b.picker(null).edit(east, changed));
    expect(b.label('a', '-'), 'Osaka');
    expect(b.choice('b'), changed.address);
    expect(b.choice('c'), west.address);
    b = b.select(null, b.picker(null).edit(changed, null));
    expect(b.choice('a'), '');
    expect(b.choice('b'), '');
    expect(b.choice('c'), west.address);
    expect(RelayBook.load(b.encode()).peers, b.peers);
  });

  testWidgets(
      'compact card opens per-device list and saves without touching others',
      (tester) async {
    var b = RelayBook([east, west], {'a': east.address, 'b': west.address});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, refresh) => Center(
                    child: SizedBox(
                        width: 106,
                        height: 22,
                        child: RelayBadge(
                            label: b.label('a', 'None'),
                            tooltip: b.choice('a'),
                            selected: b.choice('a').isNotEmpty,
                            onTap: () => showDialog<void>(
                                context: context,
                                builder: (_) => RelayPicker(
                                    peerId: 'a',
                                    initial: b.picker('a'),
                                    tr: (s) => s,
                                    validateServer: (_) async => '',
                                    save: (next) async {
                                      refresh(() {
                                        b = b.select('a', next);
                                      });
                                    })))))))));
    await tester.tap(find.text('Tokyo'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsNothing);
    expect(find.text('Relay Server · a'), findsOneWidget);
    await tester.tap(find.text('relay_none'));
    await tester.pumpAndSettle();
    expect(find.text('None'), findsOneWidget);
    expect(b.choice('a'), '');
    expect(b.choice('b'), west.address);
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paris'));
    await tester.pumpAndSettle();
    expect(find.text('Paris'), findsOneWidget);
    expect(b.choice('a'), west.address);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/relay_profiles.dart';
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
    await tester.tap(find.text('Auto'));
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
}

import 'dart:async';
import 'dart:io';

import 'package:dhara/core/app_info.dart';
import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/core/settings/settings_controller.dart';
import 'package:dhara/features/settings/ui/settings_screen.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/update/update_checker.dart';
import 'package:dhara/features/update/update_controller.dart';
import 'package:dhara/features/update/update_notice.dart';
import 'package:dhara/theme/scale.dart';
import 'package:dhara/widgets/chips.dart';
import 'package:dhara/widgets/logo.dart';
import 'package:dhara/widgets/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_app.dart';
import '../../../support/update_notices.dart';

final _page = find.byKey(const Key('settings'));

Future<void> _boot(
  WidgetTester tester,
  KeyValueStore store, {
  bool devTools = true,
  UpdateController? updates,
  SyncController? sync,
}) async {
  tester.view
    ..physicalSize = const Size(1280, 720)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      settings: store,
      devTools: devTools,
      updates: updates,
      sync: sync,
    ).app,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('rail-settings')));
  await tester.pumpAndSettle();
}

/// Brings [target] into view and clicks it.
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

bool _on(WidgetTester tester, String key) =>
    tester.widget<DharaSwitch>(find.byKey(Key(key))).value;

void main() {
  testWidgets('shows its parts, and only settings that do something', (
    tester,
  ) async {
    await _boot(tester, MemoryKeyValueStore());

    expect(find.byType(SettingsScreen), findsOneWidget);
    for (final group in SettingsGroup.values) {
      expect(
        find.byKey(Key('settings-group-${group.name}'), skipOffstage: false),
        findsOneWidget,
      );
    }
    // Not built yet, so not offered.
    // Everything the prototype's Settings offered is there now.
    for (final row in [
      'Preferred quality',
      'Default subtitles',
      'Buffer size',
    ]) {
      expect(find.text(row, skipOffstage: false), findsOneWidget);
    }
  });

  testWidgets('a production build leaves out the part that leads to the '
      'tools, in the page and in the list beside it', (tester) async {
    await _boot(tester, MemoryKeyValueStore(), devTools: false);

    for (final group in SettingsGroup.values) {
      final there = group.devOnly ? findsNothing : findsOneWidget;
      expect(
        find.byKey(Key('settings-group-${group.name}'), skipOffstage: false),
        there,
        reason: group.name,
      );
      expect(
        find.byKey(Key('settings-nav-${group.name}')),
        there,
        reason: group.name,
      );
    }
    expect(SettingsGroup.library.devOnly, isTrue);

    // A part that is left out is not looked for when another is shown.
    await _tap(tester, find.byKey(const Key('settings-nav-about')));
    expect(tester.takeException(), isNull);
  });

  group('updates', () {
    String hint(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('set-updates'), skipOffstage: false),
            matching: find.byType(Text, skipOffstage: false),
          ),
        )
        .map((text) => text.data)
        .join(' | ');

    testWidgets('a build that cannot ask for them says that it never '
        'updates itself', (tester) async {
      for (final devTools in [true, false]) {
        await _boot(tester, MemoryKeyValueStore(), devTools: devTools);
        expect(
          find.byKey(const Key('set-updates'), skipOffstage: false),
          findsNothing,
        );
        expect(
          find.byKey(const Key('set-check-updates'), skipOffstage: false),
          findsNothing,
        );
        expect(
          find.textContaining('never updates itself', skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.textContaining('asks for updates', skipOffstage: false),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a build that can says what it knows, and Check now asks', (
      tester,
    ) async {
      final store = MemoryKeyValueStore();
      final checker = FakeUpdateChecker(
        answers: [
          updateNoticeText(version: '1.1.0'),
          updateNoticeText(version: '7.8.9'),
          UpdateAskProblem.unreachable,
        ],
      );
      final updates = UpdateController(
        checker: checker,
        settings: store,
        current: AppVersion.parse(dharaVersion)!,
      );
      addTearDown(updates.dispose);
      await _boot(tester, store, devTools: false, updates: updates);

      // Nothing was asked by opening the page.
      expect(checker.asked, 0);
      expect(hint(tester), contains('asks once a day'));
      expect(
        find.textContaining(
          'the one address this copy asks for updates',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('never updates itself', skipOffstage: false),
        findsNothing,
      );

      final check = find.byKey(const Key('set-check-updates'));
      await _tap(tester, check);
      expect(checker.asked, 1);
      expect(hint(tester), contains('is the newest version. Asked just now.'));

      await _tap(tester, check);
      expect(checker.asked, 2);
      expect(
        hint(tester),
        contains('Version 7.8.9 is available; this copy is $dharaVersion.'),
      );

      // An asking that fails leaves what is known.
      await _tap(tester, check);
      expect(checker.asked, 3);
      expect(hint(tester), contains('Version 7.8.9 is available'));
    });

    testWidgets('while it asks, the button waits', (tester) async {
      final gate = Completer<void>();
      final store = MemoryKeyValueStore();
      final checker = FakeUpdateChecker(answers: [UpdateAskProblem.notSigned])
        ..hold = gate.future;
      final updates = UpdateController(
        checker: checker,
        settings: store,
        current: AppVersion.parse(dharaVersion)!,
      );
      addTearDown(updates.dispose);
      await _boot(tester, store, devTools: false, updates: updates);

      final check = find.byKey(const Key('set-check-updates'));
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pump();
      expect(hint(tester), contains('Asking whether a newer version exists'));
      await tester.tap(check, warnIfMissed: false);
      await tester.pump();
      expect(checker.asked, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(hint(tester), contains('not signed by whoever made this copy'));
    });
  });

  group('sync between PCs', () {
    String hint(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('set-sync'), skipOffstage: false),
            matching: find.byType(Text, skipOffstage: false),
          ),
        )
        .map((text) => text.data)
        .join(' | ');

    /// What syncs, with a folder picker that gives [picks] and notes that
    /// it was asked. It is never told to sync here: that reads files.
    (SyncController, List<int>) syncer(
      KeyValueStore settings, {
      String? picks,
    }) {
      final asked = <int>[];
      final db = LibraryDb.inMemory();
      addTearDown(db.close);
      final sync = SyncController(
        library: LocalLibrary(db),
        settings: settings,
        sources: SourceStore(starter: const []),
        pickFolder: () async {
          asked.add(1);
          return picks;
        },
      );
      addTearDown(sync.dispose);
      return (sync, asked);
    }

    testWidgets('is off until a folder is named, and says what it would '
        'mean', (tester) async {
      final (sync, asked) = syncer(MemoryKeyValueStore());
      await _boot(tester, MemoryKeyValueStore(), sync: sync);

      expect(hint(tester), contains('Off. Name a folder'));
      expect(
        hint(tester),
        contains('What you watched then lies in that folder.'),
      );
      expect(
        find.byKey(const Key('set-sync-now'), skipOffstage: false),
        findsNothing,
      );
      expect(
        find.byKey(const Key('set-sync-stop'), skipOffstage: false),
        findsNothing,
      );

      // The picker is opened; picking nothing leaves it off.
      await _tap(tester, find.byKey(const Key('set-sync-choose')));
      expect(asked, hasLength(1));
      expect(sync.folder, isNull);
      expect(hint(tester), contains('Off.'));
    });

    testWidgets('with a folder it says where, and Stop switches it off', (
      tester,
    ) async {
      final settings = MemoryKeyValueStore({
        SyncController.folderKey: r'G:\My Drive\Dhara',
      });
      final (sync, _) = syncer(settings);
      await _boot(tester, MemoryKeyValueStore(), sync: sync);

      expect(hint(tester), contains(r'G:\My Drive\Dhara. Not synced yet.'));
      for (final key in const [
        'set-sync-now',
        'set-sync-choose',
        'set-sync-stop',
      ]) {
        expect(find.byKey(Key(key), skipOffstage: false), findsOneWidget);
      }

      await _tap(tester, find.byKey(const Key('set-sync-stop')));
      expect(sync.folder, isNull);
      expect(settings.getString(SyncController.folderKey), isNull);
      expect(hint(tester), contains('Off.'));
      expect(
        find.byKey(const Key('set-sync-stop'), skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('both builds have it, in the page and in the list beside '
        'it', (tester) async {
      for (final devTools in [true, false]) {
        await _boot(tester, MemoryKeyValueStore(), devTools: devTools);
        expect(
          find.byKey(const Key('settings-group-sync'), skipOffstage: false),
          findsOneWidget,
        );
        expect(find.byKey(const Key('settings-nav-sync')), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('shows what was saved before', (tester) async {
    await _boot(
      tester,
      MemoryKeyValueStore({
        'player.seekBackSeconds': 15,
        'player.autoplayNext': 0,
        'player.subtitleScalePercent': 130,
        'look.rotateFeatured': 0,
        'look.reduceMotion': 1,
      }),
    );

    expect(_on(tester, 'set-autoplay'), isFalse);
    expect(_on(tester, 'set-rotate'), isFalse);
    expect(_on(tester, 'set-reduce-motion'), isTrue);
    expect(
      tester.widget<Text>(find.byKey(const Key('set-subtitle-value'))).data,
      '130%',
    );
  });

  testWidgets('a seek step is picked from the presets or typed in, each '
      'direction by itself', (tester) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);

    await _tap(tester, find.byKey(const Key('step-back-5')));
    expect(store.getInt('player.seekBackSeconds'), 5);
    expect(store.getInt('player.seekForwardSeconds'), isNull);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('step-forward-custom')),
        matching: find.byType(TextField),
      ),
      '45',
    );
    await tester.pumpAndSettle();
    expect(store.getInt('player.seekForwardSeconds'), 45);
    expect(store.getInt('player.seekBackSeconds'), 5);
  });

  testWidgets('the switches and the subtitle size are saved as they change', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);

    await _tap(tester, find.byKey(const Key('set-autoplay')));
    expect(_on(tester, 'set-autoplay'), isFalse);
    expect(store.getInt('player.autoplayNext'), 0);

    await _tap(tester, find.byKey(const Key('set-subtitle-more')));
    await _tap(tester, find.byKey(const Key('set-subtitle-more')));
    await _tap(tester, find.byKey(const Key('set-subtitle-less')));
    expect(store.getInt('player.subtitleScalePercent'), 110);
    expect(
      tester.widget<Text>(find.byKey(const Key('set-subtitle-value'))).data,
      '110%',
    );

    await _tap(tester, find.byKey(const Key('set-rotate')));
    expect(store.getInt('look.rotateFeatured'), 0);
    await _tap(tester, find.byKey(const Key('set-rotate')));
    expect(store.getInt('look.rotateFeatured'), 1);
  });

  testWidgets('the logo is picked from its drawings, and the title bar '
      'shows the one chosen', (tester) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);
    DharaLogoStyle inTitleBar() => DharaLogoStyle.values.singleWhere(
      (style) => find
          .descendant(
            of: find.byKey(const Key('shell-brand')),
            matching: find.byKey(ValueKey(style)),
          )
          .evaluate()
          .isNotEmpty,
    );
    bool chosen(DharaLogoStyle style) => tester
        .widget<Pressable>(find.byKey(Key('set-logo-${style.name}')))
        .selected!;

    for (final style in DharaLogoStyle.values) {
      expect(
        find.byKey(Key('set-logo-${style.name}'), skipOffstage: false),
        findsOneWidget,
      );
    }
    expect(inTitleBar(), DharaLogoStyle.darkWater);
    expect(chosen(DharaLogoStyle.darkWater), isTrue);

    await _tap(tester, find.byKey(const Key('set-logo-darkRounded')));

    expect(store.getString('look.logo'), 'darkRounded');
    expect(chosen(DharaLogoStyle.darkRounded), isTrue);
    expect(chosen(DharaLogoStyle.darkWater), isFalse);
    expect(inTitleBar(), DharaLogoStyle.darkRounded);
  });

  testWidgets('the preferred quality is picked from four choices', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);
    final pills = find.byKey(const Key('set-quality'));
    PreferredQuality selected() =>
        tester.widget<SegmentedPills<PreferredQuality>>(pills).selected;
    expect(selected(), PreferredQuality.best);
    for (final label in ['Auto (best)', '4K', '1080p', '720p']) {
      expect(
        find.descendant(of: pills, matching: find.text(label)),
        findsOneWidget,
      );
    }

    await _tap(
      tester,
      find.descendant(of: pills, matching: find.text('1080p')),
    );

    expect(selected(), PreferredQuality.fullHd);
    expect(store.getInt('player.preferredQualityHeight'), 1080);
  });

  testWidgets('the languages a video starts in are picked and saved', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);
    final subtitles = find.byKey(const Key('set-subtitles'));
    final audio = find.byKey(const Key('set-audio'));
    expect(
      tester.widget<SegmentedPills<SubtitleLanguage>>(subtitles).selected,
      SubtitleLanguage.english,
    );
    expect(
      tester.widget<SegmentedPills<AudioLanguage>>(audio).selected,
      AudioLanguage.original,
    );

    await _tap(
      tester,
      find.descendant(of: subtitles, matching: find.text('Off')),
    );
    await _tap(
      tester,
      find.descendant(of: audio, matching: find.text('Bangla')),
    );

    expect(store.getString('player.subtitleLanguage'), 'off');
    expect(store.getString('player.audioLanguage'), 'bangla');
    expect(
      tester.widget<SegmentedPills<AudioLanguage>>(audio).selected,
      AudioLanguage.bangla,
    );
  });

  testWidgets('buffer size and hardware decoding are saved as they change', (
    tester,
  ) async {
    final store = MemoryKeyValueStore({'player.bufferMegabytes': 450});
    await _boot(tester, store);
    String shown() =>
        tester.widget<Text>(find.byKey(const Key('set-buffer-value'))).data!;
    expect(shown(), '450 MB');
    expect(_on(tester, 'set-hwdec'), isTrue);

    await _tap(tester, find.byKey(const Key('set-buffer-more')));
    expect(shown(), '500 MB');
    expect(store.getInt('player.bufferMegabytes'), 500);
    // At the top of the range there is no more.
    await _tap(tester, find.byKey(const Key('set-buffer-more')));
    expect(shown(), '500 MB');

    await _tap(tester, find.byKey(const Key('set-buffer-less')));
    await _tap(tester, find.byKey(const Key('set-buffer-less')));
    expect(shown(), '400 MB');
    expect(store.getInt('player.bufferMegabytes'), 400);

    await _tap(tester, find.byKey(const Key('set-hwdec')));
    expect(_on(tester, 'set-hwdec'), isFalse);
    expect(store.getInt('player.hardwareDecoding'), 0);
  });

  testWidgets('Interface size draws the whole app larger or smaller at once', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);
    double scale() => DharaScale.of(tester.element(_page));
    expect(scale(), 1);

    await _tap(
      tester,
      find.descendant(
        of: find.byKey(const Key('set-interface-size')),
        matching: find.text('125%'),
      ),
    );
    expect(scale(), 1.25);
    expect(store.getInt('look.interfaceScalePercent'), 125);

    await _tap(
      tester,
      find.descendant(
        of: find.byKey(const Key('set-interface-size')),
        matching: find.text('90%'),
      ),
    );
    expect(scale(), closeTo(.9, 1e-9));
  });

  testWidgets('Reduce motion switches animations off for every page', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    await _boot(tester, store);
    bool still() => MediaQuery.disableAnimationsOf(tester.element(_page));
    expect(still(), isFalse);

    await _tap(tester, find.byKey(const Key('set-reduce-motion')));

    expect(still(), isTrue);
    expect(store.getInt('look.reduceMotion'), 1);
  });

  testWidgets('clearing the history asks first', (tester) async {
    await _boot(tester, MemoryKeyValueStore());

    await _tap(tester, find.byKey(const Key('set-clear-history')));
    expect(find.text('Clear the history?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('history-clear-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Clear the history?'), findsNothing);
    expect(find.text('History cleared.'), findsNothing);

    await _tap(tester, find.byKey(const Key('set-clear-history')));
    await tester.tap(find.byKey(const Key('history-clear-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('History cleared.'), findsOneWidget);
    // Let the message go, so that no timer is left behind.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('the list on the left brings a part into view', (tester) async {
    await _boot(tester, MemoryKeyValueStore());
    final about = find.byKey(const Key('settings-group-about'));
    final view = tester.getRect(find.byKey(const Key('settings-scroll')));
    expect(tester.getRect(about).top, greaterThan(view.bottom));

    await tester.tap(find.byKey(const Key('settings-nav-about')));
    await tester.pumpAndSettle();

    expect(tester.getRect(about).bottom, lessThanOrEqualTo(view.bottom + 1));
  });

  testWidgets('Tab walks the list on the left first, then the settings', (
    tester,
  ) async {
    await _boot(tester, MemoryKeyValueStore());

    /// The key of what holds the keyboard, or of what it is part of.
    String? focused() {
      final context = FocusManager.instance.primaryFocus?.context;
      String? found;
      context?.visitAncestorElements((element) {
        final key = element.widget.key;
        if (key is! ValueKey<String>) return true;
        found = key.value;
        return false;
      });
      return found;
    }

    final order = <String?>[];
    for (var i = 0; i < SettingsGroup.values.length + 1; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      order.add(focused());
    }

    expect(order, [
      for (final group in SettingsGroup.values) 'settings-nav-${group.name}',
      'step-back-5',
    ]);
  });

  testWidgets('lists the keys that do something', (tester) async {
    await _boot(tester, MemoryKeyValueStore());
    final keys = find.byKey(const Key('settings-group-keyboard'));
    await tester.ensureVisible(keys);
    await tester.pumpAndSettle();

    for (final key in ['Ctrl K', 'PgDn', 'Esc', 'Ctrl O', 'Space']) {
      expect(
        find.descendant(of: keys, matching: find.text(key)),
        findsOneWidget,
        reason: key,
      );
    }
  });

  test('says the version that pubspec.yaml has', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([0-9.]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);

    expect(dharaVersion, version);
  });
}

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/recent_searches.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await RecentSearches.clear();
  });

  test('keeps the newest eight, without repeats or blanks', () async {
    for (var i = 1; i <= 9; i++) {
      await RecentSearches.add('search $i');
    }
    await RecentSearches.add('  ');
    await RecentSearches.add(' SEARCH 5 ');
    expect(RecentSearches.all, [
      'SEARCH 5',
      for (final i in [9, 8, 7, 6, 4, 3, 2]) 'search $i',
    ]);
  });

  testWidgets('a mouse click picks one; ✕ and Clear all remove them', (
    tester,
  ) async {
    for (final s in ['one', 'two', 'three']) {
      await RecentSearches.add(s);
    }
    final focus = FocusNode();
    addTearDown(focus.dispose);
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: focus,
            builder: (_, _) => Column(
              children: [
                TextField(focusNode: focus, autofocus: true),
                if (focus.hasFocus)
                  RecentSearchesList(onPick: (s) => picked = s),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Pause between press and release, as a real click does.
    final click = await tester.startGesture(
      tester.getCenter(find.text('two')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 80));
    await click.up();
    await tester.pump();
    expect(picked, 'two');

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(RecentSearches.all, ['two', 'one']);

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(RecentSearches.all, isEmpty);
    expect(find.text('Recent searches'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

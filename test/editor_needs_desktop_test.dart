// Where the editor cannot run (a phone, a tablet, the web), the editor entry
// point says why and offers the game, instead of an editor that lists no
// scenes and cannot save.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_3d_racing_template/main.dart';
import 'package:just_3d_racing_template/main_editor.dart'
    show EditorNeedsDesktop;

void main() {
  testWidgets('says the editor needs a desktop, on a phone held upright', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const EditorNeedsDesktop());

    expect(find.text('The editor runs on a desktop'), findsOneWidget);
    expect(
      find.text('flutter run -t lib/main_editor.dart -d windows'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Play the game runs the shipped game', (tester) async {
    await tester.pumpWidget(const EditorNeedsDesktop());

    await tester.tap(find.text('Play the game'));
    // One pump only: the app starts the game asynchronously (the engine,
    // the controls, the track), which cannot finish in a widget test's
    // fake time; until then it shows that it is loading.
    await tester.pump();

    expect(find.byType(RacingApp), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('The editor runs on a desktop'), findsNothing);
  });
}

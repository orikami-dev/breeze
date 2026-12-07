// Regressions found by the 2.0 bug audit: each test failed before its fix.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart';

void main() {
  testWidgets('the folder name dialog fades out without errors', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showOndeaFolderNameDialog(
                context,
                title: 'New folder',
                action: 'Create',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Rock ');
    await tester.tap(find.text('Create'));
    // The dialog's exit animation, frame by frame: its text field used to
    // read a controller already disposed.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(result, 'Rock');
    expect(find.byType(AlertDialog), findsNothing);
  });
}

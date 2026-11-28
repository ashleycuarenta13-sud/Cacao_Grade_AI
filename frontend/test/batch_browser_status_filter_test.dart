import 'package:cacao/models/models.dart';
import 'package:cacao/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Batch status filter defaults to all and only offers Classified and Pending',
    (tester) async {
      tester.view.physicalSize = const Size(2400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final batches = [
        Batch(
          id: '1',
          name: 'Classified batch',
          status: 'Classified',
          createdAt: DateTime(2026, 1, 1),
        ),
        Batch(
          id: '2',
          name: 'Pending batch',
          status: 'Pending',
          createdAt: DateTime(2026, 1, 2),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BatchBrowser(batches: batches, onView: (_) {}),
            ),
          ),
        ),
      );

      expect(find.text('All Statuses'), findsOneWidget);
      final statusFilter = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButton<String> &&
            widget.items?.any((item) => item.value == 'Classified') == true,
      );
      final dropdown = tester.widget<DropdownButton<String>>(statusFilter);
      expect(dropdown.value, 'all');
      expect(dropdown.items!.map((item) => item.value).toList(), [
        'all',
        'Classified',
        'Pending',
      ]);

      await tester.tap(statusFilter);
      await tester.pumpAndSettle();
      expect(find.text('Verified'), findsNothing);
      expect(find.text('Flagged'), findsNothing);

      await tester.tap(
        find.widgetWithText(DropdownMenuItem<String>, 'Classified'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Classified batch'), findsOneWidget);
      expect(find.text('Pending batch'), findsNothing);
    },
  );
}

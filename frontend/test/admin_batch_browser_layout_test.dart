import 'package:cacao/models/models.dart';
import 'package:cacao/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const longFileName =
      'cacao_cut_test_sample_0123456789_final_assessment_photo.jpeg';
  const longFarmerName =
      'North and South Orchard Cooperative Farmers Association';

  List<Batch> makeBatches(int count) => List.generate(
    count,
    (index) => Batch(
      id: 'BATCH-2026-${index.toString().padLeft(4, '0')}',
      name: 'Cacao Batch ${index + 1}',
      fileName: index == 0 ? longFileName : 'sample_${index + 1}.jpg',
      status: 'Classified',
      stage: 'partially_fermented',
      createdAt: DateTime(2026, 11, 1 + index),
      farmer: index == 0 ? longFarmerName : 'Producer ${index + 1}',
    ),
  );

  Future<void> pumpBrowser(
    WidgetTester tester, {
    required Size size,
    required List<Batch> batches,
    ScrollController? pageScrollController,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: pageScrollController,
            child: BatchBrowser(
              batches: batches,
              onView: (_) {},
              adminTableLayout: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Admin batch table fits desktop width and exposes full values', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      size: const Size(1920, 1000),
      batches: makeBatches(1),
    );

    expect(find.text('CLASSIFICATION'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == longFileName,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip && widget.message == 'Partially-Fermented',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == longFarmerName,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Admin batch table scrolls horizontally and pagination remains reachable on narrow screens',
    (tester) async {
      final pageScrollController = ScrollController();
      addTearDown(pageScrollController.dispose);
      await pumpBrowser(
        tester,
        size: const Size(390, 600),
        batches: makeBatches(13),
        pageScrollController: pageScrollController,
      );

      expect(pageScrollController.position.maxScrollExtent, greaterThan(0));
      final horizontalTable = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal &&
            widget.controller != null,
      );
      final tableScrollView = tester.widget<SingleChildScrollView>(
        horizontalTable,
      );
      final controller = tableScrollView.controller!;

      expect(controller.position.maxScrollExtent, greaterThan(0));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();

      final viewport = tester.getRect(horizontalTable);
      final action = tester.getRect(find.text('View Record').first);
      expect(action.overlaps(viewport), isTrue);

      await tester.ensureVisible(find.byTooltip('Next Page'));
      await tester.tap(find.byTooltip('Next Page'));
      await tester.pumpAndSettle();

      expect(find.text('Showing 11–13 of 13 records'), findsOneWidget);
      expect(find.text('Cacao Batch 11'), findsOneWidget);
      expect(find.text('Cacao Batch 1'), findsNothing);
    },
  );
}

import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/insights.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class CapturingApp extends AppController {
  final List<Map<String, dynamic>> budgets;
  final List<Map<String, dynamic>> commands = [];
  CapturingApp(this.budgets);
  @override
  List<Map<String, dynamic>> records(String collection) =>
      collection == 'budgets' ? budgets : [];
  @override
  Future<void> submit(
    String type, {
    String? recordId,
    Map<String, dynamic>? payload,
    int? baseVersion,
  }) async {
    commands.add({
      'type': type,
      'recordId': recordId,
      'baseVersion': baseVersion,
      'payload': Map<String, dynamic>.from(payload!),
    });
    final id = recordId ?? 'created-${commands.length}';
    budgets.removeWhere((b) => b['id'] == id);
    budgets.add({...payload, 'id': id, 'version': (baseVersion ?? 0) + 1});
  }
}

Map<String, dynamic> plan(String period) => {
  'period': period,
  'startDate': period == 'monthly' ? '2026-12-01' : '2026-12-07',
  'suggestedSpendingMinor': 3000,
  'categories': [
    {
      'categoryId': 'food',
      'name': 'Food',
      'suggestedMinor': 1000,
      'reason': 'Based on recorded spending.',
    },
    {
      'categoryId': 'shopping',
      'name': 'Shopping',
      'suggestedMinor': 2000,
      'reason': 'Based on recorded spending.',
    },
  ],
};
Future<void> openEditor(
  WidgetTester tester,
  CapturingApp app,
  String period,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => showDialog<void>(
                      context: context,
                      builder:
                          (_) => Dialog(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: PlanEditor(app: app, plan: plan(period)),
                            ),
                          ),
                    ),
                child: const Text('Open'),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('saving one edited category updates the matching budget', (
    tester,
  ) async {
    final app = CapturingApp([
      {
        'id': 'existing-food',
        'version': 4,
        'period': 'category',
        'categoryId': 'food',
        'startDate': '2026-12-01',
        'amountMinor': 800,
      },
    ]);
    addTearDown(app.dispose);
    await openEditor(tester, app, 'monthly');
    await tester.enterText(
      find.widgetWithText(TextField, 'Amount for Food'),
      '12.50',
    );
    await tester.ensureVisible(find.text('Save Food'));
    await tester.tap(find.text('Save Food'));
    await tester.pumpAndSettle();
    expect(app.commands, hasLength(1));
    expect(app.commands.single['recordId'], 'existing-food');
    expect(app.commands.single['baseVersion'], 4);
    expect((app.commands.single['payload'] as Map)['amountMinor'], 1250);
  });
  testWidgets(
    'accepting a monthly plan saves only selected categories and updates total',
    (tester) async {
      final app = CapturingApp([
        {
          'id': 'existing-month',
          'version': 2,
          'period': 'monthly',
          'categoryId': null,
          'startDate': '2026-12-01',
          'amountMinor': 5000,
        },
      ]);
      addTearDown(app.dispose);
      await openEditor(tester, app, 'monthly');
      await tester.ensureVisible(find.text('Shopping'));
      await tester.tap(find.text('Shopping'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount for Food'),
        '15',
      );
      await tester.ensureVisible(find.text('Accept selected plan'));
      await tester.tap(find.text('Accept selected plan'));
      await tester.pumpAndSettle();
      expect(app.commands, hasLength(2));
      expect(app.commands.first['recordId'], 'existing-month');
      expect((app.commands.first['payload'] as Map)['amountMinor'], 1500);
      expect((app.commands.last['payload'] as Map)['categoryId'], 'food');
      expect(
        app.commands.where(
          (c) => (c['payload'] as Map)['categoryId'] == 'shopping',
        ),
        isEmpty,
      );
    },
  );
  testWidgets(
    'weekly plans save a weekly total without monthly category budgets',
    (tester) async {
      final app = CapturingApp([]);
      addTearDown(app.dispose);
      await openEditor(tester, app, 'weekly');
      expect(find.text('Save Food'), findsNothing);
      await tester.ensureVisible(find.text('Accept selected plan'));
      await tester.tap(find.text('Accept selected plan'));
      await tester.pumpAndSettle();
      expect(app.commands, hasLength(1));
      expect((app.commands.single['payload'] as Map)['period'], 'weekly');
      expect((app.commands.single['payload'] as Map)['amountMinor'], 3000);
    },
  );
}

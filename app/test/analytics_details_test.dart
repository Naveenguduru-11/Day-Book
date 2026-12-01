import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/analytics_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class AnalyticsApp extends AppController {
  @override
  Map<String, dynamic> get preferences => {
    'currency': 'INR',
    'timezone': 'Asia/Kolkata',
  };
  @override
  List<Map<String, dynamic>> records(String collection) => switch (collection) {
    'expenses' => [
      {
        'id': 'one',
        'title': 'Coffee',
        'amountMinor': 5000,
        'expenseDate': '2026-11-23',
        'expenseTime': '09:00',
        'expenseClassification': 'non_essential',
        'taskId': 'task1',
        'categoryId': 'food',
      },
      {
        'id': 'two',
        'title': 'Dinner',
        'amountMinor': 12000,
        'expenseDate': '2026-11-23',
        'expenseTime': '19:00',
        'expenseClassification': 'essential',
        'categoryId': 'food',
      },
      {
        'id': 'three',
        'taskId': 'task1',
        'title': 'Old coffee',
        'amountMinor': 3000,
        'expenseDate': '2026-11-01',
        'expenseTime': '09:00',
        'expenseClassification': 'non_essential',
        'categoryId': 'food',
      },
    ],
    'tasks' => [
      {
        'id': 'task1',
        'title': 'Breakfast task',
        'scheduledDate': '2026-11-23',
        'taskStatus': 'completed',
        'expenseStatus': 'recorded',
        'plannedAmountMinor': 4000,
      },
    ],
    'categories' => [
      {'id': 'food', 'name': 'Food'},
    ],
    _ => [],
  };
}

void main() {
  testWidgets('analytics drill-down filters by date, time and classification', (
    tester,
  ) async {
    final app = AnalyticsApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showAnalyticsExpenses(
                        context,
                        app,
                        title: 'Morning expenses',
                        from: '2026-11-23',
                        to: '2026-11-29',
                        filter: {
                          'time': 'Morning',
                          'classification': 'non_essential',
                        },
                      ),
                  child: const Text('Open'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('1 recorded expenses · ₹50'), findsOneWidget);
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Dinner'), findsNothing);
    expect(find.text('Old coffee'), findsNothing);
    expect(find.text('Breakfast task · 2026-11-23'), findsOneWidget);
  });

  testWidgets(
    'planned task drill-down includes linked expenses outside the selected task period',
    (tester) async {
      final app = AnalyticsApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => showAnalyticsExpenses(
                          context,
                          app,
                          title: 'Task expenses',
                          from: '0000-01-01',
                          to: '9999-12-31',
                          filter: {'taskId': 'task1'},
                        ),
                    child: const Text('Open'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Old coffee'), findsOneWidget);
      expect(find.text('Dinner'), findsNothing);
    },
  );
}



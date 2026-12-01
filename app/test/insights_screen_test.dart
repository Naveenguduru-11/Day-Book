import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/insights.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class InsightsApp extends AppController {
  final requests = <String>[];
  @override
  Map<String, dynamic> get preferences => {
    'currency': 'INR',
    'timezone': 'Asia/Kolkata',
  };
  @override
  List<Map<String, dynamic>> records(String collection) => [];
  @override
  Future<dynamic> getRemote(String path) async {
    requests.add(path);
    if (path.startsWith('/analytics')) {
      return {
        'totals': {
          'expenseMinor': 50000,
          'incomeMinor': 100000,
          'averageDailyMinor': 10000,
          'transactionCount': 2,
          'pendingExpenseCount': 0,
        },
        'range': {'from': '2026-11-01', 'to': '2026-11-30', 'days': 30},
        'classifications': [],
        'timeOfDay': [],
        'plannedVsActual': [],
        'unresolvedTasks': [],
        'patterns': {'frequentPurchases': []},
        'comparison': {},
        'projection': {},
        'daily': [],
        'categories': [
          {
            'categoryId': 'food',
            'name': 'Food',
            'percent': 100,
            'expenseMinor': 50000,
          },
        ],
        'insights': [
          {
            'title': 'Biggest purchase',
            'body': 'Review this expense.',
            'amountMinor': 50000,
            'filter': {},
          },
        ],
        'budgets': [
          {
            'id': 'budget',
            'name': 'Food budget',
            'spentMinor': 50000,
            'amountMinor': 100000,
            'utilizationPercent': 50,
          },
        ],
        'savingsGoals': [],
      };
    }
    if (path == '/recommendations')
      return {'explanation': 'Try a budget.', 'items': []};
    return {
      'explanation': 'Based on recorded spending.',
      'suggestedSpendingMinor': 0,
      'suggestedDailyMinor': 0,
      'potentialSavingsMinor': 0,
      'estimatedRemainingMinor': 0,
      'warnings': [],
      'categories': [],
    };
  }
}

void main() {
  testWidgets(
    'summary is concise, details are collapsed, and the date filter reloads',
    (tester) async {
      final app = InsightsApp();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: InsightsScreen(app: app)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Daily average'), findsOneWidget);
      expect(find.text('Available money'), findsNothing);
      expect(find.text('More analysis'), findsOneWidget);
      expect(find.text('Selected period'), findsNothing);
      expect(find.text('What stands out'), findsOneWidget);
      expect(find.text('This month'), findsOneWidget);
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This week').last);
      await tester.pumpAndSettle();
      expect(find.text('This week'), findsOneWidget);
      expect(app.requests.where((r) => r.startsWith('/analytics')).length, 2);
      await tester.ensureVisible(find.text('Biggest purchase'));
      await tester.tap(find.text('Biggest purchase'));
      await tester.pumpAndSettle();
      expect(
        find.text('No recorded expenses match this selection.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Food'));
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      expect(find.text('Food expenses'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Food budget'), findsOneWidget);
      await tester.ensureVisible(find.text('More analysis'));
      await tester.tap(find.text('More analysis'));
      await tester.pumpAndSettle();
      expect(find.text('Selected period'), findsOneWidget);
      expect(find.text('Tasks and spending'), findsOneWidget);
    },
  );
}

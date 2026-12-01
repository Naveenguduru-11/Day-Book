import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/auth.dart';
import 'package:daybook/ui/screens.dart';
import 'package:daybook/ui/shared.dart';

class FakeApp extends AppController {
  final Map<String, List<Map<String, dynamic>>> values;
  String? submittedType;
  Map<String, dynamic>? submittedPayload;
  FakeApp(this.values);
  @override
  List<Map<String, dynamic>> records(String collection) =>
      values[collection] ?? [];
  @override
  Future<void> submit(
    String type, {
    String? recordId,
    Map<String, dynamic>? payload,
    int? baseVersion,
  }) async {
    submittedType = type;
    submittedPayload = payload;
  }
}

void main() {
  test(
    'money parsing uses exact minor units and rejects invalid precision',
    () {
      expect(moneyInput('1,234.05'), 123405);
      expect(moneyInput('0.1'), 10);
      expect(() => moneyInput('1.001'), throwsFormatException);
      expect(() => moneyInput('-1'), throwsFormatException);
    },
  );
  testWidgets('authentication fits a small screen and validates empty input', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: AuthScreen())),
    );
    await tester.tap(find.text('Sign in').first);
    await tester.pump();
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('dashboard supports an empty dataset in light and dark themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = FakeApp({});
    addTearDown(app.dispose);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: daybookTheme(brightness),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Dashboard(
                app: app,
                date: '2026-11-30',
                onDate: (_) {},
                onTasks: () {},
                onProfile: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('A fresh page for your day'), findsOneWidget);
      expect(find.text('No expenses for this day'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  for (final option
      in <String, String>{
        'Complete without spending': 'no_expense',
        'Complete & add expense later': 'later',
      }.entries) {
    testWidgets('spending task offers ${option.key}', (tester) async {
      final task = <String, dynamic>{
        'id': 't1',
        'title': 'Groceries',
        'scheduledDate': '2026-11-30',
        'taskStatus': 'pending',
        'expenseStatus': 'awaiting',
        'involvesExpense': true,
        'plannedAmountMinor': 50000,
        'version': 1,
        'recurrence': 'none',
      };
      final app = FakeApp({
        'tasks': [task],
      });
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TaskRow(app: app, task: task))),
      );
      await tester.tap(find.byTooltip('Complete task'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(option.key));
      await tester.tap(find.text(option.key));
      await tester.pumpAndSettle();
      expect(app.submittedPayload, {'action': option.value});
    });
  }
  testWidgets(
    'a task with prior linked spending completes without creating another expense',
    (tester) async {
      final task = <String, dynamic>{
        'id': 't1',
        'title': 'Groceries',
        'scheduledDate': '2026-11-30',
        'taskStatus': 'pending',
        'expenseStatus': 'recorded',
        'involvesExpense': true,
        'plannedAmountMinor': 50000,
        'version': 2,
        'recurrence': 'none',
      };
      final app = FakeApp({
        'tasks': [task],
        'expenses': [
          {'id': 'e1', 'taskId': 't1', 'amountMinor': 10000},
        ],
      });
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TaskRow(app: app, task: task))),
      );
      await tester.tap(find.byTooltip('Complete task'));
      await tester.pumpAndSettle();
      expect(find.text('Complete with recorded expenses'), findsOneWidget);
      await tester.ensureVisible(find.text('Complete with recorded expenses'));
      await tester.tap(find.text('Complete with recorded expenses'));
      await tester.pumpAndSettle();
      expect(app.submittedType, 'task.complete');
      expect(app.submittedPayload, {'action': 'later'});
    },
  );
}

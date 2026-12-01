import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class TaskFormApp extends AppController {
  Map<String, dynamic>? payload;
  @override
  List<Map<String, dynamic>> records(String collection) =>
      collection == 'categories' ? [{'id': 'c1', 'name': 'Food'}] : [];
  @override
  Future<void> submit(String type, {String? recordId, Map<String, dynamic>? payload, int? baseVersion}) async {
    this.payload = payload;
  }
}

void main() {
  testWidgets('new task keeps the essential flow short and saves defaults', (tester) async {
    final app = TaskFormApp();
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => editRecord(context, app, 'task', date: '2026-11-30'), child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('What do you need to do?'), findsOneWidget);
    expect(find.text('Includes spending'), findsOneWidget);
    expect(find.text('More options'), findsOneWidget);
    expect(find.text('Priority'), findsNothing);
    await tester.enterText(find.byType(TextFormField).first, 'Call a friend');
    await tester.tap(find.text('Save task'));
    await tester.pumpAndSettle();
    expect(app.payload?['title'], 'Call a friend');
    expect(app.payload?['scheduledDate'], '2026-11-30');
    expect(app.payload?['categoryId'], isNull);
    expect(app.payload?['priority'], 'medium');
    expect(app.payload?['involvesExpense'], false);
  });

  testWidgets('editing preserves advanced options while they are collapsed', (tester) async {
    final app = TaskFormApp();
    addTearDown(app.dispose);
    final existing = <String, dynamic>{
      'id': 't1', 'title': 'Groceries', 'scheduledDate': '2026-11-30',
      'scheduledTime': '10:30', 'reminderTime': '09:00', 'categoryId': 'c1',
      'priority': 'high', 'recurrence': 'weekly', 'description': 'Milk',
      'involvesExpense': true, 'plannedAmountMinor': 10000, 'version': 1,
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => editRecord(context, app, 'task', record: existing), child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save task'));
    await tester.tap(find.text('Save task'));
    await tester.pumpAndSettle();
    expect(app.payload?['scheduledTime'], '10:30');
    expect(app.payload?['reminderTime'], '09:00');
    expect(app.payload?['categoryId'], 'c1');
    expect(app.payload?['priority'], 'high');
    expect(app.payload?['recurrence'], 'weekly');
    expect(app.payload?['description'], 'Milk');
    expect(app.payload?['plannedAmountMinor'], 10000);
  });
}

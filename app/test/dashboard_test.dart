import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daybook/data/app_controller.dart';
import 'package:daybook/ui/screens.dart';
import 'package:daybook/ui/shared.dart';

class DashboardApp extends AppController {
  final Map<String, List<Map<String, dynamic>>> values;
  String? submitted;
  Map<String, dynamic>? payload;
  DashboardApp(this.values);
  @override List<Map<String, dynamic>> records(String collection) => values[collection] ?? [];
  @override Future<void> submit(String type, {String? recordId, Map<String, dynamic>? payload, int? baseVersion}) async {
    submitted = type; this.payload = payload;
  }
}
void main() {
  testWidgets('dashboard uses recorded expenses and the selected daily limit', (tester) async {
    tester.view.physicalSize = const Size(320, 700); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final app = DashboardApp({
      'budgets': [{'id':'budget','period':'daily','startDate':'2026-11-30','amountMinor':100000,'version':1}],
      'expenses': [{'id':'expense','title':'Lunch','amountMinor':35000,'expenseDate':'2026-11-30'}, {'id':'other','title':'Other day','amountMinor':80000,'expenseDate':'2026-11-29'}],
      'tasks': [{'id':'task','title':'Lunch','scheduledDate':'2026-11-30','involvesExpense':true,'plannedAmountMinor':50000,'taskStatus':'pending','expenseStatus':'awaiting','recurrence':'none'}],
    });
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(theme:daybookTheme(Brightness.light),home:Scaffold(body:SingleChildScrollView(padding:const EdgeInsets.all(20),child:Dashboard(app:app,date:'2026-11-30',onDate:(_){},onTasks:(){},onProfile:(){})))));
    expect(find.text('Used'),findsOneWidget); expect(find.text('Remaining'),findsOneWidget);
    expect(find.text('₹350'),findsWidgets); expect(find.text('₹650'),findsOneWidget);
    expect(find.text('Available money'),findsNothing); expect(tester.takeException(),isNull);
  });
  testWidgets('missing daily limit is shown as unset and can be added', (tester) async {
    final app = DashboardApp({}); addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Dashboard(app:app,date:'2026-11-30',onDate:(_){},onTasks:(){},onProfile:(){})))));
    expect(find.text('Set a limit'),findsOneWidget);
    await tester.tap(find.text('Set limit')); await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'800.50'); await tester.tap(find.text('Save limit')); await tester.pumpAndSettle();
    expect(app.submitted,'budget.upsert'); expect(app.payload?['amountMinor'],80050); expect(app.payload?['startDate'],'2026-11-30');
  });
  testWidgets('over-budget spending does not show negative remaining', (tester) async {
    final app = DashboardApp({'budgets':[{'period':'daily','startDate':'2026-11-30','amountMinor':10000}], 'expenses':[{'id':'e','title':'Purchase','amountMinor':12500,'expenseDate':'2026-11-30'}]});
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Dashboard(app:app,date:'2026-11-30',onDate:(_){},onTasks:(){},onProfile:(){})))));
    expect(find.byWidgetPredicate((w) => w is Metric && w.label == 'Remaining' && w.value == '₹0'), findsOneWidget); expect(find.text('Over by ₹25'),findsOneWidget);
  });
}

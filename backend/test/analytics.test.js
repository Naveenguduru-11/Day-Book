import test from 'node:test';
import assert from 'node:assert/strict';
import { buildAnalytics, buildRecommendations, buildPlan, balance, sumMinor, periodBounds } from '../src/analytics.js';
const blank = () => ({ preferences: { openingBalanceMinor: 100000, expectedMonthlyIncomeMinor: 500000, monthlySavingsTargetMinor: 50000 }, tasks: [], expenses: [], income: [], categories: [{ id: 'food', name: 'Food' }, { id: 'health', name: 'Health' }], budgets: [], savingsGoals: [], savingsContributions: [] });
const expense = (id, amountMinor, date = '2026-11-20', extra = {}) => ({ id, title: 'Lunch', amountMinor, categoryId: 'food', expenseClassification: 'unclassified', expenseDate: date, expenseTime: '13:00', ...extra });
const analyze = (d, from = '2026-11-01', to = '2026-11-30', today = '2026-11-30') => buildAnalytics(d, { from, to, today });
test('empty dataset returns honest zero totals and no invented suggestions', () => {
  const d = blank(), a = analyze(d);
  assert.equal(a.totals.expenseMinor, 0); assert.equal(a.totals.availableMinor, 100000);
  assert.equal(a.daily.length, 30); assert.equal(a.categories.length, 0); assert.equal(a.projection.monthEndExpenseMinor, null);
  assert.equal(buildRecommendations(d, { today: '2026-11-30' }).sufficientData, false);
});
test('opening balance, income, expense and net allocations follow ledger equation', () => {
  const d = blank(); d.income.push({ amountMinor: 50000, incomeDate: '2026-11-01' });
  d.expenses.push(expense('e1', 10000));
  d.savingsContributions.push({ goalId: 'g1', amountMinor: 20000, kind: 'contribution', contributionDate: '2026-11-21' }, { goalId: 'g1', amountMinor: 5000, kind: 'withdrawal', contributionDate: '2026-11-22' });
  assert.equal(balance(d).availableMinor, 125000); assert.equal(analyze(d).totals.netSavingsMinor, 15000);
  assert.equal(analyze(d).totals.expenseMinor, 10000);
});
test('pending planned amounts never become actual expenses', () => {
  const d = blank(); d.tasks.push({ id: 't', title: 'Groceries', scheduledDate: '2026-11-20', involvesExpense: true, plannedAmountMinor: 60000, taskStatus: 'completed', expenseStatus: 'pending' });
  const a = analyze(d); assert.equal(a.totals.plannedMinor, 60000); assert.equal(a.totals.expenseMinor, 0); assert.equal(a.totals.availableMinor, 100000);
  assert.equal(a.unresolvedTasks.length, 1); assert.equal(a.plannedVsActual.length, 0); assert.equal(a.totals.pendingExpenseCount, 1);
});
test('multiple linked entries counted once; confirmed zero and unestimated tasks separate', () => {
  const d = blank();
  d.tasks.push({ id: 't', title: 'Shopping', scheduledDate: '2026-11-20', involvesExpense: true, plannedAmountMinor: 30000, taskStatus: 'completed', expenseStatus: 'recorded' },
    { id: 'z', title: 'Walk', scheduledDate: '2026-11-20', involvesExpense: true, plannedAmountMinor: 1000, taskStatus: 'completed', expenseStatus: 'no_expense' },
    { id: 'u', title: 'Unknown plan', scheduledDate: '2026-11-20', involvesExpense: true, plannedAmountMinor: null, taskStatus: 'completed', expenseStatus: 'recorded' });
  d.expenses.push(expense('1', 10000, '2026-11-20', { taskId: 't' }), expense('2', 25000, '2026-11-20', { taskId: 't' }), expense('3', 1000, '2026-11-20', { taskId: 'u' }), expense('4', 500));
  const a = analyze(d); assert.equal(a.totals.expenseMinor, 36500); assert.equal(a.totals.taskExpenseMinor, 36000); assert.equal(a.totals.independentExpenseMinor, 500);
  assert.equal(a.plannedVsActual[0].actualMinor, 35000); assert.equal(a.plannedVsActual[0].varianceMinor, 5000);
  assert.equal(a.totals.confirmedPlannedMinor, 31000); assert.equal(a.totals.plannedVarianceMinor, 4000); assert.equal(a.plannedVsActual.length, 2);
});
test('editing and deleting entries derives task totals without stale aggregates', () => {
  const d = blank(); d.tasks.push({ id: 't', scheduledDate: '2026-11-20', involvesExpense: true, plannedAmountMinor: 10000, taskStatus: 'completed', expenseStatus: 'recorded' });
  d.expenses.push(expense('e', 6000, '2026-11-20', { taskId: 't' })); assert.equal(analyze(d).plannedVsActual[0].actualMinor, 6000);
  d.expenses[0].amountMinor = 8000; assert.equal(analyze(d).plannedVsActual[0].actualMinor, 8000);
  d.expenses = []; d.tasks[0].expenseStatus = 'pending'; assert.equal(analyze(d).plannedVsActual.length, 0); assert.equal(analyze(d).totals.pendingExpenseCount, 1);
});
test('budgets overlap without double deducting available money', () => {
  const d = blank(); d.expenses.push(expense('e', 10000, '2026-11-23'));
  d.budgets = ['daily', 'weekly', 'monthly', 'category'].map((period, i) => ({ id: String(i), period, startDate: '2026-11-23', amountMinor: 20000, categoryId: period === 'category' ? 'food' : null }));
  const a = analyze(d); assert.equal(a.totals.availableMinor, 90000); assert.equal(a.budgets.length, 4);
  for (const b of a.budgets) { assert.equal(b.remainingMinor, 10000); assert.equal(b.utilizationPercent, 50); }
});
test('daily filters honor supplied user calendar dates and day time groups', () => {
  const d = blank(); d.expenses.push(expense('a', 100, '2026-11-20', { expenseTime: '23:59' }), expense('b', 200, '2026-11-21', { expenseTime: '00:00' }), expense('c', 50, '2026-11-20', { expenseTime: null }));
  const a = analyze(d, '2026-11-20', '2026-11-20'); assert.equal(a.totals.expenseMinor, 150); assert.equal(a.timeOfDay[2].expenseMinor, 100); assert.equal(a.timeOfDay[3].expenseMinor, 50);
});
test('current incomplete month comparison uses matching elapsed prior month days', () => {
  const d = blank(); d.expenses.push(expense('1', 100, '2026-11-03'), expense('2', 200, '2026-10-03'), expense('3', 50000, '2026-10-20'));
  const a = analyze(d, '2026-11-01', '2026-11-30', '2026-11-10');
  assert.equal(a.comparison.from, '2026-10-01'); assert.equal(a.comparison.to, '2026-10-10'); assert.equal(a.comparison.expenseMinor, 200); assert.equal(a.comparison.percentChange, -50);
});
test('weekly comparison and leap year date periods', () => {
  assert.deepEqual(periodBounds('weekly', '2026-11-29'), { from: '2026-11-23', to: '2026-11-29' });
  assert.deepEqual(periodBounds('monthly', '2024-02-13'), { from: '2024-02-01', to: '2024-02-29' });
  const a = analyze(blank(), '2026-11-23', '2026-11-29', '2026-11-25'); assert.equal(a.comparison.to, '2026-11-18');
});
test('classification groups preserve unclassified; category totals and percentages match expenses', () => {
  const d = blank(); d.expenses.push(expense('a', 100, undefined, { expenseClassification: 'essential' }), expense('b', 200, undefined, { expenseClassification: 'non_essential' }), expense('c', 700, undefined, { categoryId: 'health' }));
  const a = analyze(d); assert.deepEqual(a.classifications.map(c => c.expenseMinor), [100, 200, 700]);
  assert.equal(a.categories[0].name, 'Health'); assert.equal(a.categories[0].percent, 70); assert.equal(sumMinor(a.categories, 'expenseMinor'), 1000);
});
test('recommendations reduce only explicitly non-essential amounts', () => {
  const d = blank(); for (let i = 1; i <= 5; i++) d.expenses.push(expense(String(i), 1000, `2026-11-0${i}`, { categoryId: 'health', expenseClassification: 'essential' }));
  let r = buildRecommendations(d, { today: '2026-11-30' }); assert.equal(r.sufficientData, true); assert.equal(r.items[0].estimatedSavingsMinor, 0);
  d.expenses.push(expense('optional', 10000, '2026-11-10', { expenseClassification: 'non_essential' }));
  r = buildRecommendations(d, { today: '2026-11-30' }); assert.equal(r.items[0].estimatedSavingsMinor, 2000); assert.equal(r.items[0].filter.categoryId, 'food'); assert.equal(r.items[0].filter.classification, 'non_essential');
});
test('goal withdrawals reduce recorded savings, never inflate expense totals', () => {
  const d = blank(); d.savingsGoals.push({ id: 'g', name: 'Emergency', targetAmountMinor: 10000, targetDate: '2026-12-31' });
  d.savingsContributions.push({ goalId: 'g', amountMinor: 7000, kind: 'contribution', contributionDate: '2026-11-10' }, { goalId: 'g', amountMinor: 2000, kind: 'withdrawal', contributionDate: '2026-11-11' });
  const a = analyze(d); assert.equal(a.savingsGoals[0].netSavingsMinor, 5000); assert.equal(a.savingsGoals[0].progressPercent, 50); assert.equal(a.totals.expenseMinor, 0);
});
test('next month plan preserves essentials, reserves known tasks and labels forecasts', () => {
  const d = blank(); d.expenses.push(expense('1', 10000, '2026-10-03', { expenseClassification: 'essential', categoryId: 'health' }), expense('2', 20000, '2026-10-04', { expenseClassification: 'non_essential' }));
  d.tasks.push({ id: 't', involvesExpense: true, taskStatus: 'pending', scheduledDate: '2026-12-04', plannedAmountMinor: 15000, categoryId: 'health' });
  const p = buildPlan(d, { today: '2026-11-30', period: 'monthly' }); assert.equal(p.startDate, '2026-12-01'); assert.equal(p.endDate, '2026-12-31'); assert.equal(p.estimated, true);
  assert.equal(p.categories.find(c => c.categoryId === 'health').suggestedMinor, 15000); assert.equal(p.categories.find(c => c.categoryId === 'food').suggestedMinor, 16000);
  assert.equal(p.suggestedSpendingMinor, 31000); assert.equal(p.potentialSavingsMinor, 4000); assert.equal(d.budgets.length, 0);
});
test('zero or negative resources do not invent savings and show plan shortfalls', () => {
  const d = blank(); d.preferences = { openingBalanceMinor: 0, expectedMonthlyIncomeMinor: 0, monthlySavingsTargetMinor: 5000 }; d.expenses.push(expense('1', 10000, '2026-10-02', { expenseClassification: 'essential' }));
  const p = buildPlan(d, { today: '2026-11-30', period: 'monthly' }); assert.equal(p.suggestedSavingsMinor, 0); assert.ok(p.estimatedRemainingMinor < 0); assert.ok(p.warnings.length >= 2);
});
test('rejects unsafe arithmetic, fractions and malformed dates', () => {
  assert.throws(() => sumMinor([{ amountMinor: 1.1 }]), RangeError);
  assert.throws(() => sumMinor([{ amountMinor: Number.MAX_SAFE_INTEGER }, { amountMinor: 1 }]), RangeError);
  assert.throws(() => analyze(blank(), '2026-02-30', '2026-03-02'), RangeError);
  assert.throws(() => analyze(blank(), '2026-12-01', '2026-11-01'), RangeError);
});

// All monetary values are integer minor units. No estimated value enters the ledger.
const DAY = 86400000;
const date = (s) => new Date(`${s}T00:00:00.000Z`);
const iso = (d) => d.toISOString().slice(0, 10);
const shift = (s, n) => iso(new Date(date(s).getTime() + n * DAY));
const days = (a, b) => Math.round((date(b) - date(a)) / DAY) + 1;
const monthStart = (s) => `${s.slice(0, 7)}-01`;
const monthEnd = (s) => iso(new Date(Date.UTC(+s.slice(0, 4), +s.slice(5, 7), 0)));
const weekStart = (s) => shift(s, -(date(s).getUTCDay() + 6) % 7);
const within = (d, from, to) => !!d && d >= from && d <= to;
const list = (data, key) => Array.isArray(data[key]) ? data[key] : [];
const money = (value) => {
  const n = value ?? 0;
  if (!Number.isSafeInteger(n)) throw new RangeError('Financial values must be safe integer minor units.');
  return n;
};
export const sumMinor = (items, field = 'amountMinor') => items.reduce((sum, item) => money(sum + money(typeof field === 'function' ? field(item) : item[field])), 0);
const percent = (a, b) => b ? Math.round(a / b * 1000) / 10 : 0;
const group = (items, key) => {
  const map = new Map();
  for (const item of items) { const k = typeof key === 'function' ? key(item) : item[key]; map.set(k, [...(map.get(k) || []), item]); }
  return [...map.entries()];
};
const labelCategory = (data, id) => list(data, 'categories').find(c => c.id === id)?.name || 'Other';
const signedSaving = (r) => money(r.amountMinor) * (r.kind === 'withdrawal' ? -1 : 1);
export function balance(data) {
  const expenses = sumMinor(list(data, 'expenses'));
  const income = sumMinor(list(data, 'income'));
  const savings = sumMinor(list(data, 'savingsContributions'), signedSaving);
  return { openingBalanceMinor: money(data.preferences?.openingBalanceMinor), incomeMinor: income, expenseMinor: expenses, netSavingsMinor: savings,
    availableMinor: money(money(data.preferences?.openingBalanceMinor) + income - expenses - savings) };
}
export function periodBounds(period, startDate) {
  if (period === 'daily') return { from: startDate, to: startDate };
  if (period === 'weekly') return { from: weekStart(startDate), to: shift(weekStart(startDate), 6) };
  return { from: monthStart(startDate), to: monthEnd(startDate) };
}
function validateRange(from, to) {
  for (const v of [from, to]) if (typeof v !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v) || !Number.isFinite(date(v).getTime()) || iso(date(v)) !== v) throw new RangeError('Use valid YYYY-MM-DD calendar dates.');
  if (to < from || days(from, to) > 3660) throw new RangeError('Select a date range of at most ten years.');
}
export function buildAnalytics(data, { from, to, today = iso(new Date()) }) {
  validateRange(from, to); validateRange(today, today);
  const allExpenses = list(data, 'expenses');
  const expenses = allExpenses.filter(e => within(e.expenseDate, from, to));
  const income = list(data, 'income').filter(e => within(e.incomeDate, from, to));
  const tasks = list(data, 'tasks').filter(t => within(t.scheduledDate, from, to));
  const contributions = list(data, 'savingsContributions').filter(e => within(e.contributionDate, from, to));
  const expenseMinor = sumMinor(expenses);
  const expenseTasks = tasks.filter(t => t.involvesExpense);
  const unresolvedTasks = expenseTasks.filter(t => t.taskStatus === 'completed' && ['pending', 'awaiting'].includes(t.expenseStatus));
  const confirmedTasks = expenseTasks.filter(t => t.taskStatus === 'completed' && ['recorded', 'no_expense'].includes(t.expenseStatus));
  const plannedVsActual = confirmedTasks.filter(t => t.plannedAmountMinor != null).map(t => {
    const actualMinor = sumMinor(allExpenses.filter(e => e.taskId === t.id));
    return { taskId: t.id, title: t.title, categoryId: t.categoryId, plannedMinor: money(t.plannedAmountMinor), actualMinor,
      varianceMinor: actualMinor - money(t.plannedAmountMinor), status: t.expenseStatus };
  });
  const countDays = days(from, to);
  const observedTo = to < today ? to : today;
  const observedDays = observedTo >= from ? days(from, observedTo) : 0;
  const daily = Array.from({ length: countDays }, (_, i) => {
    const d = shift(from, i);
    return { date: d, expenseMinor: sumMinor(expenses.filter(e => e.expenseDate === d)), incomeMinor: sumMinor(income.filter(e => e.incomeDate === d)),
      plannedMinor: sumMinor(expenseTasks.filter(t => t.scheduledDate === d), 'plannedAmountMinor') };
  });
  const categories = group(expenses, 'categoryId').map(([categoryId, entries]) => ({ categoryId: categoryId ?? null, name: labelCategory(data, categoryId),
    expenseMinor: sumMinor(entries), percent: percent(sumMinor(entries), expenseMinor), transactionCount: entries.length })).sort((a, b) => b.expenseMinor - a.expenseMinor);
  const classifications = ['essential', 'non_essential', 'unclassified'].map(classification => {
    const amount = sumMinor(expenses.filter(e => (e.expenseClassification || 'unclassified') === classification));
    return { classification, expenseMinor: amount, percent: percent(amount, expenseMinor) };
  });
  const timeOfDay = ['Morning', 'Afternoon', 'Evening', 'Time not recorded'].map((label, index) => ({ label, expenseMinor: sumMinor(expenses.filter(e => {
    if (!e.expenseTime) return index === 3;
    const hour = +e.expenseTime.slice(0, 2);
    return index === (hour < 12 ? 0 : hour < 17 ? 1 : 2);
  })) }));
  const budgets = list(data, 'budgets').map(b => {
    const r = periodBounds(b.period, b.startDate);
    const spentMinor = sumMinor(allExpenses.filter(e => within(e.expenseDate, r.from, r.to) && (b.period !== 'category' || e.categoryId === b.categoryId)));
    return { id: b.id, period: b.period, startDate: r.from, endDate: r.to, amountMinor: b.amountMinor, spentMinor,
      remainingMinor: b.amountMinor - spentMinor, utilizationPercent: percent(spentMinor, b.amountMinor), categoryId: b.categoryId ?? null,
      name: b.period === 'category' ? labelCategory(data, b.categoryId) : `${b.period[0].toUpperCase()}${b.period.slice(1)} budget` };
  }).filter(b => b.startDate <= to && b.endDate >= from);
  const savingsGoals = list(data, 'savingsGoals').map(g => {
    const entries = list(data, 'savingsContributions').filter(c => c.goalId === g.id);
    const netSavingsMinor = sumMinor(entries, signedSaving);
    const remainingMinor = Math.max(0, g.targetAmountMinor - netSavingsMinor);
    const remainingDays = g.targetDate ? Math.max(1, days(today, g.targetDate)) : null;
    return { ...g, netSavingsMinor, remainingMinor, progressPercent: percent(netSavingsMinor, g.targetAmountMinor),
      suggestedWeeklyMinor: remainingDays ? Math.ceil(remainingMinor / Math.max(1, remainingDays / 7)) : null,
      suggestedMonthlyMinor: remainingDays ? Math.ceil(remainingMinor / Math.max(1, remainingDays / 30.4375)) : null };
  });
  // Compare incomplete current periods to equivalent elapsed prior periods, never a full prior month.
  let previousFrom, previousTo, comparisonLabel;
  if (from === monthStart(from) && from.slice(0, 7) === to.slice(0, 7) && to === monthEnd(to)) {
    previousFrom = monthStart(shift(from, -1));
    previousTo = observedDays ? shift(previousFrom, Math.min(observedDays, days(previousFrom, monthEnd(previousFrom))) - 1) : previousFrom;
    comparisonLabel = to >= today ? 'Equivalent elapsed days of the previous month' : 'Previous full month';
    if (to < today) previousTo = monthEnd(previousFrom);
  } else if (from === weekStart(from) && countDays === 7) {
    previousFrom = shift(from, -7); previousTo = shift(previousFrom, Math.max(1, observedDays) - 1);
    comparisonLabel = to >= today ? 'Equivalent elapsed days of the previous week' : 'Previous week';
  } else {
    previousTo = shift(from, -1); previousFrom = shift(previousTo, -Math.max(1, observedDays) + 1);
    comparisonLabel = 'Previous period of equal length';
  }
  const priorExpenseMinor = sumMinor(allExpenses.filter(e => within(e.expenseDate, previousFrom, previousTo)));
  const currentForComparison = sumMinor(expenses.filter(e => e.expenseDate <= observedTo));
  const comparison = { from: previousFrom, to: previousTo, expenseMinor: priorExpenseMinor, currentExpenseMinor: currentForComparison,
    differenceMinor: currentForComparison - priorExpenseMinor, percentChange: priorExpenseMinor ? Math.round((currentForComparison - priorExpenseMinor) / priorExpenseMinor * 1000) / 10 : null, label: comparisonLabel,
    hasComparableData: observedDays > 0 && allExpenses.some(e => within(e.expenseDate, previousFrom, previousTo)) };
  const currentMonth = allExpenses.filter(e => within(e.expenseDate, monthStart(today), today));
  const monthDays = days(monthStart(today), monthEnd(today));
  const elapsedMonthDays = days(monthStart(today), today);
  const projection = { monthEndExpenseMinor: currentMonth.length ? Math.round(sumMinor(currentMonth) / elapsedMonthDays * monthDays) : null,
    observedDays: elapsedMonthDays, monthDays, estimated: true, explanation: 'Projects recorded spending so far across the calendar month; missing entries make this estimate incomplete.' };
  const frequentPurchases = group(expenses, e => e.title.trim().toLocaleLowerCase()).filter(([, es]) => es.length >= 3).map(([title, es]) => ({ title,
    count: es.length, distinctDays: new Set(es.map(e => e.expenseDate)).size, expenseMinor: sumMinor(es), nonEssentialMinor: sumMinor(es.filter(e => e.expenseClassification === 'non_essential')),
    averageMinor: Math.round(sumMinor(es) / es.length) })).sort((a, b) => b.expenseMinor - a.expenseMinor);
  const weekendMinor = sumMinor(expenses.filter(e => [0, 6].includes(date(e.expenseDate).getUTCDay())));
  const taskExpenseMinor = sumMinor(expenses.filter(e => e.taskId));
  const expenseTaskCount = new Set(expenses.filter(e => e.taskId).map(e => e.taskId)).size;
  const totals = { expenseMinor, incomeMinor: sumMinor(income), plannedMinor: sumMinor(expenseTasks, 'plannedAmountMinor'),
    confirmedPlannedMinor: sumMinor(plannedVsActual, 'plannedMinor'), confirmedTaskActualMinor: sumMinor(plannedVsActual, 'actualMinor'),
    plannedVarianceMinor: sumMinor(plannedVsActual, 'varianceMinor'), independentExpenseMinor: sumMinor(expenses.filter(e => !e.taskId)), taskExpenseMinor,
    averageExpensePerTaskMinor: expenseTaskCount ? Math.round(taskExpenseMinor / expenseTaskCount) : 0,
    netSavingsMinor: sumMinor(contributions, signedSaving), availableMinor: balance(data).availableMinor, pendingExpenseCount: unresolvedTasks.length,
    transactionCount: expenses.length, completedTaskCount: tasks.filter(t => t.taskStatus === 'completed').length,
    pendingTaskCount: tasks.filter(t => t.taskStatus !== 'completed').length,
    averageDailyMinor: observedDays ? Math.round(expenseMinor / observedDays) : 0,
    essentialMinor: classifications[0].expenseMinor, nonEssentialMinor: classifications[1].expenseMinor, unclassifiedMinor: classifications[2].expenseMinor };
  const highestExpense = [...expenses].sort((a, b) => b.amountMinor - a.amountMinor)[0] || null;
  const observedDaily = daily.filter(d => d.date <= today);
  const highestDay = [...observedDaily].sort((a, b) => b.expenseMinor - a.expenseMinor)[0] || null;
  const lowestDay = [...observedDaily].sort((a, b) => a.expenseMinor - b.expenseMinor)[0] || null;
  const insights = [];
  if (unresolvedTasks.length) insights.push({ id: 'pending', title: `${unresolvedTasks.length} expense confirmations are pending`, body: 'Your totals include only recorded amounts and may be incomplete.', filter: { pending: true } });
  if (categories.length) insights.push({ id: 'top-category', title: `${categories[0].name} is your highest spending category`, body: `${categories[0].percent}% of recorded spending in this period.`, amountMinor: categories[0].expenseMinor, filter: { categoryId: categories[0].categoryId } });
  if (comparison.hasComparableData) insights.push({ id: 'comparison', title: `Spending is ${comparison.differenceMinor > 0 ? 'higher' : comparison.differenceMinor < 0 ? 'lower' : 'unchanged'}`, body: comparison.label, amountMinor: Math.abs(comparison.differenceMinor), filter: { from, to } });
  if (frequentPurchases.length) insights.push({ id: 'frequent', title: `${frequentPurchases[0].title}: ${frequentPurchases[0].count} purchases`, body: `Recorded on ${frequentPurchases[0].distinctDays} different days. Small purchases can add up.`, amountMinor: frequentPurchases[0].expenseMinor, filter: { search: frequentPurchases[0].title } });
  const exceeded = plannedVsActual.filter(t => t.varianceMinor > 0);
  if (exceeded.length) insights.push({ id: 'planned-overrun', title: `${exceeded.length} completed tasks exceeded their estimates`, body: 'Only tasks with confirmed spending and an entered estimate are compared.', amountMinor: sumMinor(exceeded, 'varianceMinor'), filter: { exceededPlan: true } });
  return { range: { from, to, days: countDays, isIncomplete: to >= today || unresolvedTasks.length > 0, asOf: today }, totals, daily, categories, classifications, timeOfDay,
    plannedVsActual, plannedComparisonBasis: 'Tasks scheduled in the range, completed with confirmed spending; each task includes all its linked transactions.', unresolvedTasks,
    budgets, savingsGoals, comparison, projection, patterns: { frequentPurchases, weekendMinor, highestDay, lowestDay, highestExpense }, insights: insights.slice(0, 5) };
}
export function buildRecommendations(data, { today = iso(new Date()) } = {}) {
  validateRange(today, today);
  const from = shift(today, -29);
  const expenses = list(data, 'expenses').filter(e => within(e.expenseDate, from, today));
  const sufficientData = expenses.length >= 5 && new Set(expenses.map(e => e.expenseDate)).size >= 3;
  if (!sufficientData) return { sufficientData: false, explanation: 'Record at least five expenses across three days to generate suggestions based on your habits.', items: [] };
  const a = buildAnalytics(data, { from, to: today, today });
  const items = [];
  const reducible = expenses.filter(e => e.expenseClassification === 'non_essential');
  for (const [categoryId, entries] of group(reducible, 'categoryId').sort((a, b) => sumMinor(b[1]) - sumMinor(a[1])).slice(0, 3)) {
    const total = sumMinor(entries), reduction = Math.floor(total * 0.2);
    if (!reduction) continue;
    const name = labelCategory(data, categoryId);
    items.push({ id: `reduce-${categoryId || 'other'}`, title: `Review flexible ${name.toLowerCase()} spending`, observed: `You classified ${entries.length} purchases in ${name} as non-essential in the last 30 days.`, observedAmountMinor: total,
      why: 'Reducing optional purchases can leave more money available for your goals.', action: 'Consider a 20% smaller allowance for the next 30 days; adjust it to suit your needs.',
      estimatedSavingsMinor: reduction, estimated: true, filter: { categoryId: categoryId ?? null, classification: 'non_essential', from, to: today } });
  }
  const currentBudget = a.budgets.find(b => b.period === 'monthly' && within(today, b.startDate, b.endDate));
  if (currentBudget) {
    const daysLeft = days(today, monthEnd(today));
    const known = sumMinor(list(data, 'tasks').filter(t => t.involvesExpense && t.taskStatus !== 'completed' && within(t.scheduledDate, today, monthEnd(today))), 'plannedAmountMinor');
    const allowance = Math.floor(Math.max(0, currentBudget.remainingMinor - known) / daysLeft);
    items.push({ id: 'remaining-budget', title: 'Plan the rest of this month', observed: `Your monthly budget is ${currentBudget.utilizationPercent}% used; ${daysLeft} calendar days remain including today.`, observedAmountMinor: currentBudget.spentMinor,
      why: 'Reserving known upcoming costs makes the remaining allowance more realistic.', action: 'Use the suggested daily flexible allowance after reserving your upcoming task estimates.',
      suggestedDailyMinor: allowance, reservedUpcomingMinor: known, estimatedSavingsMinor: 0, estimated: true, filter: { from: monthStart(today), to: monthEnd(today) } });
  }
  if (!items.length) items.push({ id: 'classify', title: 'Review your expense classifications', observed: 'There is enough spending history, but no expenses marked non-essential to estimate a reduction.', observedAmountMinor: a.totals.unclassifiedMinor,
    why: 'A category alone does not tell us whether an expense is necessary.', action: 'Classify expenses you consider optional. Essential costs will not receive automatic reduction suggestions.', estimatedSavingsMinor: 0, estimated: true, filter: { classification: 'unclassified', from, to: today } });
  return { sufficientData, explanation: 'Suggestions use the last 30 days of recorded data. Potential savings are estimates, not money already saved.', items: items.slice(0, 5) };
}
export function buildPlan(data, { today = iso(new Date()), period = 'monthly' } = {}) {
  validateRange(today, today);
  if (!['weekly', 'monthly'].includes(period)) throw new RangeError('Plan period must be weekly or monthly.');
  const startDate = period === 'weekly' ? shift(weekStart(today), 7) : shift(monthEnd(today), 1);
  const endDate = period === 'weekly' ? shift(startDate, 6) : monthEnd(startDate);
  // Use a complete preceding period; current partial periods are never scaled without disclosure.
  const sourceEnd = period === 'weekly' ? shift(weekStart(today), -1) : shift(monthStart(today), -1);
  const sourceStart = period === 'weekly' ? shift(sourceEnd, -6) : monthStart(sourceEnd);
  const prior = list(data, 'expenses').filter(e => within(e.expenseDate, sourceStart, sourceEnd));
  const upcoming = list(data, 'tasks').filter(t => t.involvesExpense && t.taskStatus !== 'completed' && within(t.scheduledDate, startDate, endDate));
  const categoryIds = [...new Set([...prior.map(e => e.categoryId ?? null), ...upcoming.map(t => t.categoryId ?? null)])];
  const categories = categoryIds.map(categoryId => {
    const records = prior.filter(e => (e.categoryId ?? null) === categoryId);
    const previousMinor = sumMinor(records);
    const optionalMinor = sumMinor(records.filter(e => e.expenseClassification === 'non_essential'));
    const plannedMinor = sumMinor(upcoming.filter(t => (t.categoryId ?? null) === categoryId), 'plannedAmountMinor');
    const suggestedMinor = Math.max(plannedMinor, previousMinor - Math.floor(optionalMinor * 0.2));
    return { categoryId, name: labelCategory(data, categoryId), previousMinor, suggestedMinor, upcomingPlannedMinor: plannedMinor,
      reason: plannedMinor > previousMinor ? 'Reserves entered estimates for upcoming tasks.' : optionalMinor ? 'Reduces only spending you marked non-essential by 20%; necessary and unclassified spending is preserved.' : 'Preserves the previous period; no automatic reduction to essential or unclassified costs.' };
  });
  const scale = period === 'weekly' ? 7 / days(monthStart(startDate), monthEnd(startDate)) : 1;
  const expectedIncomeMinor = Math.round(money(data.preferences?.expectedMonthlyIncomeMinor) * scale);
  const targetSavings = Math.round(money(data.preferences?.monthlySavingsTargetMinor) * scale);
  const suggestedSpendingMinor = sumMinor(categories, 'suggestedMinor');
  const expectedEssentialMinor = sumMinor(prior.filter(e => e.expenseClassification === 'essential'));
  const availableMinor = balance(data).availableMinor;
  const resources = money(availableMinor + expectedIncomeMinor);
  const suggestedSavingsMinor = Math.min(targetSavings, Math.max(0, resources - suggestedSpendingMinor));
  const warnings = [];
  if (!prior.length) warnings.push('No expenses were recorded in the previous complete period. Enter your own estimates before accepting this plan.');
  if (resources < suggestedSpendingMinor) warnings.push('Expected resources do not cover this plan. Review optional spending and expected income; essential costs have not been automatically reduced.');
  if (targetSavings > suggestedSavingsMinor) warnings.push('The requested savings target exceeds the remaining estimated resources.');
  if (list(data, 'tasks').some(t => t.taskStatus === 'completed' && t.expenseStatus === 'pending')) warnings.push('Missing expense confirmations may overstate available money.');
  return { period, startDate, endDate, sourceStart, sourceEnd, estimated: true,
    explanation: 'Uses the previous complete period and entered upcoming task estimates. Expected income is a planning assumption and is not added to your recorded balance. Accept or edit amounts before creating budgets.',
    suggestedSpendingMinor, suggestedDailyMinor: Math.floor(suggestedSpendingMinor / days(startDate, endDate)), suggestedSavingsMinor, expectedIncomeMinor, expectedEssentialMinor,
    flexibleAllowanceMinor: sumMinor(prior.filter(e => e.expenseClassification === 'non_essential')) - sumMinor(categories, c => Math.max(0, c.previousMinor - c.suggestedMinor)),
    estimatedRemainingMinor: money(resources - suggestedSpendingMinor - suggestedSavingsMinor), availableMinor,
    potentialSavingsMinor: sumMinor(categories, c => Math.max(0, c.previousMinor - c.suggestedMinor)), categories, warnings };
}

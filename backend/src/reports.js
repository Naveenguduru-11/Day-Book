import PDFDocument from 'pdfkit';
import {buildAnalytics} from './analytics.js';
import {AppError} from './errors.js';

export const REPORT_SECTIONS = Object.freeze(['summary', 'expenses', 'income', 'categories', 'budgets', 'planned', 'tasks', 'savings']);
export function parseReportSections(raw) {
  if (raw === undefined) return undefined;
  if (typeof raw !== 'string') throw new AppError(400, 'validation', 'Choose valid, non-repeated report sections.');
  const sections = raw.split(',');
  if (!sections.every(section => REPORT_SECTIONS.includes(section)) || new Set(sections).size !== sections.length) throw new AppError(400, 'validation', 'Choose valid, non-repeated report sections.');
  return sections;
}
const csvCell = value => {
  let s = String(value ?? '');
  // Spreadsheet applications may interpret whitespace-prefixed text as a formula.
  if (typeof value !== 'number' && (/^[\s]*[=+\-@]/.test(s) || /^[\t\r]/.test(s))) s = "'" + s;
  return '"' + s.replaceAll('"', '""') + '"';
};
const within = (value, range) => value >= range.from && value <= range.to;
const selected = sections => new Set(sections ?? REPORT_SECTIONS);

export function csvReport(data, range, sections) {
  const a = buildAnalytics(data, range), include = selected(sections);
  const category = id => data.categories.find(c => c.id === id)?.name || 'Other';
  const rows = [['record_type','date','title','category','amount_minor','currency','task_id','classification_or_kind','notes']];
  const currency = data.preferences.currency, period = `${range.from} to ${range.to}`;
  if (include.has('summary')) for (const [key, value] of Object.entries(a.totals)) {
    if (typeof value !== 'number') continue;
    // Counts are not monetary values, so place them in notes without a currency.
    if (!key.endsWith('Minor')) rows.push(['summary_count',period,key,'','','','','',value]);
    else rows.push(['summary',period,key,'',value,currency,'','','']);
  }
  if (include.has('expenses')) for (const e of data.expenses.filter(e => within(e.expenseDate, range))) rows.push(['expense',e.expenseDate,e.title,category(e.categoryId),e.amountMinor,currency,e.taskId,e.expenseClassification,e.notes]);
  if (include.has('income')) for (const e of data.income.filter(e => within(e.incomeDate, range))) rows.push(['income',e.incomeDate,e.title,'',e.amountMinor,currency,'','',e.notes]);
  if (include.has('categories')) for (const e of a.categories) rows.push(['category_total',period,e.name,e.name,e.expenseMinor,currency,'','','']);
  if (include.has('budgets')) for (const b of a.budgets) rows.push(['budget_configured',b.startDate,b.period,category(b.categoryId),b.amountMinor,currency,'','','Budget period ends '+b.endDate],['budget_spent',b.startDate,b.period,category(b.categoryId),b.spentMinor,currency,'','','Budget period ends '+b.endDate],['budget_remaining',b.startDate,b.period,category(b.categoryId),b.remainingMinor,currency,'','','Budget period ends '+b.endDate]);
  if (include.has('planned')) for (const t of a.plannedVsActual) rows.push(['task_planned','',t.title,category(t.categoryId),t.plannedMinor,currency,t.taskId,'','Confirmed task comparison'],['task_actual','',t.title,category(t.categoryId),t.actualMinor,currency,t.taskId,'','Includes all transactions linked to task']);
  if (include.has('tasks')) for (const e of data.expenses.filter(e => e.taskId && within(e.expenseDate, range))) rows.push(['task_expense',e.expenseDate,e.title,category(e.categoryId),e.amountMinor,currency,e.taskId,e.expenseClassification,e.notes]);
  if (include.has('savings')) for (const e of data.savingsContributions.filter(e => within(e.contributionDate, range))) rows.push(['savings',e.contributionDate,data.savingsGoals.find(g => g.id === e.goalId)?.name || 'Savings','',e.amountMinor,currency,'',e.kind,e.notes]);
  rows.push(['disclosure','','Amounts are integer minor units; available money is based only on manual records. Savings allocations are separate from expenses.']);
  return '\ufeff' + rows.map(row => row.map(csvCell).join(',')).join('\r\n');
}

export async function pdfReport(data, range, sections) {
  const a = buildAnalytics(data, range), include = selected(sections ?? ['summary', 'categories', 'budgets']), chunks = [];
  const doc = new PDFDocument({size:'A4',margin:48,info:{Title:'Daybook financial report',Author:'Daybook'}});
  const result = new Promise((resolve,reject) => {doc.on('data',chunk => chunks.push(chunk));doc.on('end',() => resolve(Buffer.concat(chunks)));doc.on('error',reject);});
  const currency = data.preferences.currency, digits = new Intl.NumberFormat('en',{style:'currency',currency}).resolvedOptions().maximumFractionDigits;
  const amount = value => `${currency} ${(value / 10 ** digits).toFixed(digits)}`;
  const line = (text,options={}) => {if(doc.y > 740) doc.addPage();doc.fontSize(options.size || 10).fillColor(options.color || '#24372d').text(text,{lineGap:4,...options});};
  const heading = text => {if(doc.y > 700) doc.addPage();doc.moveDown();line(text,{size:14});doc.moveDown(0.4);};
  const expenses = data.expenses.filter(e => within(e.expenseDate, range)).sort((x,y) => x.expenseDate.localeCompare(y.expenseDate));
  const expenseLines = entries => {
    if (!entries.length) line('No expenses recorded in this period.');
    for (const e of entries) line(`${e.expenseDate}  ${e.title}  ${amount(e.amountMinor)}`);
  };
  line('Daybook financial report',{size:22});
  line(`${range.from} to ${range.to}`,{color:'#66736b'});
  if(include.has('summary')) {
    heading('Summary');
    line(`Spent: ${amount(a.totals.expenseMinor)} (${a.totals.transactionCount} ${a.totals.transactionCount === 1 ? 'expense' : 'expenses'})`);
    line(`Income: ${amount(a.totals.incomeMinor)}`);
    line(`Net savings movements: ${amount(a.totals.netSavingsMinor)}`);
    if(a.unresolvedTasks.length) line(`${a.unresolvedTasks.length} task expense confirmations are pending.`,{color:'#98590b'});
  }
  if(include.has('categories')) {heading('Category spending');if(!a.categories.length) line('No expenses recorded in this period.');for(const c of a.categories) line(`${c.name}: ${amount(c.expenseMinor)} (${c.percent}%)`);}
  if(include.has('budgets')) {heading('Budgets');if(!a.budgets.length) line('No budgets configured for this period.');for(const b of a.budgets) line(`${b.name}, ${b.startDate} to ${b.endDate}: ${amount(b.spentMinor)} used of ${amount(b.amountMinor)}; remaining ${amount(b.remainingMinor)}`);}
  if(include.has('planned')) {heading('Planned and actual task spending');if(!a.plannedVsActual.length) line('No completed tasks with confirmed spending and an entered estimate.');for(const t of a.plannedVsActual) line(`${t.title}: planned ${amount(t.plannedMinor)}, actual ${amount(t.actualMinor)}`);line('Actual amounts include all transactions linked to tasks scheduled in this period.',{color:'#66736b'});}
  if(include.has('expenses')) {heading('Expenses');expenseLines(expenses);}
  if(include.has('tasks')) {
    heading('Task-related spending');
    const linked = expenses.filter(e => e.taskId);
    if (include.has('expenses')) line(`${linked.length} linked ${linked.length === 1 ? 'expense' : 'expenses'}: ${amount(a.totals.taskExpenseMinor)} (listed under Expenses).`);
    else expenseLines(linked);
  }
  if(include.has('income')) {heading('Income');const income=data.income.filter(e => within(e.incomeDate,range));if(!income.length) line('No income recorded in this period.');for(const e of income) line(`${e.incomeDate}  ${e.title}  ${amount(e.amountMinor)}`);}
  if(include.has('savings')) {heading('Savings movements');const savings=data.savingsContributions.filter(e => within(e.contributionDate,range));if(!savings.length) line('No savings movements recorded in this period.');for(const e of savings) line(`${e.contributionDate}  ${data.savingsGoals.find(g => g.id === e.goalId)?.name || 'Savings'}  ${e.kind}: ${amount(e.amountMinor)}`);}
  doc.end();return result;
}

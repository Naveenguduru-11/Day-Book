import test from 'node:test';
import assert from 'node:assert/strict';
import {inflateSync} from 'node:zlib';
import {csvReport,pdfReport,parseReportSections,REPORT_SECTIONS} from '../src/reports.js';

const range = {from:'2026-11-01',to:'2026-11-30',today:'2026-11-30'};
const data = () => ({user:{name:'Person'},preferences:{currency:'INR',openingBalanceMinor:0},categories:[{id:'food',name:'Food'}],tasks:[],expenses:[],income:[],budgets:[],savingsGoals:[],savingsContributions:[]});
const rows = csv => csv.replace(/^\ufeff/,'').split('\r\n');

test('report sections accept only unique known keys', () => {
  assert.equal(parseReportSections(undefined),undefined);
  assert.deepEqual(parseReportSections('income,savings'),['income','savings']);
  for (const invalid of ['', 'income,', 'unknown', 'income,income', ['income','savings']]) {
    assert.throws(() => parseReportSections(invalid), e => e.status === 400 && e.code === 'validation');
  }
  assert.deepEqual(parseReportSections(REPORT_SECTIONS.join(',')),REPORT_SECTIONS);
});

test('selected CSV sections filter dates and distinguish task transactions', () => {
  const d = data();
  d.expenses.push({id:'a',title:'Lunch',categoryId:'food',expenseDate:'2026-11-03',amountMinor:1200,taskId:'t',expenseClassification:'essential'}, {id:'b',title:'Outside range',expenseDate:'2026-10-31',amountMinor:900,expenseClassification:'essential'}, {id:'c',title:'Bus',expenseDate:'2026-11-04',amountMinor:200,expenseClassification:'essential'});
  d.income.push({title:'Pay',incomeDate:'2026-11-05',amountMinor:20000});
  const csv = csvReport(d,range,['tasks']);
  assert.match(csv,/"task_expense","2026-11-03","Lunch"/);
  assert.doesNotMatch(csv,/Outside range|Bus|Pay|"income"|"summary"/);
  const income = csvReport(d,range,['income']);
  assert.match(income,/"income","2026-11-05","Pay"/);
  assert.doesNotMatch(income,/Lunch|"expense"|"task_expense"/);
});

test('CSV avoids spreadsheet formulas and places non-monetary counts outside amount and currency columns', () => {
  const d = data();
  d.expenses.push({title:'  =HYPERLINK("bad")',notes:'\t@SUM(1)',expenseDate:'2026-11-03',amountMinor:1200,expenseClassification:'essential'});
  const csv = csvReport(d,range,['summary','expenses']);
  assert.match(csv,/"'  =HYPERLINK\(""bad""\)"/);
  assert.match(csv,/"'\t@SUM\(1\)"/);
  assert.ok(rows(csv).some(row => row === '"summary_count","2026-11-01 to 2026-11-30","transactionCount","","","","","","1"'));
  assert.ok(rows(csv).some(row => row.includes('"expenseMinor","","1200","INR"')));
});

test('empty exports do not invent transactions, and PDF generation supports each selection', async () => {
  const d = data();
  const csv = csvReport(d,range);
  assert.doesNotMatch(csv,/^"(?:expense|income|savings|task_expense)",/m);
  for (const section of REPORT_SECTIONS) {
    const pdf = await pdfReport(d,range,[section]);
    assert.equal(pdf.subarray(0,5).toString(),'%PDF-');
    assert.ok(pdf.length > 1000);
  }
});

// Read PDFKit's compressed text streams to verify the exported content, not only its header.
function pdfText(pdf) {
  const bytes = pdf.toString('latin1');
  let at = 0, content = '';
  while ((at = bytes.indexOf('stream\n',at)) >= 0) {
    const end = bytes.indexOf('\nendstream',at);
    if (end < 0) break;
    try { content += inflateSync(pdf.subarray(at + 7,end)).toString('latin1'); } catch {}
    at = end + 10;
  }
  return [...content.matchAll(/<([0-9a-f]+)>/gi)].map(m => Buffer.from(m[1],'hex').toString('latin1')).join('');
}

test('default PDF presents concise filtered totals without an expense ledger', async () => {
  const d = data();
  d.expenses.push({title:'Lunch',categoryId:'food',expenseDate:'2026-11-03',amountMinor:1200,taskId:'t'}, {title:'Outside range',categoryId:'food',expenseDate:'2026-10-31',amountMinor:900});
  d.income.push({title:'Salary',incomeDate:'2026-11-05',amountMinor:20000});
  const text = pdfText(await pdfReport(d,range));
  assert.match(text,/Spent: INR 12\.00 \(1 expense\)/);
  assert.match(text,/Income: INR 200\.00/);
  assert.match(text,/Food: INR 12\.00 \(100%\)/);
  assert.doesNotMatch(text,/Lunch|Outside range|Salary|Expense ledger|Transaction Count/);
});

test('PDF selected expense and task sections do not duplicate linked entries', async () => {
  const d = data();
  d.expenses.push({title:'Lunch',categoryId:'food',expenseDate:'2026-11-03',amountMinor:1200,taskId:'t'});
  const text = pdfText(await pdfReport(d,range,['expenses','tasks']));
  assert.equal((text.match(/Lunch/g) || []).length,1);
  assert.match(text,/1 linked expense: INR 12\.00/);
  assert.doesNotMatch(text,/Category spending|Summary/);
});

test('PDF includes only selected income records and excludes out-of-range records', async () => {
  const d = data();
  d.income.push({title:'Salary',incomeDate:'2026-11-07',amountMinor:10000}, {title:'Old salary',incomeDate:'2026-10-01',amountMinor:9000});
  d.expenses.push({title:'Unselected expense',expenseDate:'2026-11-08',amountMinor:100,expenseClassification:'essential'});
  const pdf = await pdfReport(d,range,['income']);
  const text = pdfText(pdf);
  assert.match(text,/Salary/);
  assert.doesNotMatch(text,/Old salary|Unselected expense|Expense ledger/);
});

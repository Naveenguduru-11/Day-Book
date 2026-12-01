import {randomUUID,createHash} from 'node:crypto';
import {Task,Expense,Income,Category,Budget,Goal,Contribution,Notification,DailyReview,Preferences,CommandReceipt,Tombstone,plain} from './models.js';
import {commandInput,completionInput,schemas} from './validation.js';
import {assert,AppError} from './errors.js';
import {transaction} from './auth.js';
import {refreshMissingNotification,reconcileTask} from './notifications.js';
import {safeTotal} from './util.js';
const models={task:Task,expense:Expense,income:Income,category:Category,budget:Budget,goal:Goal,contribution:Contribution,notification:Notification,dailyReview:DailyReview,preferences:Preferences};
const fields={task:['title','description','scheduledDate','scheduledTime','categoryId','priority','involvesExpense','plannedAmountMinor','recurrence','reminderTime'],expense:['taskId','title','amountMinor','categoryId','expenseDate','expenseTime','notes','expenseClassification','clientRecordId'],income:['title','amountMinor','incomeDate','notes'],category:['name'],budget:['period','amountMinor','categoryId','startDate'],goal:['name','targetAmountMinor','targetDate'],contribution:['goalId','amountMinor','kind','contributionDate','notes'],dailyReview:['date','confirmed','snoozedUntil'],preferences:['currency','timezone','openingBalanceMinor','expectedMonthlyIncomeMinor','monthlySavingsTargetMinor','reminderTime','notificationsEnabled','theme']};
function canonical(value){if(Array.isArray(value))return value.map(canonical);if(value&&typeof value==='object')return Object.fromEntries(Object.keys(value).sort().map(key=>[key,canonical(value[key])]));return value;}
function digest(command){return createHash('sha256').update(JSON.stringify(canonical(command))).digest('hex');}
async function owned(model,userId,id,session,label){if(!id)return;assert(await model.findOneAndUpdate({_id:id,userId},{$inc:{guardVersion:1}},{session,new:true}),400,'invalid_reference',`${label} does not exist in your account.`);}
async function checkVersion(existing,baseVersion){if(!existing)assert(baseVersion===0,409,'conflict','This record was removed or is no longer available. Refresh before editing.');else assert(baseVersion===existing.version,409,'conflict','This record changed on another device. Review the latest version before saving.');}
async function validateSavings(userId,goalId,session){await Goal.updateOne({_id:goalId,userId},{$inc:{guardVersion:1}},{session});const entries=await Contribution.find({userId,goalId}).sort({contributionDate:1,kind:1,_id:1}).session(session).lean();let total=0;for(const entry of entries){total=safeTotal([total,entry.kind==='withdrawal'?-entry.amountMinor:entry.amountMinor]);assert(total>=0,400,'insufficient_savings','This change would withdraw more than was allocated to the goal on that date.');}}
async function upsert(userId,kind,command,existing,session){
 const prior=existing?Object.fromEntries(fields[kind].filter(key=>existing[key]!==undefined).map(key=>[key,existing[key] instanceof Date?existing[key].toISOString():existing[key]])):{};
 const input=schemas[kind].parse({...prior,...command.payload});
 if(input.categoryId)await owned(Category,userId,input.categoryId,session,'Category');
 if(kind==='task'){
  if(!input.involvesExpense){assert(!await Expense.exists({userId,taskId:command.recordId}).session(session),400,'linked_expenses','Remove linked expenses before changing this to a non-spending task.');input.plannedAmountMinor=null;}
  input.expenseStatus=input.involvesExpense?(existing?.involvesExpense?existing.expenseStatus:existing?.taskStatus==='completed'?'pending':'awaiting'):'not_applicable';
  if(existing&&(existing.scheduledDate!==input.scheduledDate||existing.recurrence!==input.recurrence)){input.generatedThrough=null;input.recurrenceAnchorDate=input.scheduledDate;}
 }
 if(kind==='expense'){
  assert(!input.clientRecordId||input.clientRecordId===command.recordId,400,'invalid_client_id','clientRecordId must equal the record ID.');input.clientRecordId=command.recordId;
  if(input.taskId){const task=await Task.findOne({_id:input.taskId,userId}).session(session);assert(task?.involvesExpense,400,'invalid_reference','Select one of your spending-related tasks.');}
 }
 if(kind==='category')input.normalizedName=input.name.toLocaleLowerCase('en');
 if(kind==='contribution')await owned(Goal,userId,input.goalId,session,'Savings goal');
 if(kind==='preferences'&&input.currency!==undefined&&existing.currency!==input.currency){const anyMoney=existing.openingBalanceMinor!==0||existing.expectedMonthlyIncomeMinor!==0||existing.monthlySavingsTargetMinor!==0||await Expense.exists({userId}).session(session)||await Income.exists({userId}).session(session)||await Contribution.exists({userId}).session(session)||await Budget.exists({userId}).session(session)||await Task.exists({userId,plannedAmountMinor:{$gt:0}}).session(session);assert(!anyMoney,400,'currency_locked','Currency cannot change while monetary records or balances exist. Export and clear your records first; amounts are never automatically converted.');}
 if(kind==='dailyReview'){
  assert(!input.confirmed||!await Task.exists({userId,scheduledDate:input.date,involvesExpense:true,taskStatus:'completed',expenseStatus:'pending'}).session(session),400,'pending_expenses','Resolve pending expense confirmations before confirming the daily review.');
  if(input.confirmed)input.snoozedUntil=null;
 }
 let record;
 if(existing){Object.assign(existing,input);existing.version+=1;record=await existing.save({session});}
 else [record]=await models[kind].create([{_id:command.recordId,userId,...input}],{session});
 if(kind==='task')await refreshMissingNotification(record,session);
 if(kind==='expense'){await reconcileTask(userId,existing?.$locals?.oldTaskId||null,session);await reconcileTask(userId,input.taskId,session);}
 if(kind==='contribution'){await validateSavings(userId,input.goalId,session);if(existing?.$locals?.oldGoalId&&existing.$locals.oldGoalId!==input.goalId)await validateSavings(userId,existing.$locals.oldGoalId,session);}
 if(kind==='dailyReview'&&input.confirmed)await Notification.updateMany({userId,dedupeKey:`review:${input.date}`,resolvedAt:null},{$set:{resolvedAt:new Date()},$inc:{version:1}},{session});
 return record;
}
async function remove(userId,kind,command,existing,session){
 assert(existing,409,'conflict','This record no longer exists.');
 if(kind==='category'){for(const model of [Task,Expense,Budget])assert(!await model.exists({userId,categoryId:existing._id}).session(session),400,'category_in_use','Reassign records using this category before deleting it.');}
 if(kind==='goal')assert(!await Contribution.exists({userId,goalId:existing._id}).session(session),400,'goal_in_use','A goal with savings history cannot be deleted. Remove its contributions and withdrawals first.');
 if(kind==='task'){
  await Expense.updateMany({userId,taskId:existing._id},{$set:{taskId:null},$inc:{version:1}},{session});
  await Notification.updateMany({userId,taskId:existing._id,resolvedAt:null},{$set:{resolvedAt:new Date()},$inc:{version:1}},{session});
 }
 await models[kind].deleteOne({_id:existing._id,userId},{session});
 await Tombstone.create([{_id:randomUUID(),userId,collection:kind,recordId:existing._id}],{session});
 if(kind==='expense')await reconcileTask(userId,existing.taskId,session);
 if(kind==='contribution')await validateSavings(userId,existing.goalId,session);
 return null;
}
async function complete(userId,command,task,session){
 assert(task,409,'conflict','This task no longer exists.');const input=completionInput.parse(command.payload);
 const linkedCount=await Expense.countDocuments({userId,taskId:task._id}).session(session);
 if(input.action==='no_expense')assert(linkedCount===0,400,'linked_expenses','This task has recorded expenses. Remove incorrect entries explicitly before confirming no spending.');
 if(input.action==='expense'){
  assert(task.involvesExpense,400,'not_spending_task','Enable spending for this task before recording a linked expense.');
  const {id,...expense}=input.expense;
  await owned(Category,userId,expense.categoryId,session,'Category');
  assert(!await Tombstone.exists({userId,collection:'expense',recordId:id}).session(session),409,'conflict','This expense was deleted. Use a new record ID.');
  assert(!await Expense.exists({_id:id}).session(session),409,'conflict','An expense with this identifier already exists. Refresh before recording it again.');
  await Expense.create([{_id:id,userId,...expense,taskId:task._id,clientRecordId:id}],{session});
 }
 if(input.action==='later')assert(task.involvesExpense,400,'not_spending_task','A non-spending task has no expense to confirm.');
 task.taskStatus=input.action==='reopen'?'pending':'completed';task.completedAt=task.taskStatus==='completed'?new Date():null;
 task.expenseStatus=!task.involvesExpense?'not_applicable':input.action==='expense'||linkedCount>0?'recorded':input.action==='no_expense'?'no_expense':input.action==='reopen'?'awaiting':'pending';
 task.version+=1;await task.save({session});await refreshMissingNotification(task,session);return task;
}
async function applyOne(userId,raw){
 const command=commandInput.parse(raw);const fingerprint=digest(command);const [kind,action]=command.type.split('.');const model=models[kind];
 return transaction(async session=>{
  const receipt=await CommandReceipt.findOne({userId,commandId:command.id}).session(session);
  if(receipt){assert(receipt.digest===fingerprint,409,'idempotency_mismatch','This command identifier was already used for different data.');const record=await model.findOne({_id:command.recordId,userId}).session(session);return {id:command.id,status:'duplicate',recordId:command.recordId,record:plain(record)};}
  await Preferences.updateOne({userId},{$inc:{guardVersion:1}},{session});
  const existing=await model.findOne({_id:command.recordId,userId}).session(session);
  if(existing?.taskId)existing.$locals.oldTaskId=existing.taskId;
  if(existing?.goalId)existing.$locals.oldGoalId=existing.goalId;
  if(!existing){assert(!await Tombstone.exists({userId,collection:kind,recordId:command.recordId}).session(session),409,'conflict','This record was deleted on another device. Create a new record or discard this change.');if(kind==='preferences')throw new AppError(409,'conflict','Refresh your preferences before editing.');}
  await checkVersion(existing,command.baseVersion);
  let record;
  if(action==='delete')record=await remove(userId,kind,command,existing,session);
  else if(action==='complete')record=await complete(userId,command,existing,session);
  else if(kind==='notification'){
   assert(existing,409,'conflict','This notification is unavailable.');assert(Object.keys(command.payload).length===0,400,'validation','Notification actions do not accept extra fields.');
   if(action==='dismiss')assert(existing.kind!=='missing_expense'||existing.resolvedAt,400,'unresolved_expense','Record the expense or confirm no spending to resolve this notification.');
   existing[action==='read'?'readAt':'dismissedAt']=new Date();existing.version+=1;record=await existing.save({session});
  }else record=await upsert(userId,kind,command,existing,session);
  await CommandReceipt.create([{_id:randomUUID(),userId,commandId:command.id,digest:fingerprint,recordId:command.recordId,type:command.type}],{session});
  return {id:command.id,status:'applied',recordId:command.recordId,record:plain(record)};
 });
}
export async function executeCommand(userId,command){try{return await applyOne(userId,command);}catch(error){
 if(error.code===11000){const receipt=await CommandReceipt.findOne({userId,commandId:command?.id});if(receipt){try{return await applyOne(userId,command);}catch(retryError){error=retryError;}}else error=new AppError(409,'conflict','This record or unique combination already exists. Refresh before saving.');}
 if(error.status||error.name==='ZodError')return {id:command?.id||null,status:error.status===409?'conflict':'error',code:error.code||'validation',message:error.name==='ZodError'?error.issues.map(i=>`${i.path.join('.')}: ${i.message}`).join('; '):error.message};throw error;
}}
export async function executeBatch(userId,commands){const results=[];for(const command of commands)results.push(await executeCommand(userId,command));return {results};}



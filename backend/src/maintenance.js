import {Task,Expense,Preferences,Notification,DailyReview,Budget,Goal,Contribution,Tombstone} from './models.js';
import {transaction} from './auth.js';
import {createNotification,refreshMissingNotification} from './notifications.js';
import {addDays,localClock,periodEnd,stableId,safeTotal} from './util.js';
function nextOccurrence(previous,anchor,recurrence){if(recurrence==='daily')return addDays(previous,1);if(recurrence==='weekly')return addDays(previous,7);const p=new Date(previous+'T00:00:00Z');const day=Number(anchor.slice(8,10));const last=new Date(Date.UTC(p.getUTCFullYear(),p.getUTCMonth()+2,0)).getUTCDate();return new Date(Date.UTC(p.getUTCFullYear(),p.getUTCMonth()+1,Math.min(day,last))).toISOString().slice(0,10);}
export async function maintainUser(userId,now=new Date()){
 return transaction(async session=>{
  const prefs=await Preferences.findOne({userId}).session(session);if(!prefs)return {generated:0};const clock=localClock(prefs.timezone,now);const horizon=addDays(clock.date,7);let generated=0;
  const roots=await Task.find({userId,recurrence:{$ne:'none'},recurrenceRootId:null}).session(session);
  for(const root of roots){const anchor=root.recurrenceAnchorDate||root.scheduledDate;let cursor=root.generatedThrough||root.scheduledDate;let iterations=0;
   for(let date=nextOccurrence(cursor,anchor,root.recurrence);date<=horizon&&iterations<100;date=nextOccurrence(cursor,anchor,root.recurrence)){
    iterations+=1;const id=stableId(`recurring:${userId}:${root._id}:${date}`);
    if(!await Tombstone.exists({userId,collection:'task',recordId:id}).session(session)){
     const created=await Task.updateOne({_id:id,userId},{$setOnInsert:{_id:id,userId,version:1,title:root.title,description:root.description,scheduledDate:date,scheduledTime:root.scheduledTime,categoryId:root.categoryId,priority:root.priority,involvesExpense:root.involvesExpense,plannedAmountMinor:root.plannedAmountMinor,taskStatus:'pending',expenseStatus:root.involvesExpense?'awaiting':'not_applicable',recurrence:'none',reminderTime:root.reminderTime,completedAt:null,recurrenceRootId:root._id}},{upsert:true,session,runValidators:true});generated+=created.upsertedCount||0;
    }cursor=date;
   }
   if(cursor!==root.generatedThrough){root.generatedThrough=cursor;root.recurrenceAnchorDate=anchor;await root.save({session});}
  }
  const missing=await Task.find({userId,involvesExpense:true,taskStatus:'completed',expenseStatus:'pending'}).session(session);
  for(const task of missing)await refreshMissingNotification(task,session);
  if(!prefs.notificationsEnabled)return {generated};
  const due=await Task.find({userId,scheduledDate:clock.date,taskStatus:'pending',$or:[{recurrenceRootId:{$ne:null}},{recurrence:{$ne:'none'}},{reminderTime:{$ne:null}}]}).session(session);
  for(const task of due){const reminder=task.reminderTime||task.scheduledTime||'00:00';if(clock.time>=reminder)await createNotification(userId,{kind:'recurring',title:'Task reminder',body:`${task.title} is scheduled for today.`,taskId:task._id,dedupeKey:`task-due:${task._id}:${clock.date}`},session);}
  const review=await DailyReview.findOne({userId,date:clock.date}).session(session);
  if(clock.time>=prefs.reminderTime&&!review?.confirmed&&(!review?.snoozedUntil||review.snoozedUntil<=now))await createNotification(userId,{kind:'daily_review',title:'Review today’s expenses',body:'Have you recorded all your expenses today?',dedupeKey:`review:${clock.date}`},session);
  const budgets=await Budget.find({userId,startDate:{$lte:clock.date}}).session(session);
  for(const budget of budgets){const end=periodEnd(budget.startDate,budget.period);if(end<clock.date)continue;const result=await Expense.aggregate([{$match:{userId,expenseDate:{$gte:budget.startDate,$lte:clock.date},...(budget.categoryId?{categoryId:budget.categoryId}:{})}},{$group:{_id:null,total:{$sum:'$amountMinor'}}}]).session(session);const spent=result[0]?.total||0;const level=spent>budget.amountMinor?'exceeded':budget.amountMinor>0&&spent>=budget.amountMinor*0.8?'warning':null;
   const keys=[`budget:${budget._id}:warning`,`budget:${budget._id}:exceeded`];
   await Notification.updateMany({userId,dedupeKey:{$in:keys.filter(key=>key!==`budget:${budget._id}:${level}`)},resolvedAt:null},{$set:{resolvedAt:now},$inc:{version:1}},{session});
   if(level)await createNotification(userId,{kind:'budget',title:level==='exceeded'?'Budget exceeded':'Budget is nearly used',body:budget.amountMinor>0?`You have used ${Math.round(spent/budget.amountMinor*100)}% of your ${budget.period} budget.`:`You recorded spending against a zero ${budget.period} budget.`,dedupeKey:`budget:${budget._id}:${level}`},session);
  }
  const goals=await Goal.find({userId,targetDate:{$gte:clock.date,$lte:addDays(clock.date,30)}}).session(session);
  for(const goal of goals){const rows=await Contribution.find({userId,goalId:goal._id,contributionDate:{$lte:clock.date}}).session(session).lean();const saved=safeTotal(rows.map(x=>x.kind==='withdrawal'?-x.amountMinor:x.amountMinor));if(saved<goal.targetAmountMinor)await createNotification(userId,{kind:'savings',title:'Savings goal check-in',body:`Review your contributions toward “${goal.name}”, due ${goal.targetDate}.`,dedupeKey:`goal:${goal._id}:${clock.date.slice(0,7)}`},session);}
  return {generated};
 });
}
export function startMaintenance({intervalMs=60000,onError=()=>console.error('Scheduled maintenance failed.')}={}){let running=false;const tick=async()=>{if(running)return;running=true;try{for await(const pref of Preferences.find().select('userId').cursor()){try{await maintainUser(pref.userId);}catch(error){onError(error);}}}finally{running=false;}};const timer=setInterval(()=>void tick(),intervalMs);timer.unref();return ()=>clearInterval(timer);}

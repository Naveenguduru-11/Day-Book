import {Notification,Task,Expense} from './models.js';
import {stableId} from './util.js';
export async function createNotification(userId,{kind,title,body,taskId=null,dedupeKey},session) {
 const id=stableId(kind==='missing_expense'?dedupeKey:`${userId}:${dedupeKey}`);
 await Notification.updateOne({userId,dedupeKey},{$setOnInsert:{_id:id,userId,kind,title,body,taskId,dedupeKey,version:1,readAt:null,resolvedAt:null,dismissedAt:null}},{upsert:true,session,runValidators:true});
 return id;
}
export async function refreshMissingNotification(task,session) {
 const pending=task.involvesExpense&&task.taskStatus==='completed'&&task.expenseStatus==='pending';
 const dedupeKey=`missing:${task._id}`;
 if(pending){const id=await createNotification(task.userId,{kind:'missing_expense',title:'Expense amount needed',body:`You completed “${task.title}”. Record the amount or confirm that nothing was spent.`,taskId:task._id,dedupeKey},session);await Notification.updateOne({_id:id,userId:task.userId,resolvedAt:{$ne:null}},{$set:{resolvedAt:null,readAt:null,dismissedAt:null},$inc:{version:1}},{session});}
 else await Notification.updateMany({userId:task.userId,dedupeKey,resolvedAt:null},{$set:{resolvedAt:new Date()},$inc:{version:1}},{session});
}
export async function reconcileTask(userId,taskId,session){if(!taskId)return;const task=await Task.findOneAndUpdate({_id:taskId,userId},{$inc:{guardVersion:1}},{session,new:true});if(!task)return;const count=await Expense.countDocuments({userId,taskId}).session(session);const status=count?'recorded':(!task.involvesExpense?'not_applicable':task.expenseStatus==='no_expense'?'no_expense':task.taskStatus==='completed'?'pending':'awaiting');if(status!==task.expenseStatus){task.expenseStatus=status;task.version+=1;await task.save({session});}await refreshMissingNotification(task,session);}


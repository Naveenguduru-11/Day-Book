import {Preferences,collections,publicUser,plain,Expense,Income,Contribution,Task} from './models.js';
import {transaction} from './auth.js';
export async function snapshot(user){return transaction(async session=>{const data={user:publicUser(user),preferences:plain(await Preferences.findOne({userId:user._id}).session(session))};for(const [name,model]of Object.entries(collections)){data[name]=(await model.find({userId:user._id}).sort({createdAt:1,_id:1}).session(session).lean()).map(plain);}return {data,serverTime:new Date().toISOString()};});}
export async function databaseTotals(userId,{from,to}){
 const range={$gte:from||'1900-01-01',$lte:to||'2200-12-31'};
 return transaction(async session=>{
  const [expense={totalMinor:0,count:0,byDate:[],byCategory:[],byTask:[]}]=await Expense.aggregate([{$match:{userId,expenseDate:range}},{$facet:{summary:[{$group:{_id:null,totalMinor:{$sum:'$amountMinor'},count:{$sum:1}}}],byDate:[{$group:{_id:'$expenseDate',amountMinor:{$sum:'$amountMinor'}}},{$sort:{_id:1}}],byCategory:[{$group:{_id:'$categoryId',amountMinor:{$sum:'$amountMinor'}}},{$sort:{amountMinor:-1}}],byTask:[{$group:{_id:'$taskId',amountMinor:{$sum:'$amountMinor'}}}]}},{$project:{totalMinor:{$ifNull:[{$arrayElemAt:['$summary.totalMinor',0]},0]},count:{$ifNull:[{$arrayElemAt:['$summary.count',0]},0]},byDate:1,byCategory:1,byTask:1}}]).session(session);
  const income=await Income.aggregate([{$match:{userId,incomeDate:range}},{$group:{_id:null,totalMinor:{$sum:'$amountMinor'}}}]).session(session);
  const savings=await Contribution.aggregate([{$match:{userId,contributionDate:range}},{$group:{_id:null,totalMinor:{$sum:{$cond:[{$eq:['$kind','withdrawal']},{$multiply:['$amountMinor',-1]},'$amountMinor']}}}}]).session(session);
  return {expenses:expense,incomeMinor:income[0]?.totalMinor||0,netSavingsMinor:savings[0]?.totalMinor||0};
 });
}

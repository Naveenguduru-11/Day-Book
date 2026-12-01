import test, {after, before} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import mongoose from 'mongoose';
import request from 'supertest';
import {createApp} from '../src/app.js';
import {initializeIndexes} from '../src/models.js';

const config={NODE_ENV:'test',JWT_SECRET:'integration-test-secret-at-least-32-characters',CORS_ORIGINS:'http://localhost:8080',WEB_APP_URL:'http://localhost:8080',ACCESS_TOKEN_MINUTES:15,REFRESH_TOKEN_DAYS:30,BCRYPT_ROUNDS:10,TRUST_PROXY:'false'};
const app=createApp(config);
const api='/api/v1';
const id=()=>randomUUID();
const key=()=>({'Idempotency-Key':id()});
const bearer=token=>({Authorization:`Bearer ${token}`});

(process.env.TEST_HTTP || process.env.TEST_MONGODB_URI ? test : test.skip)('HTTP health, authentication boundary, validation, and unknown routes',async()=>{
  assert.equal((await request(app).get('/health')).body.status,'ok');
  const unauthorized=await request(app).get(`${api}/snapshot`);
  assert.equal(unauthorized.status,401);
  assert.equal(unauthorized.body.error.code,'unauthorized');
  const invalid=await request(app).post(`${api}/auth/register`).send({name:'',email:'invalid',password:'short'});
  assert.equal(invalid.status,400);
  assert.equal(invalid.body.error.code,'validation');
  assert.equal((await request(app).get('/does-not-exist')).status,404);
});

// Set TEST_MONGODB_URI to a dedicated replica-set database. The suite drops it.
const mongoUri=process.env.TEST_MONGODB_URI;
const dbTest=mongoUri?test:test.skip;
if(mongoUri){
  before(async()=>{await mongoose.connect(mongoUri);await mongoose.connection.dropDatabase();await initializeIndexes();});
  after(async()=>{await mongoose.connection.dropDatabase();await mongoose.disconnect();});
}

dbTest('transactional API: task spending, sync conflicts, isolation and account deletion',async()=>{
  const signup=async(email)=>{const response=await request(app).post(`${api}/auth/register`).send({name:'Test Person',email,password:'long-password-123'});assert.equal(response.status,201,JSON.stringify(response.body));return response.body;};
  const alice=await signup(`alice-${id()}@example.test`);
  const bob=await signup(`bob-${id()}@example.test`);
  const auth=bearer(alice.accessToken);
  const category=(await request(app).get(`${api}/categories`).set(auth)).body.items[0];
  const ordinary=await request(app).post(`${api}/tasks`).set(auth).set(key()).send({title:'Ordinary task',scheduledDate:'2026-11-30',involvesExpense:false});
  assert.equal(ordinary.status,200,JSON.stringify(ordinary.body));
  assert.equal(ordinary.body.record.expenseStatus,'not_applicable');
  const noEstimate=await request(app).post(`${api}/tasks`).set(auth).set(key()).send({title:'Spending task without estimate',scheduledDate:'2026-11-30',involvesExpense:true});
  assert.equal(noEstimate.status,200,JSON.stringify(noEstimate.body));
  assert.equal(noEstimate.body.record.plannedAmountMinor,null);
  const taskId=id();
  const task=await request(app).post(`${api}/tasks`).set(auth).set(key()).send({id:taskId,title:'Groceries',scheduledDate:'2026-11-30',involvesExpense:true,plannedAmountMinor:50000,categoryId:category.id});
  assert.equal(task.status,200,JSON.stringify(task.body));
  assert.equal(task.body.record.expenseStatus,'awaiting');
  const pending=await request(app).post(`${api}/tasks/${taskId}/complete`).set(auth).set(key()).send({baseVersion:task.body.record.version,action:'later'});
  assert.equal(pending.body.record.expenseStatus,'pending');
  let notifications=await request(app).get(`${api}/notifications`).set(auth);
  assert.equal(notifications.body.items.filter(n=>n.kind==='missing_expense'&&!n.resolvedAt).length,1);
  const expenseId=id(), commandId=id();
  const command={id:commandId,type:'expense.upsert',recordId:expenseId,baseVersion:0,payload:{taskId,title:'Milk',amountMinor:15000,categoryId:category.id,expenseDate:'2026-11-30'}};
  let sync=await request(app).post(`${api}/sync`).set(auth).send({commands:[command,command]});
  assert.deepEqual(sync.body.results.map(x=>x.status),['applied','duplicate']);
  sync=await request(app).post(`${api}/sync`).set(auth).send({commands:[{...command,payload:{...command.payload,amountMinor:16000}}]});
  assert.equal(sync.body.results[0].status,'conflict');
  assert.equal(sync.body.results[0].code,'idempotency_mismatch');
  const extra=await request(app).post(`${api}/expenses`).set(auth).set(key()).send({title:'Bread',amountMinor:5000,taskId,expenseDate:'2026-11-30'});
  assert.equal(extra.status,200,JSON.stringify(extra.body));
  let snapshot=await request(app).get(`${api}/snapshot`).set(auth);
  assert.equal(snapshot.body.data.expenses.reduce((sum,x)=>sum+x.amountMinor,0),20000);
  assert.equal(snapshot.body.data.tasks.find(x=>x.id===taskId).expenseStatus,'recorded');
  notifications=await request(app).get(`${api}/notifications`).set(auth);
  assert.equal(notifications.body.items.filter(n=>n.kind==='missing_expense'&&!n.resolvedAt).length,0);
  const stale=await request(app).patch(`${api}/expenses/${expenseId}`).set(auth).set(key()).send({baseVersion:0,amountMinor:20000});
  assert.equal(stale.status,409);
  const forbidden=await request(app).get(`${api}/tasks/${taskId}`).set(bearer(bob.accessToken));
  assert.equal(forbidden.status,404);
  const linked=await request(app).post(`${api}/expenses`).set(bearer(bob.accessToken)).set(key()).send({taskId,title:'Forbidden',amountMinor:100,expenseDate:'2026-11-30'});
  assert.equal(linked.status,400);
  assert.equal(linked.body.error.code,'invalid_reference');
  const analytics=await request(app).get(`${api}/analytics?from=2026-11-30&to=2026-11-30`).set(auth);
  assert.equal(analytics.status,200,JSON.stringify(analytics.body));
  assert.equal(analytics.body.databaseTotals.expenses.totalMinor,20000);
  const remove=await request(app).delete(`${api}/profile`).set(auth).send({password:'long-password-123'});
  assert.equal(remove.status,204);
  assert.equal((await request(app).get(`${api}/snapshot`).set(auth)).status,401);
  assert.equal((await request(app).get(`${api}/profile`).set(bearer(bob.accessToken))).status,200);
});

dbTest('refresh token rotation rejects replay and invalidates the session',async()=>{
  const registration=await request(app).post(`${api}/auth/register`).send({name:'Refresh Test',email:`refresh-${id()}@example.test`,password:'long-password-123'});
  assert.equal(registration.status,201);
  const first=await request(app).post(`${api}/auth/refresh`).send({refreshToken:registration.body.refreshToken});
  assert.equal(first.status,200);
  const replay=await request(app).post(`${api}/auth/refresh`).send({refreshToken:registration.body.refreshToken});
  assert.equal(replay.status,401);
  assert.equal((await request(app).get(`${api}/profile`).set(bearer(first.body.accessToken))).status,401);
});


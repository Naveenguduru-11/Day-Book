import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {randomUUID} from 'node:crypto';
import {z} from 'zod';
import {authenticate,authRouter,profileRouter} from './auth.js';
import {collections,Preferences,plain} from './models.js';
import {executeBatch,executeCommand} from './sync.js';
import {snapshot,databaseTotals} from './data.js';
import {maintainUser} from './maintenance.js';
import {buildAnalytics,buildRecommendations,buildPlan} from './analytics.js';
import {reportQuery,uuid,date,money} from './validation.js';
import {csvReport,pdfReport,parseReportSections} from './reports.js';
import {assert,AppError,errorMiddleware} from './errors.js';
import {localClock} from './util.js';
const resourceKinds={'tasks':'task','expenses':'expense','income':'income','categories':'category','budgets':'budget','savings-goals':'goal','savings-contributions':'contribution','daily-reviews':'dailyReview','notifications':'notification'};
const resourceCollections={'savings-goals':'savingsGoals','savings-contributions':'savingsContributions','daily-reviews':'dailyReviews'};
function rangeFor(data,query){const today=localClock(data.preferences.timezone).date;const queryRange=reportQuery.parse({from:query.from,to:query.to});const range={today,from:queryRange.from||today.slice(0,7)+'-01',to:queryRange.to||today};assert(range.from<=range.to,400,'validation','Start date must not follow end date.');assert((Date.parse(range.to)-Date.parse(range.from))/86400000<=3660,400,'validation','Select a date range of at most ten years.');return range;}
function sendMutation(res,result){if(result.status==='conflict')return res.status(409).json({error:{code:result.code,message:result.message},result});if(result.status==='error')return res.status(400).json({error:{code:result.code,message:result.message},result});return res.json(result);}
function commandFrom(req,type,id,defaultVersion){const commandId=uuid.parse(req.get('Idempotency-Key'));const {id:ignoredId,baseVersion,version,...payload}=req.body||{};return {id:commandId,type,recordId:id,baseVersion:baseVersion??version??defaultVersion,payload};}
const literalRegex=value=>value.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');
const publicDir=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../public');
export function createApp(config,options={}){
 const app=express();app.disable('x-powered-by');if(config.TRUST_PROXY==='true')app.set('trust proxy',1);
 const allowedOrigins=config.CORS_ORIGINS.split(',').map(s=>s.trim()).filter(Boolean);
 app.use(helmet({contentSecurityPolicy:{directives:{...helmet.contentSecurityPolicy.getDefaultDirectives(),'script-src':["'self'","'unsafe-inline'","'wasm-unsafe-eval'",'https://www.gstatic.com'],'connect-src':["'self'",'https://www.gstatic.com','https://fonts.gstatic.com','https://fonts.googleapis.com'],'style-src':["'self'","'unsafe-inline'",'https://fonts.googleapis.com'],'font-src':["'self'",'data:','https://fonts.gstatic.com'],'img-src':["'self'",'data:','blob:'],'worker-src':["'self'",'blob:']}}}));
 app.use(cors((req,callback)=>{const origin=req.get('Origin');const sameOrigin=origin&&req.get('Host')&&origin===`${req.protocol}://${req.get('Host')}`;if(!origin||sameOrigin||allowedOrigins.includes(origin))return callback(null,{origin:true,credentials:false,exposedHeaders:['Content-Disposition']});callback(new AppError(403,'origin_denied','This origin is not allowed.'));}));
 if(fs.existsSync(path.join(publicDir,'index.html'))){app.use(express.static(publicDir,{setHeaders(res,filePath){if(/(index\.html|flutter_bootstrap\.js|flutter_service_worker\.js)$/i.test(filePath))res.set('Cache-Control','no-store');}}));}
 app.use(express.json({limit:'512kb'}));app.use((req,res,next)=>{res.set('Cache-Control','no-store');next();});
 app.get('/health',(_req,res)=>res.json({status:'ok'}));
 app.use('/api',rateLimit({windowMs:15*60*1000,limit:config.NODE_ENV==='test'?10000:600,standardHeaders:'draft-7',legacyHeaders:false,message:{error:{code:'rate_limited',message:'Too many requests. Try again shortly.'}}}));
 const api=express.Router();app.use('/api/v1',api);api.use('/auth',authRouter(config,options));api.use(authenticate(config));api.use('/profile',profileRouter());
 api.get('/snapshot',async(req,res)=>{await maintainUser(req.user._id);res.json(await snapshot(req.user));});
 api.post('/maintenance',async(req,res)=>res.json(await maintainUser(req.user._id)));
 api.post('/sync',async(req,res)=>{const {commands}=z.object({commands:z.array(z.unknown()).min(1).max(100)}).strict().parse(req.body);res.json(await executeBatch(req.user._id,commands));});
 api.get('/preferences',async(req,res)=>res.json({preferences:plain(await Preferences.findOne({userId:req.user._id}))}));
 api.patch('/preferences',async(req,res)=>{const preferences=await Preferences.findOne({userId:req.user._id});res.json(await executeCommand(req.user._id,commandFrom(req,'preferences.update',preferences._id)));});
 for(const [resource,kind]of Object.entries(resourceKinds)){
  const model=collections[resourceCollections[resource]||resource];
  api.get(`/${resource}`,async(req,res)=>{
   const input=z.object({page:z.coerce.number().int().min(1).max(100000).default(1),limit:z.coerce.number().int().min(1).max(200).default(50),from:date.optional(),to:date.optional(),categoryId:uuid.optional(),taskId:uuid.optional(),search:z.string().max(100).optional(),minAmountMinor:z.coerce.number().pipe(money).optional(),maxAmountMinor:z.coerce.number().pipe(money).optional(),status:z.enum(['pending','completed']).optional()}).strict().parse(req.query);
   assert(!input.from||!input.to||input.from<=input.to,400,'validation','Start date must not follow end date.');assert(input.minAmountMinor==null||input.maxAmountMinor==null||input.minAmountMinor<=input.maxAmountMinor,400,'validation','Minimum amount must not exceed maximum amount.');
   const filter={userId:req.user._id};const dateKey={tasks:'scheduledDate',expenses:'expenseDate',income:'incomeDate','savings-contributions':'contributionDate','daily-reviews':'date',budgets:'startDate'}[resource];
   if(dateKey&&(input.from||input.to))filter[dateKey]={...(input.from?{$gte:input.from}:{}),...(input.to?{$lte:input.to}:{})};
   if(input.categoryId&&['tasks','expenses','budgets'].includes(resource))filter.categoryId=input.categoryId;
   if(input.taskId&&['expenses','notifications'].includes(resource))filter.taskId=input.taskId;
   if(input.status&&resource==='tasks')filter.taskStatus=input.status;
   if(input.search)filter[['categories','savings-goals'].includes(resource)?'name':'title']={$regex:literalRegex(input.search),$options:'i'};
   if(input.minAmountMinor!=null||input.maxAmountMinor!=null)filter.amountMinor={...(input.minAmountMinor!=null?{$gte:input.minAmountMinor}:{}),...(input.maxAmountMinor!=null?{$lte:input.maxAmountMinor}:{})};
   const [items,total]=await Promise.all([model.find(filter).sort(dateKey?{[dateKey]:-1,createdAt:-1,_id:1}:{createdAt:-1,_id:1}).skip((input.page-1)*input.limit).limit(input.limit).lean(),model.countDocuments(filter)]);res.json({items:items.map(plain),total,page:input.page,limit:input.limit});
  });
  api.get(`/${resource}/:id`,async(req,res)=>{const record=await model.findOne({_id:uuid.parse(req.params.id),userId:req.user._id});assert(record,404,'not_found','Record not found.');res.json({record:plain(record)});});
  if(kind!=='notification'){
   api.post(`/${resource}`,async(req,res)=>{const id=req.body?.id?uuid.parse(req.body.id):randomUUID();sendMutation(res,await executeCommand(req.user._id,commandFrom(req,`${kind}.upsert`,id,0)));});
   api.patch(`/${resource}/:id`,async(req,res)=>sendMutation(res,await executeCommand(req.user._id,commandFrom(req,`${kind}.upsert`,uuid.parse(req.params.id)))));
   if(kind!=='dailyReview')api.delete(`/${resource}/:id`,async(req,res)=>sendMutation(res,await executeCommand(req.user._id,commandFrom(req,`${kind}.delete`,uuid.parse(req.params.id)))));
  }
 }
 api.post('/tasks/:id/complete',async(req,res)=>sendMutation(res,await executeCommand(req.user._id,commandFrom(req,'task.complete',uuid.parse(req.params.id)))));
 for(const action of ['read','dismiss'])api.post(`/notifications/:id/${action}`,async(req,res)=>sendMutation(res,await executeCommand(req.user._id,commandFrom(req,`notification.${action}`,uuid.parse(req.params.id)))));
 api.get('/analytics',async(req,res)=>{const {data}=await snapshot(req.user);const range=rangeFor(data,req.query);res.json({...buildAnalytics(data,range),databaseTotals:await databaseTotals(req.user._id,range)});});
 api.get('/insights',async(req,res)=>{const {data}=await snapshot(req.user);res.json({items:buildAnalytics(data,rangeFor(data,req.query)).insights});});
 api.get('/recommendations',async(req,res)=>{const {data}=await snapshot(req.user);res.json(buildRecommendations(data,{today:localClock(data.preferences.timezone).date}));});
 api.get('/plans',async(req,res)=>{const period=z.enum(['weekly','monthly']).default('monthly').parse(req.query.period);const {data}=await snapshot(req.user);res.json(buildPlan(data,{today:localClock(data.preferences.timezone).date,period}));});
 api.get('/reports',async(req,res)=>{const format=z.enum(['csv','pdf']).default('csv').parse(req.query.format);const sections=parseReportSections(req.query.sections);const {data}=await snapshot(req.user);const range=rangeFor(data,req.query);res.set('Content-Disposition',`attachment; filename="daybook-${range.from}-${range.to}.${format}"`);if(format==='csv')res.type('text/csv').send(csvReport(data,range,sections));else res.type('application/pdf').send(await pdfReport(data,range,sections));});
 api.get('/export',async(req,res)=>{res.set('Content-Disposition','attachment; filename="daybook-personal-data.json"');res.json(await snapshot(req.user));});
 app.use((_req,_res,next)=>next(new AppError(404,'not_found','Endpoint not found.')));app.use(errorMiddleware);return app;
}

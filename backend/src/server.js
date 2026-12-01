import mongoose from 'mongoose';
import {readConfig} from './config.js';
import {initializeIndexes} from './models.js';
import {createApp} from './app.js';
import {startMaintenance} from './maintenance.js';
const config=readConfig();
await mongoose.connect(config.MONGODB_URI,{serverSelectionTimeoutMS:10000});
const hello=await mongoose.connection.db.admin().command({hello:1});
if(!hello.setName&&hello.msg!=='isdbgrid')throw new Error('Daybook requires a MongoDB replica set or Atlas cluster for atomic financial operations.');
await initializeIndexes();
const app=createApp(config);const server=app.listen(config.PORT,()=>console.log(`Daybook API listening on port ${config.PORT}`));
const stopMaintenance=startMaintenance({intervalMs:config.MAINTENANCE_INTERVAL_MS});
let shuttingDown=false;async function stop(){if(shuttingDown)return;shuttingDown=true;stopMaintenance();server.close(async()=>{await mongoose.disconnect();process.exit(0);});setTimeout(()=>process.exit(1),10000).unref();}
process.on('SIGINT',stop);process.on('SIGTERM',stop);

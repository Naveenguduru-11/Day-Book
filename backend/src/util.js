import {createHash} from 'node:crypto';
const urlNamespace=Buffer.from('6ba7b8119dad11d180b400c04fd430c8','hex');
export function stableId(name){const bytes=createHash('sha1').update(urlNamespace).update(name).digest().subarray(0,16);bytes[6]=(bytes[6]&0x0f)|0x50;bytes[8]=(bytes[8]&0x3f)|0x80;const hex=bytes.toString('hex');return `${hex.slice(0,8)}-${hex.slice(8,12)}-${hex.slice(12,16)}-${hex.slice(16,20)}-${hex.slice(20)}`;}
export function localClock(timezone='Asia/Kolkata',now=new Date()){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:timezone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(now);const p=Object.fromEntries(parts.map(x=>[x.type,x.value]));return {date:`${p.year}-${p.month}-${p.day}`,time:`${p.hour}:${p.minute}`};}
export function addDays(date,days){return new Date(Date.parse(date+'T00:00:00Z')+days*86400000).toISOString().slice(0,10);}
export function periodEnd(start,period){if(period==='daily')return start;if(period==='weekly')return addDays(start,6);const d=new Date(start+'T00:00:00Z');return new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth()+1,0)).toISOString().slice(0,10);}
export function safeTotal(values){let total=0;for(const value of values){total+=value;if(!Number.isSafeInteger(total))throw new Error('Financial total exceeds supported safe integer range.');}return total;}

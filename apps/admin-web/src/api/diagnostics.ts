import {adminApi} from './client.ts';

// 客户端上报的连接诊断：失败时一条，连上后一条（stage=connected）。见 api/openapi/admin.yaml ConnectDiagnostic。
export type DiagnosticStage='prepare'|'install'|'service'|'handshake'|'connect'|'connected';
export type Diagnostic={
  id:string;user_id:string;device_id:string;app_version:string;platform:string;stage:DiagnosticStage;
  error_code:string;error_text:string;service_state:string;log_summary:string;
  line_id:string;country_code:string;elapsed_ms:number;created_at:string;
};
export type DiagnosticQuery={
  page:number;page_size:number;user_id?:string;device_id?:string;country?:string;line_id?:string;
  platform?:string;app_version?:string;stage?:DiagnosticStage;error_code?:string;outcome?:'ok'|'fail';
};
export type DiagnosticPage={items:Diagnostic[];total:string};
export type DiagnosticSource={list(query:DiagnosticQuery,signal?:AbortSignal):Promise<DiagnosticPage>};

export const diagnosticStages:DiagnosticStage[]=['prepare','install','service','handshake','connect','connected'];
export const diagnosticFilterKeys=['user_id','device_id','country','line_id','platform','app_version','stage','error_code','outcome'] as const;
const itemKeys=['id','user_id','device_id','app_version','platform','stage','error_code','error_text','service_state','log_summary','line_id','country_code','elapsed_ms','created_at'];
const invalid=()=>new Error('诊断记录返回不完整，请重新查询');
const object=(v:unknown):v is Record<string,unknown>=>typeof v==='object'&&v!==null&&!Array.isArray(v);
const id=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<=9223372036854775807n;
const count=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v);
const text=(v:unknown,max:number):v is string=>typeof v==='string'&&[...v].length<=max;
const token=/^[A-Za-z0-9_.:-]{1,64}$/;

/** 查询条件不合格时返回提示，合格返回空串。与服务端 clientdiag.Filter.Validate 一致。 */
export function diagnosticQueryProblem(q:DiagnosticQuery):string {
  if(Object.keys(q).some(k=>k!=='page'&&k!=='page_size'&&!(diagnosticFilterKeys as readonly string[]).includes(k)))return '诊断筛选参数无效';
  if(!Number.isInteger(q.page)||q.page<1||q.page>10000||!Number.isInteger(q.page_size)||q.page_size<1||q.page_size>50)return '诊断分页参数无效';
  if(q.user_id!==undefined&&!id(q.user_id)||q.device_id!==undefined&&!id(q.device_id))return '用户或设备编号应为正整数';
  if(q.country!==undefined&&!/^[A-Z]{2}$/.test(q.country))return '国家应为两位字母代码，例如 JP';
  if(q.line_id!==undefined&&!token.test(q.line_id))return '线路编号只能有字母、数字和 _ . : -';
  if(q.error_code!==undefined&&!token.test(q.error_code))return '错误码只能有字母、数字和 _ . : -';
  if(q.platform!==undefined&&!/^[A-Za-z0-9_-]{1,16}$/.test(q.platform))return '平台筛选无效';
  if(q.app_version!==undefined&&!/^[0-9A-Za-z.+-]{1,32}$/.test(q.app_version))return '版本号只能有数字、字母和 . + -';
  if(q.stage!==undefined&&!diagnosticStages.includes(q.stage))return '阶段筛选无效';
  if(q.outcome!==undefined&&q.outcome!=='ok'&&q.outcome!=='fail')return '结果筛选无效';
  return '';
}

export function diagnosticPath(q:DiagnosticQuery):string {
  const params=new URLSearchParams();
  for(const key of diagnosticFilterKeys){const v=q[key];if(v!==undefined)params.set(key,v);}
  params.set('page',String(q.page));params.set('page_size',String(q.page_size));
  return `/connect-diagnostics?${params}`;
}

export function readDiagnostic(v:unknown):Diagnostic {
  if(!object(v)||Object.keys(v).length!==itemKeys.length||!itemKeys.every(k=>k in v))throw invalid();
  if(!id(v.id)||!id(v.user_id)||!id(v.device_id)||!text(v.app_version,32)||!text(v.platform,16)||typeof v.stage!=='string'||!diagnosticStages.includes(v.stage as DiagnosticStage)||
    !text(v.error_code,64)||!text(v.error_text,500)||!text(v.service_state,200)||!text(v.log_summary,2000)||!text(v.line_id,64)||
    typeof v.country_code!=='string'||!/^([A-Z]{2})?$/.test(v.country_code)||typeof v.elapsed_ms!=='number'||!Number.isInteger(v.elapsed_ms)||v.elapsed_ms<0||v.elapsed_ms>600000||
    typeof v.created_at!=='string'||!Number.isFinite(Date.parse(v.created_at)))throw invalid();
  return structuredClone(v) as Diagnostic;
}

export function readDiagnosticPage(v:unknown,q:DiagnosticQuery):DiagnosticPage {
  if(!object(v)||!Array.isArray(v.items)||!count(v.total)||v.items.length>q.page_size)throw invalid();
  return {items:v.items.map(readDiagnostic),total:v.total};
}

export const liveDiagnosticSource:DiagnosticSource={
  list:async(q,signal)=>{
    const problem=diagnosticQueryProblem(q);if(problem)throw new Error(problem);
    return readDiagnosticPage(await adminApi.get(diagnosticPath(q),signal),q);
  },
};

/** 本页概况：连上几条、失败几条，失败里最多的错误码（最多 3 个）。 */
export function diagnosticSummary(items:Diagnostic[]){
  const ok=items.filter(d=>d.stage==='connected').length;
  const codes=new Map<string,number>();
  for(const d of items)if(d.stage!=='connected'){const k=d.error_code||'未填写';codes.set(k,(codes.get(k)??0)+1);}
  const top=[...codes.entries()].sort((a,b)=>b[1]-a[1]||a[0].localeCompare(b[0])).slice(0,3);
  return {ok,fail:items.length-ok,top};
}

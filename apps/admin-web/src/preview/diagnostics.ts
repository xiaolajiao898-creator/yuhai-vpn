import type {AdminSession} from '../api/client.ts';
import {diagnosticQueryProblem,readDiagnosticPage,type Diagnostic,type DiagnosticSource,type DiagnosticStage} from '../api/diagnostics.ts';

// 演示数据：编出来的用户、设备和线路，只在本机演示页用，不连真实后台。
export function makePreviewDiagnostics(session:AdminSession,now=()=>Date.now()):DiagnosticSource {
  const lines=[['w8521','JP'],['w8530','JP'],['w7712','SG'],['w7730','HK'],['w9104','US'],['w6620','DE']];
  const versions=[['WINDOWS','1.1.0+157'],['ANDROID','1.1.0+157'],['WINDOWS','1.1.0+156'],['ANDROID','1.1.0+150']];
  const failures:[DiagnosticStage,string,string][]=[
    ['handshake','HANDSHAKE_TIMEOUT','线路握手超时，请重试或更换线路'],
    ['service','TUNNEL_SERVICE_STOPPED','隧道服务意外停止（STOPPED）'],
    ['connect','HTTP_40301','没有可用套餐'],
    ['prepare','PERMISSION_DENIED','未获得连接权限'],
    ['handshake','HANDSHAKE_TIMEOUT','线路握手超时，请重试或更换线路'],
  ];
  const start=now();
  const rows:Diagnostic[]=Array.from({length:64},(_,i)=>{
    const [line,country]=lines[(i*7)%lines.length];
    const [platform,version]=versions[i%versions.length];
    const ok=i%3!==1&&i%7!==3;
    const [stage,code,text]=ok?['connected' as DiagnosticStage,'','']:failures[i%failures.length];
    return {
      id:String(4100+64-i),user_id:String(2600+(i%9)),device_id:String(2800+(i%13)),app_version:version,platform,stage,
      error_code:code,error_text:text,
      service_state:ok?'':stage==='service'?'STOPPED':'RUNNING',
      log_summary:ok?'':`service=${stage==='service'?'STOPPED':'RUNNING'}\nendpoint=${line}.example.invalid:51820\nlatest handshake: (none)`,
      line_id:stage==='prepare'?'':line,country_code:stage==='prepare'?'':country,
      elapsed_ms:ok?1200+((i*397)%4200):stage==='handshake'?30000+((i*131)%2000):800+((i*53)%900),
      created_at:new Date(start-i*7*60*1000).toISOString(),
    };
  });
  return {
    list:async(q,signal)=>{
      if(signal?.aborted)throw new DOMException('请求已取消','AbortError');
      if(!session.permissions.includes('users.diagnostics'))throw Object.assign(new Error('没有查看连接诊断的权限'),{status:403});
      const problem=diagnosticQueryProblem(q);if(problem)throw new Error(problem);
      const hit=rows.filter(d=>(!q.user_id||d.user_id===q.user_id)&&(!q.device_id||d.device_id===q.device_id)&&
        (!q.country||d.country_code===q.country)&&(!q.line_id||d.line_id===q.line_id)&&
        (!q.platform||d.platform.toUpperCase()===q.platform.toUpperCase())&&(!q.app_version||d.app_version.startsWith(q.app_version))&&
        (!q.stage||d.stage===q.stage)&&(!q.error_code||d.error_code===q.error_code)&&
        (!q.outcome||(q.outcome==='ok')===(d.stage==='connected')));
      return readDiagnosticPage({items:hit.slice((q.page-1)*q.page_size,q.page*q.page_size).map(d=>structuredClone(d)),total:String(hit.length)},q);
    },
  };
}

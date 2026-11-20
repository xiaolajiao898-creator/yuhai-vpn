import test from 'node:test';
import assert from 'node:assert/strict';
import {diagnosticQueryProblem,diagnosticPath,readDiagnostic,readDiagnosticPage,diagnosticSummary,liveDiagnosticSource} from '../src/api/diagnostics.ts';
import {makePreviewDiagnostics} from '../src/preview/diagnostics.ts';

const item=(over={})=>({id:'4101',user_id:'26',device_id:'28',app_version:'1.1.0+157',platform:'WINDOWS',stage:'handshake',
  error_code:'HANDSHAKE_TIMEOUT',error_text:'线路握手超时',service_state:'RUNNING',log_summary:'service=RUNNING',
  line_id:'w8521',country_code:'JP',elapsed_ms:30500,created_at:'2026-11-21T03:12:00.123456Z',...over});
const session=(permissions=['users.diagnostics'])=>({id:'18',username:'tester',permissions,csrf_token:''});
function fetchMock(t,fn){const old=globalThis.fetch;globalThis.fetch=fn;t.after(()=>globalThis.fetch=old);}

test('筛选条件按服务端规则校验，组装成查询串',()=>{
  const q={page:2,page_size:20,country:'JP',line_id:'w8521',platform:'WINDOWS',app_version:'1.1.0+157',outcome:'fail',stage:'handshake',error_code:'HANDSHAKE_TIMEOUT',user_id:'26'};
  assert.equal(diagnosticQueryProblem(q),'');
  const path=diagnosticPath(q);
  assert.ok(path.startsWith('/connect-diagnostics?'));
  const params=new URLSearchParams(path.split('?')[1]);
  assert.equal(params.get('country'),'JP');
  assert.equal(params.get('app_version'),'1.1.0+157');
  assert.equal(params.get('outcome'),'fail');
  assert.equal(params.get('page'),'2');
  for(const bad of [{country:'jp'},{country:'JPN'},{line_id:'w1 OR 1=1'},{app_version:'1%'},{stage:'panic'},{outcome:'maybe'},{user_id:'0'},{page_size:51},{extra:'x'}])
    assert.notEqual(diagnosticQueryProblem({page:1,page_size:20,...bad}),'',JSON.stringify(bad));
});

test('返回的每一行都要完整，未知阶段或多出字段整页拒绝',()=>{
  assert.equal(readDiagnostic(item()).line_id,'w8521');
  assert.equal(readDiagnostic(item({stage:'connected',error_code:'',error_text:'',line_id:'w12',country_code:'SG'})).stage,'connected');
  assert.equal(readDiagnostic(item({line_id:'',country_code:''})).country_code,'');
  for(const bad of [item({stage:'panic'}),item({country_code:'jp'}),item({elapsed_ms:-1}),item({id:'abc'}),{...item(),secret:'x'},item({created_at:'bad'})])
    assert.throws(()=>readDiagnostic(bad));
  assert.equal(readDiagnosticPage({items:[item()],total:'1'},{page:1,page_size:20}).total,'1');
  assert.throws(()=>readDiagnosticPage({items:[item()],total:'x'},{page:1,page_size:20}));
});

test('本页概况：连上与失败条数，失败最多的错误码',()=>{
  const s=diagnosticSummary([item(),item({id:'2'}),item({id:'3',error_code:'HTTP_40301'}),item({id:'4',stage:'connected',error_code:''})]);
  assert.equal(s.ok,1);assert.equal(s.fail,3);
  assert.deepEqual(s.top,[['HANDSHAKE_TIMEOUT',2],['HTTP_40301',1]]);
});

test('真实接口带上筛选条件，并校验返回',async t=>{
  let seen='';
  fetchMock(t,async url=>{seen=String(url);return new Response(JSON.stringify({items:[item()],total:'1'}));});
  const page=await liveDiagnosticSource.list({page:1,page_size:20,country:'JP',outcome:'fail'});
  assert.equal(page.items[0].country_code,'JP');
  assert.match(seen,/\/admin\/v1\/connect-diagnostics\?country=JP&outcome=fail&page=1&page_size=20$/);
  await assert.rejects(liveDiagnosticSource.list({page:1,page_size:20,country:'jp'}),/国家/);
});

test('演示数据能按国家、结果筛选，没有权限时拒绝',async()=>{
  const demo=makePreviewDiagnostics(session(),()=>Date.parse('2026-11-21T04:00:00Z'));
  const jp=await demo.list({page:1,page_size:50,country:'JP'});
  assert.ok(jp.items.length>0&&jp.items.every(d=>d.country_code==='JP'));
  const ok=await demo.list({page:1,page_size:50,outcome:'ok'});
  assert.ok(ok.items.every(d=>d.stage==='connected'));
  await assert.rejects(makePreviewDiagnostics(session([])).list({page:1,page_size:20}),/权限/);
});

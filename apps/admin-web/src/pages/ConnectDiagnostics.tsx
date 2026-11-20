import {useEffect,useMemo,useRef,useState} from 'react';
import {Alert,Button,Descriptions,Drawer,Empty,Input,Select,Table,Tag,Tooltip} from 'antd';
import {FileSearchOutlined,ReloadOutlined,SearchOutlined} from '@ant-design/icons';
import type {AdminSession} from '../api/client';
import {diagnosticQueryProblem,diagnosticStages,diagnosticSummary,type Diagnostic,type DiagnosticPage,type DiagnosticQuery,type DiagnosticSource,type DiagnosticStage} from '../api/diagnostics';
import {userPageTotal,userReadError,userTime} from './users-model';
import './diagnostics.css';

const stageLabels:Record<DiagnosticStage,string>={prepare:'准备',install:'安装配置',service:'隧道服务',handshake:'握手',connect:'连接',connected:'已连上'};
const platformLabels:Record<string,string>={WINDOWS:'Windows',ANDROID:'安卓',IOS:'iOS',MACOS:'macOS'};
export const countryLabels:Record<string,string>={HK:'香港',JP:'日本',SG:'新加坡',TW:'台湾',KR:'韩国',MY:'马来西亚',TH:'泰国',VN:'越南',PH:'菲律宾',ID:'印度尼西亚',IN:'印度',AU:'澳大利亚',US:'美国',CA:'加拿大',GB:'英国',DE:'德国',FR:'法国',NL:'荷兰',TR:'土耳其',AE:'阿联酋',BR:'巴西',ZZ:'其他'};
const empty={outcome:'',country:'',line_id:'',platform:'',app_version:'',stage:'',error_code:'',user_id:'',device_id:''};
type Inputs=typeof empty;

function seconds(ms:number){return ms<=0?'—':ms<10000?`${(ms/1000).toFixed(1)} 秒`:`${Math.round(ms/1000)} 秒`;}
function country(code:string){return code?`${countryLabels[code]??code}`:'未带线路';}

export function ConnectDiagnosticsPage({source,session}:{source:DiagnosticSource;session:AdminSession}) {
  const canRead=session.permissions.includes('users.diagnostics');
  const [inputs,setInputs]=useState<Inputs>(empty);
  const [query,setQuery]=useState<DiagnosticQuery>({page:1,page_size:20});
  const [problem,setProblem]=useState(''),[refresh,setRefresh]=useState(0),[selected,setSelected]=useState<Diagnostic>();
  const [data,setData]=useState<DiagnosticPage>(),[loading,setLoading]=useState(false),[error,setError]=useState('');
  const generation=useRef(0);
  useEffect(()=>{
    if(!canRead)return;
    const id=++generation.current,controller=new AbortController();
    setLoading(true);setError('');
    source.list(query,AbortSignal.any([controller.signal,AbortSignal.timeout(12000)]))
      .then(v=>{if(id===generation.current)setData(v);})
      .catch(e=>{if(id===generation.current&&!controller.signal.aborted){setData(undefined);setError(userReadError(e)||'诊断记录暂不可用');}})
      .finally(()=>{if(id===generation.current)setLoading(false);});
    return()=>{controller.abort();};
  },[source,query,refresh,canRead,session.id]);
  const summary=useMemo(()=>diagnosticSummary(data?.items??[]),[data]);
  function set(key:keyof Inputs,value:string){setInputs(v=>({...v,[key]:value}));}
  function search(next:Inputs=inputs){
    const q:DiagnosticQuery={page:1,page_size:query.page_size};
    const trimmed=Object.fromEntries(Object.entries(next).map(([k,v])=>[k,v.trim()])) as Inputs;
    if(trimmed.outcome)q.outcome=trimmed.outcome as 'ok'|'fail';
    if(trimmed.country)q.country=trimmed.country.toUpperCase();
    if(trimmed.line_id)q.line_id=trimmed.line_id;
    if(trimmed.platform)q.platform=trimmed.platform;
    if(trimmed.app_version)q.app_version=trimmed.app_version;
    if(trimmed.stage)q.stage=trimmed.stage as DiagnosticStage;
    if(trimmed.error_code)q.error_code=trimmed.error_code;
    if(trimmed.user_id)q.user_id=trimmed.user_id;
    if(trimmed.device_id)q.device_id=trimmed.device_id;
    const bad=diagnosticQueryProblem(q);setProblem(bad);if(!bad)setQuery(q);
  }
  function pick(key:keyof Inputs,value:string){const next={...inputs,[key]:value};setInputs(next);search(next);}
  if(!canRead)return <Alert type="warning" showIcon message="当前账号没有连接诊断的查看权限"/>;
  const items=data?.items??[];
  return <div className="diag-page">
    <div className="page-intro"><div><div className="eyebrow">CONNECTION DIAGNOSTICS</div><h1>连接诊断</h1><p>客户端每次连接都会上报一条：失败的带阶段和错误原因，连上的带线路和耗时。日志已去掉私钥。</p></div><Button icon={<ReloadOutlined/>} loading={loading} onClick={()=>setRefresh(x=>x+1)}>刷新</Button></div>
    <div className="diag-metrics">
      <section><span>符合筛选的记录</span><strong className="numeric">{data?.total??'—'}</strong><small>全部分页合计</small></section>
      <section><span>本页连上</span><strong className="numeric good">{data?summary.ok:'—'}</strong><small>stage = 已连上</small></section>
      <section><span>本页失败</span><strong className="numeric bad">{data?summary.fail:'—'}</strong><small className="diag-top">{summary.top.length?summary.top.map(([code,n])=><Tag key={code} className="diag-code" onClick={()=>code!=='未填写'&&pick('error_code',code)}>{code} × {n}</Tag>):'本页没有失败记录'}</small></section>
    </div>
    <section className="surface spaced">
      <form className="diag-filters" onSubmit={e=>{e.preventDefault();search();}}>
        <label>结果<Select aria-label="结果筛选" value={inputs.outcome} options={[{value:'',label:'全部'},{value:'ok',label:'连上'},{value:'fail',label:'失败'}]} onChange={v=>pick('outcome',v)}/></label>
        <label>国家<Select aria-label="国家筛选" showSearch optionFilterProp="label" value={inputs.country} options={[{value:'',label:'全部国家'},...Object.entries(countryLabels).map(([value,label])=>({value,label:`${label} ${value}`}))]} onChange={v=>pick('country',v)}/></label>
        <label>线路编号<Input aria-label="线路编号" value={inputs.line_id} onChange={e=>set('line_id',e.target.value)} placeholder="例如 w8521" maxLength={64} allowClear/></label>
        <label>平台<Select aria-label="平台筛选" value={inputs.platform} options={[{value:'',label:'全部平台'},...Object.entries(platformLabels).map(([value,label])=>({value,label}))]} onChange={v=>pick('platform',v)}/></label>
        <label>版本<Input aria-label="版本号" value={inputs.app_version} onChange={e=>set('app_version',e.target.value)} placeholder="例如 1.1.0+157" maxLength={32} allowClear/></label>
        <label>阶段<Select aria-label="阶段筛选" value={inputs.stage} options={[{value:'',label:'全部阶段'},...diagnosticStages.map(value=>({value,label:stageLabels[value]}))]} onChange={v=>pick('stage',v)}/></label>
        <label>错误码<Input aria-label="错误码" value={inputs.error_code} onChange={e=>set('error_code',e.target.value)} placeholder="例如 HANDSHAKE_TIMEOUT" maxLength={64} allowClear/></label>
        <label>用户编号<Input aria-label="用户编号" value={inputs.user_id} onChange={e=>set('user_id',e.target.value)} inputMode="numeric" maxLength={19} allowClear/></label>
        <label>设备编号<Input aria-label="设备编号" value={inputs.device_id} onChange={e=>set('device_id',e.target.value)} inputMode="numeric" maxLength={19} allowClear/></label>
        <div className="diag-actions"><Button type="primary" htmlType="submit" icon={<SearchOutlined/>}>查询</Button><Button onClick={()=>{setInputs(empty);setProblem('');setQuery({page:1,page_size:query.page_size});}}>重置</Button></div>
      </form>
      {problem&&<div className="inset"><Alert showIcon type="error" message={problem}/></div>}
      <div className="table-toolbar"><strong>诊断记录</strong><span>按上报时间倒序 · 时间为北京时间</span></div>
      {error?<div className="inset"><Alert type="error" showIcon message={error} action={<Button onClick={()=>setRefresh(x=>x+1)}>重新查询</Button>}/></div>:
      <Table<Diagnostic> rowKey="id" loading={loading} dataSource={items} scroll={{x:1060}} locale={{emptyText:<Empty description="暂无符合条件的诊断记录"/>}}
        pagination={{current:query.page,pageSize:query.page_size,total:userPageTotal(data?.total??'0',query.page_size),showSizeChanger:true,pageSizeOptions:[20,50],showTotal:()=>`共 ${data?.total??'0'} 条`,onChange:(page,page_size)=>setQuery({...query,page:page_size===query.page_size?page:1,page_size})}}
        columns={[
          {title:'时间',dataIndex:'created_at',width:118,render:(v:string)=><span className="numeric-soft">{userTime(v)}</span>},
          {title:'结果',key:'result',width:112,render:(_,d)=>d.stage==='connected'?<Tag color="green">连上</Tag>:<Tag color={d.stage==='handshake'?'orange':'red'}>失败 · {stageLabels[d.stage]}</Tag>},
          {title:'线路 / 国家',key:'line',width:150,render:(_,d)=><div className="diag-line"><span className="diag-country">{d.country_code||'—'}</span><div><strong>{d.line_id||'—'}</strong><div className="cell-sub">{country(d.country_code)}</div></div></div>},
          {title:'平台 / 版本',key:'version',width:118,render:(_,d)=><><strong>{platformLabels[d.platform.toUpperCase()]??(d.platform||'未知平台')}</strong><div className="cell-sub numeric-soft">{d.app_version||'未带版本'}</div></>},
          {title:'错误原因',key:'error',render:(_,d)=>d.stage==='connected'?<span className="muted">—</span>:<div className="diag-error">{d.error_code&&<Tag className="diag-code" onClick={()=>pick('error_code',d.error_code)}>{d.error_code}</Tag>}<Tooltip title={d.error_text}><span className="diag-error-text">{d.error_text||'客户端没有给出原文'}</span></Tooltip></div>},
          {title:'耗时',dataIndex:'elapsed_ms',width:76,render:(v:number)=><span className="numeric-soft">{seconds(v)}</span>},
          {title:'用户 / 设备',key:'who',width:104,render:(_,d)=><span className="numeric-soft">#{d.user_id}<div className="cell-sub">设备 #{d.device_id}</div></span>},
          {title:'',key:'detail',fixed:'right',width:86,render:(_,d)=><Button type="link" icon={<FileSearchOutlined/>} onClick={()=>setSelected(d)}>日志</Button>},
        ]}/>}
    </section>
    <p className="page-note">「失败」按阶段区分：握手失败多半是线路或网络（例如 UDP 被拦）；隧道服务、安装配置失败多在本机；带 HTTP_ 的是服务端拒绝（例如 HTTP_40301 没有可用套餐）。</p>
    <Drawer title="诊断详情" open={!!selected} onClose={()=>setSelected(undefined)} width={720} destroyOnClose>
      {selected&&<>
        <Descriptions bordered column={1} size="small" items={[
          {key:'time',label:'上报时间',children:userTime(selected.created_at)},
          {key:'result',label:'结果',children:selected.stage==='connected'?'连上':`失败 · ${stageLabels[selected.stage]}`},
          {key:'line',label:'线路',children:selected.line_id?`${selected.line_id} · ${country(selected.country_code)}`:'未带线路'},
          {key:'client',label:'平台 / 版本',children:`${platformLabels[selected.platform.toUpperCase()]??(selected.platform||'未知平台')} · ${selected.app_version||'未带版本'}`},
          {key:'who',label:'用户 / 设备',children:`#${selected.user_id} · 设备 #${selected.device_id}`},
          {key:'elapsed',label:'耗时',children:seconds(selected.elapsed_ms)},
          {key:'code',label:'错误码',children:selected.error_code||'—'},
          {key:'text',label:'错误原因',children:selected.error_text||'—'},
          {key:'service',label:'服务状态',children:selected.service_state||'—'},
        ]}/>
        <h3 className="diag-section-heading">日志摘要（已去掉私钥，只留尾部）</h3>
        <pre className="diag-log">{selected.log_summary||'没有日志摘要'}</pre>
      </>}
    </Drawer>
  </div>;
}

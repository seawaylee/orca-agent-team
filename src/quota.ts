import {readFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import type {DatabaseSync} from 'node:sqlite'
import {roster,type Target} from './sessions.ts'
import {terminalPtys} from './navigation.ts'

type Series = Record<string,{windowMinutes:number,points:[number,number,number|null][]}>
type Seen = Record<string,{reset:number,level:number}>
export type Reading = {id:number, text:string, alert:boolean, low:boolean, account:string}
export function thresholds(input:unknown) {
  const values=String(input??'20,10,5').split(/[,，、\s]+/).map(x=>Number(x.replace('%','')))
    .filter(x=>Number.isFinite(x)&&x>0&&x<100)
  return [...new Set([0,...values])].sort((a,b)=>a-b)
}
export function remaining(series:Series, prefix:string, seen:Seen, levels:number[], now:number, notify:boolean) {
  let alert=false,low=false
  const values=[300,10080].map(minutes=>{
    const group=series[prefix+(minutes===300?'session':'weekly')]
    const point=group?.points?.at(-1)
    if(!point || group.windowMinutes!==minutes)return '—'
    const [sample,used,reset]=point
    if(!Number.isFinite(used)||used<0||!reset||reset<=now||sample>now+300||now-sample>minutes*60)return '—'
    const left=Math.max(0,Math.round((100-used)*10)/10)
    const level=levels.find(n=>left<=n)
    if(level!==undefined){
      low=true
      const key=createHash('sha256').update(prefix+minutes).digest('hex')
      const prev=seen[key]
      if(notify && (!prev || Math.abs(reset-prev.reset)>120 || level<prev.level)){
        seen[key]={reset,level}
        alert=true
      }
    }
    return left+'%'
  })
  return {text:values.every(x=>x==='—')?'':'5h '+values[0]+'  ·  7d '+values[1],alert,low}
}
export function account(path:string,provider:string,home:string) {
  if(!path)return null
  const match=path.match(/\/(codex|claude|antigravity)-accounts\/([^/]+)(?:\/home)?$/)
  if(match?.[1]===provider)return match[2]
  if(path===home+'/.'+provider)return 'default'
  return null
}
function json(path:string){
  try{return JSON.parse(readFileSync(path,'utf8'))}catch{return null}
}

export class Quotas {
  private ptys=new Map<string,string>()
  private signature=''
  private refreshed=0
  private root=process.env.ORCA_USER_DATA_PATH || process.env.HOME+'/Library/Application Support/orca'
  async read(rows:Target[], seen:Seen, levels:number[]):Promise<Reading[]> {
    const data=json(this.root+'/orca-usage-readings.json')?.series as Series|undefined
    if(!data)return []
    const local=rows.filter(t=>t.host==='local')
    const terminals=local.filter(t=>t.terminal && t.who===0).map(t=>t.terminal!).sort().join(',')
    if(terminals && (terminals!==this.signature || Date.now()-this.refreshed>120000)) {
      this.signature=terminals
      this.refreshed=Date.now()
      this.ptys=await terminalPtys().catch(()=>new Map())
    }
    const panes=terminals?json(this.root+'/codex-pane-accounts.json')?.panes:null
    let db:DatabaseSync|undefined
    try{
      if(local.some(t=>t.chat)) {
        const {DatabaseSync}=await import('node:sqlite')
        db=new DatabaseSync(this.root+'/agent-session-domain.db',{readOnly:true})
      }
    }catch{}
    const result:Reading[]=[]
    // 额度属于账号，不属于会话或项目：同一账号开多少个会话都只出一行，挂在第一个会话上。
    const listed=new Set<string>()
    try{
      for(const t of local){
        try{
          const provider=roster[t.who]
          let key:string|null=null
          if(provider==='zcode')key='default'
          else if(t.chat && db){
            // Launch routing takes precedence over the provider's default home.
            const rec=db.prepare(`SELECT coalesce(json_extract(record_json,'$.launchedAccount.accountHome.path'),
              json_extract(record_json,'$.accountHome.path')) AS home FROM agent_session_records
              WHERE session_id=? AND json_extract(record_json,'$.provider')=?`).get(t.chat.orcaSessionId,provider) as {home:string}|undefined
            if(rec)key=account(rec.home,provider,process.env.HOME||'')
          }else if(t.terminal && t.who===0){
            const pty=this.ptys.get(t.terminal)
            if(pty && panes?.[pty])key=panes[pty].accountId || 'default'
          }
          if(!key || listed.has(provider+'|'+key))continue
          listed.add(provider+'|'+key)
          const item=remaining(data,'local|'+provider+'|'+key+'|',seen,levels,Date.now()/1000,t.state!=='done')
          if(item.text)result.push({id:t.id,...item,account:key==='default'?'默认账号':key.slice(0,8)})
        }catch{ /* Missing account bindings are never replaced with a different account. */ }
      }
    } finally {db?.close()}
    return result
  }
}

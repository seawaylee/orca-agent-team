import type { OrcaWorkerApi } from 'orca/worker'
import { spawn } from 'node:child_process'
import { existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { Inbox, index, names, waiting, isUnsuccessful, withChats, type Row, type Chat, type Item, type Target } from './sessions.ts'
import { listChats, resolveChat } from './navigation.ts'

import { Quotas, thresholds, type Reading } from './quota.ts'

let stop = () => {}
export function deactivate() {stop()}

export default function activate(orca: OrcaWorkerApi) {
  return start(orca, listChats)
}
type Coordinates = number[]
function point(value:unknown): Coordinates {
  return Array.isArray(value) && value.length===2 && value.every(n=>Number.isFinite(n)) ? value : []
}
const pause = (ms:number)=>new Promise<void>(resolve=>setTimeout(resolve,ms))

export async function start(orca:OrcaWorkerApi, getChats:()=>Promise<Chat[]>) {
  const call=orca.host.call.bind(orca.host)
  const inbox=new Inbox(await orca.storage.get('inbox'))
  const quotas=new Quotas()
  let readings:Reading[]=[]
  const quotaSeen=(await orca.storage.get('quotaSeen') ?? {}) as Record<string,{reset:number,level:number}>
  const settings={...await orca.settings.get()}
  let hidden=await orca.storage.get('hidden')===true
  let hoverOnly=await orca.storage.get('hoverOnly')===true
  const saved=await orca.storage.get('positions')
  let positions=names.map((_,i)=>point(Array.isArray(saved)?saved[i]:null))
  let soloPosition=point(await orca.storage.get('soloPosition'))
  let child:ReturnType<typeof spawn>|undefined
  let stopped=false, busy=false, queued=false, opening=false
  let front:boolean|undefined
  let cached:Chat[]=[], signature='', loadedAt=0
  let debounce:ReturnType<typeof setTimeout>|undefined
  let persist=Promise.resolve()
  let focusRequest=0, lastJump="", helper=""
  const pendingFocus=new Map<number,(result:string)=>void>()
  const paneSessions=new Map<string,string>()
  const outcomes=new Map<string,{since:number,outcome:string}>()
  const notices=new Map<string,Item>()
  let noticeTimer:ReturnType<typeof setTimeout>|undefined

  function bar(text:string,tooltip:string,tone:'neutral'|'warning'|'accent'='neutral') {
    return call('statusBar.update',{id:'team',text,tooltip,visible:true,tone}).catch(console.error)
  }
  function schedule() {
    if(!stopped && !debounce)debounce=setTimeout(()=>{debounce=undefined;void sync()},240)
  }
  function send(data:unknown) {
    child?.stdin.write(JSON.stringify(data)+'\n')
  }
  function saveInbox() {
    if(!inbox.dirty)return
    inbox.dirty=false
    const snapshot=structuredClone(inbox.memory)
    persist=persist.then(()=>orca.storage.set('inbox',snapshot)).catch(()=>{inbox.dirty=true})
  }

  async function snapshot() {
    const {workspaces,truncated,statusTruncated}=await call('workspace.list',{includeStatus:true})
    const queue=workspaces.filter(w=>w.status?.state!=='inactive'||w.status.terminalCount)
    const rows:Row[]=[]
    let partial=!!(truncated||statusTruncated)
    async function collect() {
      while(queue.length){
        const w=queue.pop()!
        try {
          const {agents}=await call('agents.list',{workspaceId:w.id})
          for(const a of agents) {
            const agent=a.agent||''
            if(index(agent)<0)continue
            rows.push({workspace:w.id,path:w.path,host:w.hostId||'local',project:w.project||w.name,
              terminal:a.terminalId,session:a.sessionId||null,agent,title:a.task?.title||a.title||'',
              state:a.state,since:a.stateStartedAt})
          }
        } catch {partial=true}
      }
    }
    await Promise.all(Array.from({length:4},collect))
    const chats=rows.filter(r=>!r.terminal)
    const sig=JSON.stringify(chats.map(r=>[r.workspace,r.session,r.agent,r.state,r.since].join('|')).sort())
    if(chats.length && (sig!==signature || Date.now()-loadedAt>60000)) {
      try {
        cached=await getChats()
        signature=sig
        loadedAt=Date.now()
      }catch{partial=true;signature=''}
    } else if(!chats.length) {signature='';cached=[]}
    const combined=withChats(rows,cached,paneSessions)
    for(const r of combined){
      const outcome=outcomes.get(r.terminal||r.chat?.paneKey||r.session||'')
      if(r.state==='done' && outcome && Math.abs(outcome.since-r.since)<2000)r.outcome=outcome.outcome
    }
    return {rows:combined,partial}
  }

  function desktopAlerts(fresh:Item[]) {
    if(settings.backgroundAlerts===false || hidden || front===true)return
    for(const item of fresh)notices.set(item.id+'-'+item.signal,item)
    if(!notices.size||noticeTimer)return
    // Simultaneous transitions become a single desktop notice. No prompt text on the lock screen.
    noticeTimer=setTimeout(async()=>{
      noticeTimer=undefined
      const items=[...notices.values()].filter(a=>inbox.items.some(b=>b.id===a.id && b.pending && b.signal===a.signal))
      notices.clear()
      if(!items.length || stopped || hidden || settings.backgroundAlerts===false || front!==false)return
      const count=items.filter(i=>waiting(i.state)).length
      const title=items.length>1 ? 'Agent Team · '+items.length+' 条新动态' : names[items[0].who]+' · '+items[0].project
      const body=items.length===1 ? waiting(items[0].state)?'等你确认或回复，点宠物继续。':
        isUnsuccessful(items[0].outcome)?'任务已停止，点宠物查看。':'任务已结束，点宠物看结果。':
        [count?count+' 条等你处理':'',items.length-count?(items.length-count)+' 条有结果':''].filter(Boolean).join(' · ')
      await call('notifications.show',{title:title.slice(0,100),body}).catch(()=>{})
    },1800)
  }

  function post(partial:boolean) {
    const items=inbox.items
    const running=items.filter(t=>t.state==='working').length
    const needs=items.filter(t=>waiting(t.state)).length
    const results=items.filter(t=>t.pending && t.state==='done').length
    send({items,partial,stayVisible:settings.stayVisible!==false,readings,positions,soloPosition,hoverOnly,solo:settings.singlePet!==false,
      seconds:Number(settings.rotationSeconds)||6,alerts:settings.backgroundAlerts!==false,
      completed:inbox.memory.completed})
    const summary=[needs?needs+' 等你':'',results?results+' 待看':'',running?running+' 运行':''].filter(Boolean).join(' · ')
    void bar('Team '+(summary||'空闲')+(partial?' *':''),
      '点击隐藏宠物 · 点宠物查看当前会话，点名牌列出任务'+(partial?' · 部分会话未同步':''),
      needs?'warning':results?'accent':'neutral')
  }
  let lastPartial=false
  function updateList() {
    inbox.update([...inbox.ids.values()],Date.now())
    saveInbox()
    if(!hidden)post(lastPartial)
  }
  function close() {
    const old=child
    child=undefined;front=undefined
    for(const done of pendingFocus.values())done('closed')
    old?.stdin.end()
    old?.kill()
    notices.clear()
  }
  async function toggle() {
    hidden=!hidden
    if(hidden)close()
    await orca.storage.set('hidden',hidden)
    await sync()
  }
  async function reset() {
    // Solo and multi-pet layouts are independent. Reflow only the visible layout.
    if(settings.singlePet===false){
      positions=names.map(()=>[])
      await orca.storage.set('positions',positions)
    }else{
      soloPosition=[46,116]
      await orca.storage.set('soloPosition',soloPosition)
    }
    if(hidden)await toggle()
    else post(lastPartial)
  }

  function focusChat(title:string) {
    const ref=++focusRequest
    return new Promise<string>(resolve=>{
      const timer=setTimeout(()=>finish('timeout'),5200)
      const finish=(status:string)=>{clearTimeout(timer);pendingFocus.delete(ref);resolve(status)}
      pendingFocus.set(ref,finish)
      send({focus:{ref,title}})
    })
  }
  async function activateChat(row:Target) {
    const live=await getChats().catch(()=>null)
    if(!live)return '无法核对会话，请稍后重试'
    const tab=resolveChat(row,live)
    if(!tab)return row.chat ? '标签已关闭或有重名，请在列表中核对' : '未取得会话标识，请刷新后重试'
    if(!child || stopped || hidden)return '已取消跳转'
    if(inbox.ids.get(row.id)?.stamp!==row.stamp)return '会话已变化，请重新选择'
    const same=async()=>{
      const active=await call('workspace.readContext',{})
      return active?.workspaceId===row.workspace || active?.workspaceId===tab.worktreeId
    }
    if(!await same()) {
      await call('workspace.open',{workspaceId:row.workspace})
      for(let i=0;i<10 && !await same();i++)await pause(110)
    }
    if(!await same())return '工作区尚未就绪，请重试'
    const result=await focusChat(tab.title)
    if(result==='ok' && await same())return ''
    if(result==='permission')return '请允许 Orca 使用辅助功能来定位对话'
    if(result==='ambiguous')return '同名标签较多，请手动选择'
    return '未确认对话标签，提醒已保留'
  }
  async function open(target:Target) {
    if(opening)return
    opening=true
    let error=''
    try{
      if(target.terminal){
        const {focused}=await call('terminal.focus',{terminalId:target.terminal})
        if(!focused)error='终端未能聚焦，提醒已保留'
      }else error=await activateChat(target)
      if(!error) {
        inbox.acknowledge(target)
        updateList()
      }
    }catch{error='暂时打不开会话，请重试'}
    finally{opening=false}
    lastJump=error || 'ok'
    if(error){send({feedback:error});signature='';schedule()}
  }

  async function message(line:string) {
    const [action,key,x,y]=line.split(' ')
    if(action==='ready'){helper=key;return}
    if(action==='front'){front=key==='1';return}
    if(action==='focused'){pendingFocus.get(Number(key))?.(x);return}
    if(action==='hide' && !hidden)return toggle()
    if(action==='reset')return reset()
    if(action==='labels'){
      hoverOnly=!hoverOnly
      await orca.storage.set('hoverOnly',hoverOnly)
      post(lastPartial);return
    }
    if(action==='stay'||action==='quota'){
      const key=action==='stay'?'stayVisible':'quotaAlerts'
      await orca.settings.set(key,settings[key]===false)
      return
    }
    if(action==='mode'||action==='alerts'){
      const name=action==='mode'?'singlePet':'backgroundAlerts'
      await orca.settings.set(name,settings[name]===false)
      return
    }
    if(action==='move' && (key==='solo' || (/^\d+$/.test(key) && Number(key)<names.length))){
      const pos=point([Number(x),Number(y)])
      if(!pos.length)return
      if(key==='solo'){soloPosition=pos;await orca.storage.set('soloPosition',pos)}
      else {positions[Number(key)]=pos;await orca.storage.set('positions',positions)}
      return
    }
    if(action==='clear'){inbox.clearDone();updateList();return}
    const target=inbox.ids.get(Number(key))
    if(!target || (x && x!==target.stamp)){
      if(action==='open')send({feedback:'会话已变化，请重新选择'})
      return
    }
    if(action==='open')return open(target)
    if(action==='snooze'||action==='seen') {
      inbox.acknowledge(target,action==='snooze'?Date.now()+600000:0)
      updateList()
      if(action==='snooze')send({feedback:'10 分钟后提醒，状态变化会提前通知'})
    }
  }

  function launch(){
    const path=['./launch.sh','../src/launch.sh'].map(p=>fileURLToPath(new URL(p,import.meta.url))).find(existsSync)
    if(!path)throw Error('找不到 launch.sh')
    const proc=spawn('/bin/sh',[path])
    child=proc
    let buffer=''
    proc.stdout.on('data',chunk=>{
      if(proc!==child)return
      buffer+=String(chunk)
      const lines=buffer.split('\n')
      buffer=lines.pop()!
      for(const line of lines)void message(line).catch(()=>send({feedback:'这次操作未成功，请重试'}))
    })
    proc.stderr.on('data',chunk=>console.error(String(chunk).slice(0,600)))
    proc.stdin.on('error',console.error)
    proc.on('error',console.error)
    proc.on('close',()=>{
      if(child!==proc)return
      child=undefined
      void bar('Team 离线','宠物窗口已退出，等待重连')
    })
  }

  async function sync(){
    if(stopped)return
    if(busy){queued=true;return}
    busy=true
    try{
      if(hidden){await bar('Team 隐藏','点击显示宠物');return}
      const {rows,partial}=await snapshot()
      if(stopped||hidden)return
      inbox.update(rows,Date.now())
      lastPartial=partial
      const before=JSON.stringify(quotaSeen)
      for(const [key,record] of Object.entries(quotaSeen))if(record.reset<Date.now()/1000)delete quotaSeen[key]
      readings=settings.quotaAlerts===false ? [] :
        await quotas.read([...inbox.ids.values()],quotaSeen,thresholds(settings.remainingLevels)).catch(()=>[])
      if(stopped||hidden)return
      if(before!==JSON.stringify(quotaSeen))await orca.storage.set('quotaSeen',quotaSeen)

      if(!child)launch()
      if(!soloPosition.length){
        const original=positions[inbox.items[0]?.who??0]
        soloPosition=original?.length ? [...original] : [46,116]
        await orca.storage.set('soloPosition',soloPosition)
      }
      saveInbox()
      post(partial)
      desktopAlerts(inbox.fresh)
      for(const reading of readings.filter(r=>r.alert)) {
        const task=inbox.ids.get(reading.id)
        if(task && front===false && settings.stayVisible===false && settings.backgroundAlerts!==false){
          void call('notifications.show',{title:names[task.who]+' 剩余额度',body:reading.text}).catch(()=>{})
        }
      }
      for(const reading of readings)reading.alert=false
    }catch(err){
      console.error(err)
      close()
      await bar('Team 离线','无法同步状态，等待重试')
    }finally{
      busy=false
      if(queued){queued=false;schedule()}
    }
  }
  // Read-only diagnostics. No conversation text or tab/session identifiers.
  orca.panels.handle('team.status',()=>({
    hidden, solo:settings.singlePet!==false, seconds:Number(settings.rotationSeconds)||6,
    helper:child ? helper : 'off', front:front===true, partial:lastPartial, lastJump,
    stayVisible:settings.stayVisible!==false, quotas:readings.map(r=>r.text), completed:inbox.memory.completed,
    tasks:inbox.items.map(i=>({agent:names[i.who],state:i.state,pending:i.pending,
      named:!!i.title,route:inbox.ids.get(i.id)?.terminal?'terminal':inbox.ids.get(i.id)?.chat?'chat':'unknown'}))
  }))
  orca.commands.register('agent-team.toggle',toggle)
  orca.commands.register('agent-team.reset',reset)
  orca.events.on('agent.status.changed',ev=>{
    if(ev.sessionId && ev.paneKey)paneSessions.set(ev.paneKey,ev.sessionId)
    if(ev.mainAgent?.outcome){
      const entry={since:ev.mainAgent.stateStartedAt,outcome:ev.mainAgent.outcome}
      for(const key of [ev.terminalId,ev.paneKey,ev.sessionId])if(key)outcomes.set(key,entry)
    }
    if(paneSessions.size>1000)paneSessions.clear()
    if(outcomes.size>3000)outcomes.clear()
    schedule()
  })
  orca.events.on('workspace.changed',schedule)
  orca.settings.onDidChange(async({key})=>{
    settings[key]=(await orca.settings.get())[key]
    if(key==="quotaAlerts" || key==="remainingLevels")schedule()
    if(!hidden && child)post(lastPartial)
  })
  const heartbeat=setInterval(sync,10000)
  stop=()=>{stopped=true;clearInterval(heartbeat);clearTimeout(debounce);clearTimeout(noticeTimer);close()}
  await sync()
}

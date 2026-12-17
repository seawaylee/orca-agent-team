import { createHash } from 'node:crypto'

// Slots are persisted in the inbox and positions. Append in Atlas.models order.
const agents = [
  ['codex', 'Codex'],
  ['antigravity', 'Antigravity'],
  ['zcode', 'ZCode'],
  ['claude', 'Claude Code'],
  ['dsh', 'DSH'],
]
export const roster = agents.map(([id])=>id)
export const names = agents.map(([,name])=>name)
export type State = 'working' | 'blocked' | 'waiting' | 'done'
export type Chat = {
  worktreeId: string, orcaSessionId: string, paneKey: string, title: string, agent: string,
  state: State, hostId: string, updatedAt: number
}
export type Row = {
  workspace: string, path: string, host: string, project: string, terminal: string | null,
  session: string | null, agent: string, title: string, state: State, since: number,
  chat?: Chat, outcome?: string
}
export type Target = Row & {key: string, id: number, who: number, stamp: string}
export type Item = {
  id: number, stamp:string, who: number, title: string, project: string, state: State, since: number,
  pending: boolean, signal: number, snoozed: boolean, outcome: string
}
export function index(agent: string) {
  const id = agent.toLowerCase().replace(/[^a-z]/g, '')
  // A substring match for "dsh" would also pick up CloudShell and Redshift.
  return roster.findIndex(name => name==='dsh'
    ? id==='deepseekharness' || /(^|[^a-z0-9])dsh($|[^a-z0-9])/i.test(agent)
    : id.includes(name))
}
export function waiting(state: State) {return state === 'waiting' || state === 'blocked'}
export function clean(text: string) {
  return (text || '').replace(/[\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim()
}

// Session titles are local UI labels. Do not store snippets or plugin paths in the ledger.
function hash(input: unknown) {
  return createHash('sha256').update(JSON.stringify(input)).digest('hex').slice(0,32)
}

export function matches(row: Row, chat: Chat) {
  const path = chat.worktreeId.slice(chat.worktreeId.indexOf('::')+2)
  return row.host === chat.hostId && index(row.agent) === index(chat.agent) &&
    (row.workspace === chat.worktreeId || (chat.worktreeId.includes('::') && row.path === path))
}

// agents.list gives the provider session id and sometimes just the workspace title.
// CLI chat ids refer to Orca tabs and must never be substituted for provider ids.
// Match a workspace as a set. Two running chats in one repo are not interchangeable.
export function withChats(rows: Row[], chats: Chat[], paneSessions: Map<string,string>): Row[] {
  const out: Row[] = []
  const buckets = new Map<string,Row[]>()
  for(const row of rows) {
    if(row.terminal || index(row.agent)<0) {out.push(row);continue}
    const key=JSON.stringify([row.workspace,index(row.agent)])
    const bucket=buckets.get(key) ?? []
    bucket.push(row)
    buckets.set(key,bucket)
  }
  for(const bucket of buckets.values()) {
    const group=chats.filter(chat=>matches(bucket[0],chat))
    if(!group.length) {out.push(...bucket);continue}
    const free=new Set(bucket)
    for(const chat of group) {
      const known=paneSessions.get(chat.paneKey)
      const exact=known ? bucket.find(r=>r.session===known) : undefined
      const same=[...free].filter(r=>r.state===chat.state)
      const single=bucket.length===1 && group.length===1
      const bound=exact ?? (single ? bucket[0] : same.length===1 && group.filter(c=>c.state===chat.state).length===1 ? same[0] : undefined)
      // Multiple same-state labels have no guaranteed host order. Use CLI identity
      // and state for each one instead of zipping by position.
      const base=bound ?? same[0] ?? [...free][0]
      if(!base)continue
      free.delete(base)
      out.push({...base, chat, state:bound?.state ?? chat.state,
        title:chat.title || bound?.title || '', session:bound?.session ?? null,
        since:bound?.since ?? chat.updatedAt, outcome:bound?.outcome})
    }
    out.push(...free)
  }
  return out
}

type Entry = {
  state: State, since: number, signal: number, version: number, seen: boolean,
  snooze: number, updated: number, outcome: string
}
type Memory = {day:string, completed:number, records:Record<string,Entry>}
function dayOf(ms:number) {
  const d=new Date(ms)
  return [d.getFullYear(),d.getMonth()+1,d.getDate()].join('-')
}
export function taskPriority(item:Item) {
  if (item.pending && waiting(item.state))return 0
  if (item.pending)return 1
  if (item.state==='working')return 2
  return waiting(item.state) ? 3 : 4
}
export function isUnsuccessful(outcome:string) {
  return ['failure','cancellation','interruption','superseded','unconfirmed'].includes(outcome)
}

export class Inbox {
  memory: Memory
  ids = new Map<number,Target>()
  items: Item[] = []
  fresh: Item[] = []
  dirty = false
  sequence = 0
  constructor(saved: unknown) {
    const v = saved as Memory|null
    this.memory = v?.records && typeof v.records==='object' ? v : {day:'',completed:0,records:{}}
  }
  private record(target:Target) {
    const e=this.memory.records[target.key]
    return e && String(e.version)===target.stamp ? e : undefined
  }
  acknowledge(target:Target, snooze=0) {
    const e=this.record(target)
    if(!e || e.state==='working')return
    e.seen=!snooze
    e.snooze=snooze
    this.dirty=true
  }
  clearDone() {
    for(const t of this.ids.values())if(t.state==='done')this.acknowledge(t)
  }
  // Do not treat refreshing, renaming a tab or opening the same menu as new work.
  update(rows:Row[], now:number) {
    const day=dayOf(now), m=this.memory
    if(m.day!==day) {m.day=day;m.completed=0;this.dirty=true}
    const available=new Map([...this.ids.values()].map(t=>[t.key,t]))
    const next=new Map<number,Target>(), items:Item[]=[]
    const used=new Set<string>()
    this.fresh=[]
    for(const r of rows) {
      const who=index(r.agent)
      if(who<0)continue
      const stable=r.terminal || r.chat?.paneKey || r.session || r.title
      const base=hash([r.workspace,who,stable])
      let key=base, occurrence=0
      while(used.has(key))key=base+'-'+(++occurrence)
      used.add(key)
      const old=available.get(key)
      const id=old?.id ?? ++this.sequence
      const since=r.since>0 && r.since<=now+5000 ? r.since : now
      let e=m.records[key]
      // updatedAt on the CLI advances for individual messages, not just turns.
      const sameEpoch = r.chat && !r.session || !r.since || e?.since===since
      const transition=!e || e.state!==r.state || (!sameEpoch && (r.state==='done'||waiting(r.state)))
      if(transition) {
        const freshDone=r.state==='done' && (e?.state==='working' || waiting(e?.state) ||
          (!!r.since && now-since<20000))
        const notify=waiting(r.state) || freshDone
        if(freshDone && !isUnsuccessful(r.outcome || '') && dayOf(since)===day)m.completed++
        e=m.records[key]={state:r.state,since,signal:notify?now:0,version:(e?.version??0)+1,
          seen:!notify,snooze:0,updated:now,outcome:r.outcome||''}
        this.dirty=true
      } else if(now-e.updated>3600000) {e.updated=now;this.dirty=true}
      const due=e.snooze>0 && e.snooze<=now
      if(due){e.snooze=0;e.signal=now;e.seen=false;this.dirty=true}
      const target={...r,key,id,who,stamp:String(e.version)}
      next.set(id,target)
      const item:Item={id,stamp:target.stamp,who,title:clean(r.title).slice(0,155),project:clean(r.project).slice(0,80),
        state:e.state,since:e.since,signal:e.signal,pending:!e.seen && !e.snooze,
        snoozed:!!e.snooze,outcome:e.outcome}
      items.push(item)
      if((transition || due) && item.pending)this.fresh.push(item)
    }
    for(const [key,e] of Object.entries(m.records)){
      if(!used.has(key) && now-e.updated>7*86400000){delete m.records[key];this.dirty=true}
    }
    this.ids=next
    this.items=items.sort((a,b)=>taskPriority(a)-taskPriority(b) ||
      (a.pending && b.pending ? b.signal-a.signal : 0) || b.since-a.since || a.id-b.id)
    return this.items
  }
}

import { execFile } from 'node:child_process'
import { existsSync } from 'node:fs'
import { clean, index, matches, type Chat, type Row } from './sessions.ts'

async function cli(args:string[]) {
  const executable = [process.env.ORCA_CLI_COMMAND,
    '/Applications/Orca.app/Contents/Resources/bin/orca','/usr/local/bin/orca']
    .find((v):v is string=>!!v && v.startsWith('/') && existsSync(v))
  if(!executable)throw Error('Orca CLI 不可用')
  return new Promise<string>((resolve,reject)=>{
    execFile(executable,[...args,'--json'],{timeout:6500,maxBuffer:8*1024*1024},
      (err,out)=>err?reject(Error('Orca CLI 未响应')):resolve(out))
  })
}

// Only metadata crosses into the overlay. Do not log or retain lastAssistantMessage.
export async function listChats(): Promise<Chat[]> {
  const result=JSON.parse(await cli(['agent','list'])).result
  if(!Array.isArray(result?.agents) || result.truncated)throw Error('会话列表不完整')
  return result.agents.filter((p:Chat & {kind:string})=>p.kind==='chat' && p.paneKey && p.orcaSessionId
      && p.worktreeId && index(p.agent||'')>=0)
    .map((p:Chat)=>({hostId:p.hostId||'local',worktreeId:p.worktreeId,agent:p.agent,
      orcaSessionId:p.orcaSessionId,paneKey:p.paneKey,state:p.state,updatedAt:p.updatedAt,
      title:clean(p.title||'')}))
}

export function resolveChat(row:Row, all:Chat[]) {
  const candidates=all.filter(c=>matches(row,c))
  const exact=row.chat ? candidates.filter(c=>c.orcaSessionId===row.chat!.orcaSessionId && c.paneKey===row.chat!.paneKey) : []
  if(!row.chat || exact.length!==1)return null
  const c=exact[0]
  return c.title && c.title.length<=512 && !all.some(x=>x!==c && x.worktreeId===c.worktreeId && x.title===c.title) ? c : null
}

// Only use the exact terminal handle -> PTY mapping, never a selected account guess.
export async function terminalPtys():Promise<Map<string,string>> {
  const terminals=JSON.parse(await cli(['terminal','list'])).result?.terminals ?? []
  return new Map(terminals.map((t:{handle:string,ptyId:string})=>[t.handle,t.ptyId]))
}

// Node 24: node --test test/worker.mjs. Never focus a real tab in this harness.
import {test} from 'node:test'
import assert from 'node:assert/strict'
import cp from 'node:child_process'
import {syncBuiltinESMExports} from 'node:module'
import {EventEmitter} from 'node:events'
import {setTimeout as wait} from 'node:timers/promises'
import {start,deactivate} from '../src/worker.ts'
import {Inbox, withChats} from '../src/sessions.ts'
import {resolveChat} from '../src/navigation.ts'

const now=Date.now()
function row(session,state,agent='codex',since=now) {
  return {session,agent,path:'/demo',workspace:'ws',title:session,host:'local',project:'demo',state,since,terminal:null}
}
function chat(id,title,state) {
  return {worktreeId:'repo::/demo',hostId:'local',orcaSessionId:id,paneKey:'pane-'+id,agent:'codex',state,title,updatedAt:now}
}

test('同一项目两个会话，按真实 pane 绑定，列表倒序后仍定位到同一条',()=>{
  const inbox=new Inbox()
  const a=chat('1','修复日程','working'),b=chat('2','修复侧栏','working')
  const both=[row('aa','working'),row('bb','working')]
  const map=new Map([['pane-1','aa'],['pane-2','bb']])
  const first=inbox.update(withChats(both,[b,a],map),now).find(t=>t.title===a.title)
  const second=inbox.update(withChats(both.reverse(),[a,b],map),now+1).find(t=>t.title===a.title)
  assert.equal(first.id,second.id)
  const target=inbox.ids.get(first.id)
  assert.equal(target.session,'aa')
  assert.equal(resolveChat(target,[b,a]),a)
  assert.equal(resolveChat(target,[b]),null)
  assert.equal(resolveChat(target,[a,{...b,title:a.title}]),null)
  assert.equal(resolveChat(target,[{...a,worktreeId:'repo::/other'}]),null)
  assert.equal(resolveChat(target,[{...a,hostId:'ssh:other'}]),null)
})

test('重启不重复通知历史结束项，等回复、稍后提醒和新一轮分别生效',()=>{
  let box=new Inbox()
  const update=(state,t,since=t,outcome='')=>box.update([{...row('1',state,'codex',since),outcome}],t)[0]
  assert.equal(update('done',now,now-900000).pending,false)
  update('working',now+10)
  let item=update('waiting',now+20)
  assert.equal(item.pending,true)
  assert.equal(box.fresh.length,1)
  update('waiting',now+21,now+20)
  assert.equal(box.fresh.length,0)
  const old=box.ids.get(item.id)
  box.acknowledge(old,now+600000)
  box=new Inbox(structuredClone(box.memory))
  assert.equal(update('waiting',now+500000,now+20).snoozed,true)
  assert.equal(update('waiting',now+600001,now+20).pending,true)
  assert.equal(box.fresh.length,1)
  item=update('done',now+601000)
  box.acknowledge(old)
  assert.equal(update('done',now+602000,now+601000).pending,true)
  assert.equal(box.fresh.length,0)
  assert.equal(box.memory.completed,1)
  box.clearDone()
  const reloaded=new Inbox(structuredClone(box.memory))
  box=reloaded
  assert.equal(update('done',now+603000,now+601000).pending,false)
  assert.equal(box.fresh.length,0)
  update('working',now+604000)
  assert.equal(update('done',now+605000,now+605000,'failure').outcome,'failure')
  assert.equal(box.memory.completed,1)
})
test('后台重新排序和心跳不能触发重复完成提醒',()=>{
  const inbox=new Inbox()
  const r={...row(null,'done'),chat:chat('A','新会话','done')}
  inbox.update([r],now)
  inbox.clearDone()
  assert.equal(inbox.update([{...r,since:now+8}],now+10)[0].pending,false)
  assert.equal(inbox.fresh.length,0)
})

async function host(t) {
  const events={},commands={},handlers={},calls=[],saved={positions:[[71,200],[],[4,90],[]]},updates=[],options={}
  let alive=0,pipe,onSetting,active='other'
  t.mock.method(cp,'spawn',()=>{
    alive++
    pipe=new EventEmitter()
    return Object.assign(new EventEmitter(),{
      stdout:pipe,stderr:new EventEmitter(),
      stdin:Object.assign(new EventEmitter(),{write:s=>updates.push(JSON.parse(s)),end(){}}),
      kill:()=>alive--
    })
  })
  syncBuiltinESMExports()
  t.after(()=>{deactivate();t.mock.restoreAll();syncBuiltinESMExports()})
  const chats=[chat('A','标签 A','working'),chat('B','标签 B','waiting')]
  const agents=[
    {agent:'codex',state:'working',stateStartedAt:now,sessionId:'a',terminalId:null},
    {agent:'codex',state:'waiting',stateStartedAt:now,sessionId:'b',terminalId:null},
    {agent:'zcode',state:'blocked',stateStartedAt:now,terminalId:'term1',title:'工作流'},
    {agent:'claude',state:'done',stateStartedAt:now-900000,terminalId:'term2',title:'清理'}]
  const orca={
    panels:{handle:(k,f)=>handlers[k]=f},
    events:{on:(k,f)=>events[k]=f},commands:{register:(k,f)=>commands[k]=f},
    settings:{get:async()=>options,set:async(k,v)=>{options[k]=v;await onSetting({key:k})},onDidChange:f=>onSetting=f},
    storage:{get:k=>saved[k],set:async(k,v)=>{saved[k]=v}},
    host:{call:async(k,p)=>{
      if(k==='workspace.list')return {workspaces:[{id:'ws',path:'/demo',project:'demo',hostId:'local'}]}
      if(k==='agents.list')return {agents}
      if(k==='workspace.readContext')return {workspaceId:active}
      if(k==='workspace.open')active=p.workspaceId
      if(k!=='statusBar.update')calls.push([k,p])
      return {focused:true}
    }}
  }
  await start(orca,async()=>chats)
  return {updates,commands,saved,calls,agents,events,chats,handlers,send:s=>pipe.emit('data',Buffer.from(s+'\n')),alive:()=>alive,
    last:()=>updates.filter(x=>x.items).at(-1)}
}

test('DSH 聊天和终端各自跳转，等待和完成提醒跟随对应会话',async t=>{
  const h=await host(t)
  const agent={agent:'DeepSeek Harness',state:'waiting',stateStartedAt:now,sessionId:'native',terminalId:null}
  const tab={...chat('D','蓝鲸任务','waiting'),agent:'dsh'}
  h.agents.push(agent,{agent:'dsh',state:'working',stateStartedAt:now,terminalId:'term-dsh',title:'命令行'})
  h.chats.push(tab)
  h.events['agent.status.changed']({paneKey:tab.paneKey,sessionId:agent.sessionId})
  await wait(315)
  const tasks=()=>h.last().items.filter(i=>i.who===4)
  const [waiting,working]=tasks()
  assert.equal(waiting.title,tab.title)
  assert.equal(waiting.pending,true)
  assert.equal(working.title,'命令行')
  assert.deepEqual(h.handlers['team.status']().tasks.filter(i=>i.agent==='DSH').map(i=>i.route),['chat','terminal'])
  h.send('open '+working.id+' '+working.stamp)
  await wait(10)
  assert.deepEqual(h.calls[0],['terminal.focus',{terminalId:'term-dsh'}])
  assert.equal(tasks()[0].pending,true)
  h.send('open '+waiting.id+' '+waiting.stamp)
  await wait(10)
  const {focus}=h.updates.at(-1)
  assert.equal(focus.title,tab.title)
  h.send('focused '+focus.ref+' ok')
  await wait(10)
  assert.equal(tasks().find(i=>i.id===waiting.id).pending,false)
  agent.state=tab.state='done'
  agent.stateStartedAt=Date.now()
  h.events['agent.status.changed']({paneKey:tab.paneKey,sessionId:agent.sessionId,
    mainAgent:{stateStartedAt:agent.stateStartedAt,outcome:'success'}})
  await wait(315)
  const done=tasks().find(i=>i.id===waiting.id)
  assert.equal(done.outcome,'success')
  assert.equal(done.pending,true)
  assert.equal(h.last().completed,1)
})

test('终端直达，聊天验证成功才已读，不误清状态变化以后的新提醒',async t=>{
  const h=await host(t)
  const all=h.last().items
  const chat=all.find(i=>i.title==='标签 B'),terminal=all.find(i=>i.title==='工作流')
  assert.equal(chat.pending,true)
  h.send('open '+terminal.id+' '+terminal.stamp)
  await wait(10)
  assert.deepEqual(h.calls[0],['terminal.focus',{terminalId:'term1'}])
  assert.equal(h.last().items.find(i=>i.id===terminal.id).pending,false)
  const open='open '+chat.id+' '+chat.stamp
  h.send(open)
  await wait(10)
  assert.deepEqual(h.calls[1],['workspace.open',{workspaceId:'ws'}])
  assert.equal(h.updates.at(-1).focus.title,'标签 B')
  h.send('focused 1 ambiguous')
  await wait(10)
  assert.equal(h.last().items.find(i=>i.id===chat.id).pending,true)
  h.send(open)
  await wait(10)
  h.send('focused 2 ok')
  await wait(10)
  assert.equal(h.last().items.find(i=>i.id===chat.id).pending,false)
  h.agents[1].state=h.chats[1].state='done'
  h.events['agent.status.changed']({})
  await wait(315)
  h.send(open)
  assert.ok(h.updates.at(-1).feedback)
  assert.equal(h.last().items.find(i=>i.id===chat.id).pending,true)
})

test('默认一只，拖动跨形态记忆，切换模式与重新排队不覆盖另一份布局',async t=>{
  const h=await host(t)
  const {send,last,saved,commands}=h
  assert.equal(last().solo,true)
  assert.deepEqual(last().soloPosition,last().positions[last().items[0].who])
  send('move solo 18 88')
  send('mode')
  await wait(10)
  assert.equal(last().solo,false)
  assert.deepEqual(last().positions,[[71,200],[],[4,90],[],[]])
  send('move 2 21 45')
  send('move 4 -106.5 70')
  send('move 5 90 90')
  assert.deepEqual(saved.positions,[[71,200],[],[21,45],[],[-106.5,70]])
  send('reset')
  await wait(10)
  assert.deepEqual(last().positions,[[],[],[],[],[]])
  send('labels')
  send('mode')
  await wait(10)
  assert.equal(last().solo,true)
  assert.equal(last().hoverOnly,true)
  assert.deepEqual(last().soloPosition,[18,88])
  await commands['agent-team.toggle']()
  assert.equal(h.alive(),0)
  await commands['agent-team.toggle']()
  assert.equal(h.alive(),1)
  assert.deepEqual(last().soloPosition,[18,88])
})

test('拖到 Orca 窗口外面（负偏移）照常记住，乱码仍丢弃',async t=>{
  const h=await host(t)
  const {send,last,saved}=h
  send('move solo -310.5 88')
  send('move 2 -12 -40')
  send('move 3 x 1')
  send('move 1 5')
  await wait(10)
  assert.deepEqual(saved.soloPosition,[-310.5,88])
  assert.deepEqual(saved.positions[2],[-12,-40])
  assert.deepEqual(saved.positions[1],[])
  assert.deepEqual(saved.positions[3],[])
  send('labels')
  await wait(10)
  assert.deepEqual(last().soloPosition,[-310.5,88])
  assert.deepEqual(last().positions[2],[-12,-40])
  send('reset')
  await wait(10)
  assert.deepEqual(last().soloPosition,[46,116])
})

test('离开 Orca 合并提醒，不发送对话内容',async t=>{
  const h=await host(t)
  h.send('front 0')
  await wait(1920)
  const push=h.calls.filter(([k])=>k==='notifications.show')
  assert.equal(push.length,1)
  assert.ok(push[0][1].body.includes('2 条等你'))
  assert.ok(!JSON.stringify(push).includes('标签'))
})

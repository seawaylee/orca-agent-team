import {test} from 'node:test'
import assert from 'node:assert/strict'
import cp from 'node:child_process'
import {syncBuiltinESMExports} from 'node:module'
import {index, names, roster} from '../src/sessions.ts'
import {listChats} from '../src/navigation.ts'

test('DSH 固定用第五个位置，兼容显示名，不误认其他工具或模型名',()=>{
  assert.deepEqual(roster,['codex','antigravity','zcode','claude','dsh'])
  assert.deepEqual(names,['Codex','Antigravity','ZCode','Claude Code','DSH'])
  for(const name of ['dsh','DSH','DeepSeek Harness','DeepSeekHarness','deepseek-harness','dsh-acp']){
    assert.equal(index(name),4,name)
  }
  for(const name of ['CloudShell','Redshift','deepseek-v4-pro',''])assert.equal(index(name),-1,name)
})

test('Orca 会话列表只提取 DSH 聊天路由和标题，不带消息正文',async t=>{
  const original=process.env.ORCA_CLI_COMMAND
  process.env.ORCA_CLI_COMMAND=process.execPath
  t.after(()=>{
    if(original===undefined)delete process.env.ORCA_CLI_COMMAND
    else process.env.ORCA_CLI_COMMAND=original
    t.mock.restoreAll()
    syncBuiltinESMExports()
  })
  const chat={agent:'dsh',worktreeId:'repo::/demo',hostId:'local',orcaSessionId:'d',paneKey:'pane-d',
    title:'检查动画',state:'working',updatedAt:100}
  t.mock.method(cp,'execFile',(_,args,options,done)=>{
    assert.deepEqual(args,['agent','list','--json'])
    const agents=[{...chat,kind:'chat',lastAssistantMessage:'不显示'},
      {...chat,kind:'terminal'},{...chat,kind:'chat',agent:'cloudshell'}]
    done(null,JSON.stringify({result:{agents}}))
  })
  syncBuiltinESMExports()
  assert.deepEqual(await listChats(),[chat])
})

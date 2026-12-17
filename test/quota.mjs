import {test} from 'node:test'
import assert from 'node:assert/strict'
import {account,remaining,thresholds} from '../src/quota.ts'
import {index} from '../src/sessions.ts'
test('实际启动账号优先，不串默认账号',()=>{
  assert.equal(account('/a/codex-accounts/abc/home','codex','/demo'),'abc')
  assert.equal(account('/demo/.codex','codex','/demo'),'default')
  assert.equal(account('/a/other','codex','/demo'),null)
})
test('合并 5h/7d，单档去重，重置后重发，跳过过期数据',()=>{
  const series={session:{windowMinutes:300,points:[[950,80,5000]]},weekly:{windowMinutes:10080,points:[[900,45,8500]]}}
  const seen={}
  const read=()=>remaining(series,'',seen,thresholds('20%,10，5'),1000,true)
  assert.deepEqual(read(),{text:'5h 20%  ·  7d 55%',alert:true,low:true})
  assert.equal(read().alert,false)
  series.weekly.points.push([990,93,8500])
  assert.equal(read().alert,true)
  series.session.points.push([992,96,5030])
  assert.equal(read().alert,true)
  assert.equal(read().alert,false)
  series.session.points.push([994,95,9000])
  assert.equal(read().alert,true)
  series.session.points.push([995,99,998])
  assert.match(read().text,/5h —/)
})
test('额度按账号出一行，同一账号的多个会话不重复',async()=>{
  const {mkdtempSync,writeFileSync}=await import('node:fs')
  const {tmpdir}=await import('node:os')
  const {join}=await import('node:path')
  const root=mkdtempSync(join(tmpdir(),'agent-team-quota-'))
  process.env.ORCA_USER_DATA_PATH=root
  const point=[Date.now()/1000,20,Date.now()/1000+5000]
  writeFileSync(join(root,'orca-usage-readings.json'),JSON.stringify({series:{
    'local|zcode|default|session':{windowMinutes:300,points:[point]},
    'local|zcode|default|weekly':{windowMinutes:10080,points:[point]}}}))
  const {Quotas}=await import('../src/quota.ts')
  const row=(id,agent)=>({id,who:index(agent),agent,host:'local',chat:undefined,terminal:null,state:'working',project:'p'+id})
  // 三个 ZCode 会话分属不同项目，额度相同，只能出账号的第一行。
  const readings=await new Quotas().read([row(4,'dsh'),row(1,'zcode'),row(2,'zcode'),row(3,'zcode')],{},[0])
  assert.deepEqual(readings.map(r=>[r.id,r.account]),[[1,'默认账号']])
})

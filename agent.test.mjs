import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { installAgent } from './plugin/agent.js'

test('sessions are lazy, isolated, and reused after panel replacement', async t => {
  const old = process.env.DSH_HOME
  const home = mkdtempSync(join(tmpdir(),'skydive-agent-'))
  process.env.DSH_HOME = home
  t.after(() => {
    if (old === undefined) delete process.env.DSH_HOME
    else process.env.DSH_HOME = old
    rmSync(home, {recursive:true,force:true})
  })
  const events = {}, writes = [], requests = [], cancelled = []
  let creates = 0
  const makePanel = () => ({notify(){}, socket:{writable:true,write:line => writes.push(JSON.parse(line))}})
  let panel = makePanel()
  const agent = {id:'dedicated'}
  const ctx = {
    on(name, fn) { events[name] = fn },
    effect(fn) { t.after(fn()) },
    sessionController:{
      async create({cwd}) {
        creates++
        assert.equal(cwd,join(home,'skydive-workspace'))
        return {sessionId:agent.id}
      },
      async rename() {},
      async prompt(request) { requests.push(request) },
      cancel({sessionId}) { cancelled.push(sessionId) }
    }
  }
  const bridge = installAgent(ctx, () => panel)
  assert.equal(creates,0)
  await bridge.dispatch(panel,{action:'execute',text:'one'})
  events['agent/status']({agent,status:'running'})
  const stream = (id, type, text) => events['agent/assistant-stream']({agent:{id},frame:{type:'chunk',chunk:{type,text}}})
  stream('other','text-delta','private chat')
  stream(agent.id,'reasoning-delta','reasoning')
  stream(agent.id,'tool-call-delta','arguments')
  stream(agent.id,'text-delta','a')
  stream(agent.id,'text-delta','b')
  panel = makePanel()
  bridge.publish()
  assert.deepEqual(writes.at(-1), {running:true,reply:'ab'})
  events['agent/status']({agent:{id:'other'},status:'idle'})
  await bridge.dispatch(panel,{action:'steer',text:'two'})
  await bridge.dispatch(panel,{action:'stop'})
  assert.deepEqual(cancelled,[agent.id])
  assert.equal(creates,1)
  assert.deepEqual(requests.map(r=>[r.sessionId,r.mode]),[[agent.id,'queue'],[agent.id,'steer']])
  assert.notEqual(requests[0].requestId,requests[1].requestId)
  events['agent/status']({agent,status:'idle'})
  await assert.rejects(bridge.dispatch(panel,{action:'steer',text:'late'}),/状态已变化/)
})

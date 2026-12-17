import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { installAgent } from './plugin/agent.js'

const mockCtx = {tools:{getAll:()=>[],guard:()=>()=>{},restrict:()=>()=>{}}}
const route = {provider:'deepseek-account',model:'deepseek-flash'}
function agentWithThinking(id, selections) {
  return {id,ctx:mockCtx,model:{
    current: () => selections.at(-1) ?? {...route,reasoningEffort:'low'},
    select: selection => selections.push(selection)
  }}
}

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
  const selections = []
  const agent = agentWithThinking('dedicated', selections)
  const ctx = {
    on(name, fn) { events[name] = fn },
    effect(fn) { t.after(fn()) },
    llm:{async resolveCallConfig(selection) { assert.equal(selection.reasoningEffort,'off') }},
    sessionController:{
      async resolveAgent(id) { assert.equal(id,agent.id); return {agent} },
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
  const progress = events['cua/operation-submit']
  const before = writes.length
  progress({sessionId:'other',method:'click'})
  progress({sessionId:agent.id,method:'unknown'})
  assert.equal(writes.length,before)
  progress({sessionId:agent.id,method:'paste',target:{appName:'Notes',windowTitle:'private'},text:'sensitive'})
  assert.deepEqual(writes.at(-1),{operation:'Notes · 粘贴'})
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
  assert.deepEqual(selections,[{...route,reasoningEffort:"off"}])
  assert.deepEqual(requests.map(r=>[r.sessionId,r.mode]),[[agent.id,'queue'],[agent.id,'steer']])
  assert.notEqual(requests[0].requestId,requests[1].requestId)
  events['agent/status']({agent,status:'idle'})
  await assert.rejects(bridge.dispatch(panel,{action:'steer',text:'late'}),/状态已变化/)
})

test('fresh session clears replies, ignores old events and preserves mode on corrections', async t => {
  const old = process.env.DSH_HOME
  const home = mkdtempSync(join(tmpdir(),'skydive-reset-'))
  process.env.DSH_HOME = home
  t.after(() => {
    if (old === undefined) delete process.env.DSH_HOME
    else process.env.DSH_HOME = old
    rmSync(home, {recursive:true,force:true})
  })
  const events = {}, writes = [], requests = []
  const panel = {notify(){}, socket:{writable:true, write:line => writes.push(JSON.parse(line))}}
  let guard, mask
  const tools = {
    getAll:()=>[{name:'skill'},{name:'cua_run_code'}],
    guard(fn) { guard = fn; return () => { guard = undefined } },
    restrict(filter) { mask = filter.allow; return () => { mask = undefined } }
  }
  let creates = 0
  const bridge = installAgent({
    on(name,fn) { events[name] = fn },
    effect(fn) { t.after(fn()) },
    agentDefaultModel:{currentSelection: () => route},
    llm:{async resolveCallConfig() {}},
    sessionController:{
      async resolveAgent() {
        return {agent:{ctx:{tools},model:{current:()=>undefined, select:choice => assert.deepEqual(choice,{...route,reasoningEffort:'off'})}}}
      },
      async create() { return {sessionId:String(++creates)} },
      async rename() {},
      async prompt(request) { requests.push(request.content[0].text) }
    }
  }, () => panel)
  const send = action => bridge.dispatch(panel,{action,text:'试试'})
  const status = (id,status) => events['agent/status']({agent:{id},status})
  const first = send('ask')
  await assert.rejects(send('newSession'), /先结束/)
  await first
  assert.deepEqual(mask,[])
  assert.match(guard({name:'cua_run_code'}),/只问答/)
  status('1','running')
  await assert.rejects(send('newSession'), /先结束/)
  await send('steer')
  assert.match(requests[1], /不要调用工具/)
  status('1','idle')
  assert.equal(mask,undefined)
  assert.equal(guard,undefined)
  await send('newSession')
  assert.equal(creates,1)
  assert.equal(panel.armed,undefined)
  assert.deepEqual(writes.at(-1),{running:false,reply:''})
  await send('observe')
  assert.equal(panel.sessionId,'2')
  status('1','running')
  assert.equal(bridge.running,false)
  status('2','running')
  await send('steer')
  assert.match(requests[3], /禁止点击/)
})

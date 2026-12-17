import assert from 'node:assert/strict'
import test from 'node:test'
import { installQuestions } from './plugin/questions.js'

test('Only a matching floating task receives simple clarification, never approval or plan review', async () => {
  const events = {}
  const writes = []
  const agent = {id:'one'}
  const panel = {expanded:true, armed:'任务', sessionId:'one',
    socket: {writable:true, write:line => writes.push(JSON.parse(line))}}
  installQuestions({on:(event, listener) => { events[event] = listener }}, () => panel)
  const ask = events['user-questions/request']
  const next = () => 'DSH'
  const q = {id:'target', question:'哪个页面？'}
  const request = {agent, questions:[q]}
  assert.equal(await ask(request,next), 'DSH')
  const step = turn => events['agent/pre-step']({agent, turn,
    messages:[{content:[{type:'text',text:'任务'}]}]}, next)
  step(1)
  for (const patch of [{agent:{id:'two'}},{questions:[q,q]}, {wait:{timed:true}},
    {questions:[{...q,multiSelect:true}]},
    {questions:[{...q,intent:{kind:'plan-review'}}]}]) {
    assert.equal(await ask({...request,...patch},next), 'DSH')
  }
  assert.equal(writes.length,0)
  const approval = ask({...request,wait:{timed:true},questions:[{...q,intent:{kind:'approval'}}]},next)
  assert.equal(panel.pending,undefined)
  assert.ok(writes[0].approvalId)
  assert.equal(await approval,'DSH')
  assert.deepEqual(writes[1],{dismissApproval:writes[0].approvalId})
  writes.length = 0
  const first = ask(request,next)
  const pending = panel.pending
  assert.equal(writes[0].question, q.question)
  pending.finish()
  assert.equal(await first,'DSH')
  const second = ask(request,next)
  pending.finish('old')
  panel.pending.finish('创作中心')
  assert.deepEqual(await second,{answers:[{id:'target',selected:[],custom:'创作中心'}]})
  const abort = new AbortController()
  const third = ask({...request,signal:abort.signal},next)
  abort.abort()
  await assert.rejects(third,{name:'AbortError'})
  assert.equal(panel.pending,undefined)
  step(2)
  assert.equal(await ask(request,next),'DSH')
})

test('app access requires an explicit supported decision and respects cancellation', async () => {
  const events = {}, writes = []
  const agent = {id:'one'}
  const panel = {expanded:true, turn:{agent},socket:{writable:true,write:line => writes.push(JSON.parse(line))}}
  installQuestions({on:(name,fn) => {events[name]=fn}}, () => panel)
  const intent = {kind:'approval',approve:'Allow for this session',reject:'Deny',subject:{name:'Calculator'}}
  const q = {id:'cua-app-access',intent,options:[intent.approve,intent.reject,'Always allow'].map(label => ({label}))}
  const ask = (signal,question=q) => events['user-questions/request']({agent,questions:[question],signal},() => 'DSH')
  for (const [choice,label] of [['deny',intent.reject],['session',intent.approve]]) {
    const response = ask()
    assert.equal(writes.at(-1).appName,'Calculator')
    const {id,finish} = panel.pending
    finish(choice)
    assert.deepEqual(await response,{answers:[{id:q.id,selected:[label]}]})
    assert.deepEqual(writes.at(-1),{dismissApproval:id})
  }
  const input = {id:'cua-system-input',question:'Allow the agent to directly control your keyboard and mouse?',
    options:q.options.slice(0,2),intent:{kind:'approval',approve:intent.approve,reject:intent.reject}}
  for (const choice of ['session','deny','always']) {
    const result = ask(undefined,input)
    assert.deepEqual(writes.at(-1),{approvalId:panel.pending.id,systemInput:true})
    panel.pending.finish(choice)
    assert.deepEqual(await result,choice === 'always' ? 'DSH' : {answers:[
      {id:input.id,selected:[choice === 'deny' ? intent.reject : intent.approve]}]})
  }
  assert.equal(await ask(undefined,{...input,question:'Other permission'}),'DSH')
  const persistent = {...q,intent:{...intent,remember:{approve:'Always allow',reject:'Always deny'}}}
  for (const question of [q,{...persistent,options:q.options.slice(0,2)}]) {
    const unavailable = ask(undefined,question)
    assert.equal(writes.at(-1).canRemember,false)
    panel.pending.finish('always')
    assert.equal(await unavailable,'DSH')
  }
  const remembered = ask(undefined,persistent)
  assert.equal(writes.at(-1).canRemember,true)
  panel.pending.finish('always')
  assert.deepEqual(await remembered,{answers:[{id:q.id,selected:['Always allow']}]})
  const collapsed = ask()
  panel.pending.finish()
  assert.equal(await collapsed,'DSH')
  const controller = new AbortController()
  const timed = ask(controller.signal)
  const stale = panel.pending
  controller.abort()
  await assert.rejects(timed,{name:'AbortError'})
  stale.finish('session')
  assert.equal(panel.pending,undefined)
  assert.equal(await ask(undefined,{...q,id:'cua-system-input'}),'DSH')
  assert.equal(await ask(undefined,{...q,options:[]}), 'DSH')
})

test('Skydive omits only the skill catalog and declines redundant verification prompts', async () => {
  const events = {}, agent = {id:'sky'}
  const panel = {armed:'核实', verify:true, sessionId:agent.id}
  installQuestions({on:(name,fn) => { events[name] = fn }}, () => panel)
  const user = {content:[{type:'text',text:'核实'}]}
  const skill = {source:{kind:'skill-catalog',form:'invocation'}}
  const decision = {startsRequestSeries:true, messages:[user,skill,{source:{kind:'skill-catalog',form:'catalog'}}]}
  const step = other => events['agent/pre-step']({agent:other,turn:1,messages:[user]},()=>decision)
  assert.deepEqual(await step(agent), {...decision,messages:[user,skill]})
  assert.equal(await step({id:'other'}),decision)
  const check = name => events['tools/pre-execute']({agent,name},()=>true)
  assert.equal((await check('ask_user_question')).kind,'deny')
  assert.equal(await check('cua_run_code'),true)
  events['agent/status']({agent,status:'idle'})
  assert.equal(await check('ask_user_question'),true)
})

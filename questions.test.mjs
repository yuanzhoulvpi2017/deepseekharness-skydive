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

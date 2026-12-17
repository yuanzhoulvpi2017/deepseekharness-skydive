import { randomUUID } from 'node:crypto'

// Only present known CUA app decisions explicitly offered by the host.
function applicationName(q) {
  const name = q.intent?.subject?.name
  if (q.id !== 'cua-app-access' || q.intent?.kind !== 'approval' || q.multiSelect ||
      q.intent.approve !== 'Allow for this session' || q.intent.reject !== 'Deny' ||
      typeof name !== 'string' || !name.trim() || name.length > 48 || /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(name) ||
      ![q.intent.approve,q.intent.reject].every(label => q.options?.some(o => o.label === label))) return
  return name
}

function isSystemInput(q) {
  return q.id === 'cua-system-input' && q.intent?.kind === 'approval' &&
    q.question === 'Allow the agent to directly control your keyboard and mouse?' &&
    !q.multiSelect && !q.intent.remember && !q.intent.subject &&
    q.intent.approve === 'Allow for this session' && q.intent.reject === 'Deny' &&
    q.options?.length === 2 && [q.intent.approve,q.intent.reject].every(label =>
      q.options.some(o => o.label === label))
}

function requestAccess(panel, prompt, signal) {
  const id = randomUUID()
  return new Promise(resolve => {
    const abort = () => finish()
    function finish(choice) {
      if (panel.pending?.id !== id) return
      panel.pending = undefined
      signal?.removeEventListener('abort',abort)
      if (panel.socket.writable) panel.socket.write(JSON.stringify({dismissApproval:id}) + '\n')
      resolve(choice)
    }
    panel.pending = {id, approval:true, finish}
    signal?.addEventListener('abort',abort,{once:true})
    panel.socket.write(JSON.stringify({approvalId:id, ...prompt}) + '\n')
  })
}

// Match a prompt claimed by this session in this turn, never a shared global preference.
export function installQuestions(ctx, current) {
  ctx.on('agent/pre-step', async ({agent, turn, messages}, next) => {
    const panel = current()
    if (panel?.armed && agent.id === panel.sessionId &&
        messages.some(m => Array.isArray(m.content) && m.content.some(b => b.type === 'text' && b.text === panel.armed))) {
      panel.turn = {agent, turn, verify:panel.verify}
      panel.armed = undefined
    } else if (panel?.turn?.agent === agent && panel.turn.turn !== turn) {
      panel.turn = undefined
    }
    const decision = await next()
    // DSH publishes the skill directory separately from the skill loader.
    // Preserve direct invocations, other reminders and all host decision fields.
    if (panel?.turn?.agent !== agent || panel.turn.turn !== turn || !decision?.messages) return decision
    return {...decision, messages:decision.messages.filter(m =>
      m.source?.kind !== 'skill-catalog' || m.source.form !== 'catalog')}
  }, {prepend:true})
  // Return a tool error to the model, never a fabricated user answer. Host
  // permission and application approvals use a separate question pathway.
  ctx.on('tools/pre-execute', async (exec, next) => {
    const turn = current()?.turn
    if (!turn?.verify || exec.agent !== turn.agent || exec.name !== 'ask_user_question') return next()
    return {kind:'deny',reason:'这是事实核实请求。请依据已有结果或允许读取的页面直接回答，区分当前与上次所见。证据不足就说明不确定，不要重复调用提问工具，不要代替用户决定或执行变更。'}
  }, {prepend:true})
  ctx.on('agent/status', ({agent, status}) => {
    const panel = current()
    if (status === 'idle' && panel?.turn?.agent === agent) {
      panel.turn = undefined
      panel.pending?.finish()
    }
  })
  ctx.on('user-questions/request', async ({agent, questions, signal, wait}, next) => {
    const panel = current()
    if (!agent || panel?.turn?.agent !== agent || !panel.expanded || panel.pending ||
        !panel.socket?.writable || questions.length !== 1 || signal?.aborted) return next()
    const [q] = questions
    const appName = applicationName(q)
    const systemInput = isSystemInput(q)
    if (appName || systemInput) {
      const canRemember = !systemInput && q.intent.remember?.approve === 'Always allow' &&
        q.options.some(o => o.label === q.intent.remember.approve)
      const choice = await requestAccess(panel, systemInput ? {systemInput:true} : {appName, canRemember}, signal)
      signal?.throwIfAborted()
      let label
      if (choice === 'session') label = q.intent.approve
      else if (choice === 'deny') label = q.intent.reject
      else if (choice === 'always' && canRemember) label = q.intent.remember.approve
      else return next()
      return {answers:[{id:q.id, selected:[label]}]}
    }
    // Other approvals stay with the host.
    if (q.intent?.kind === 'approval') {
      const id = randomUUID()
      panel.socket.write(JSON.stringify({approvalId:id}) + '\n')
      try { return await next() }
      finally {
        if (panel.socket.writable) panel.socket.write(JSON.stringify({dismissApproval:id}) + '\n')
      }
    }
    if (wait?.timed || q.intent || q.multiSelect) return next()
    const choices = q.options ?? []
    if (choices.length > 5 || choices.some(o => !o.label || o.label.length > 32 || /[\r\n]/.test(o.label))) return next()
    const text = [q.header, q.question, q.detail].filter(Boolean).join(' · ')
    if (!text || text.length > 110 || /[\r\n]/.test(text)) return next()
    const id = randomUUID()
    const custom = await new Promise(resolve => {
      const abort = () => finish()
      const timer = setTimeout(abort, 90000)
      function finish(value) {
        if (panel.pending?.id !== id) return
        panel.pending = undefined
        clearTimeout(timer)
        signal?.removeEventListener('abort', abort)
        if (panel.socket.writable) panel.socket.write(JSON.stringify({dismissQuestion:id, answered:!!value}) + '\n')
        resolve(value)
      }
      panel.pending = {id, finish, choose(index) {
        if (Number.isInteger(index) && choices[index]) finish({label:choices[index].label})
      }}
      signal?.addEventListener('abort', abort, {once:true})
      panel.socket.write(JSON.stringify({questionId:id, question:text, choices:choices.map(({label,description}) => ({label,description}))}) + '\n')
    })
    signal?.throwIfAborted()
    if (!custom) return next()
    if (custom.label) return {answers:[{id:q.id, selected:[custom.label]}]}
    return {answers:[{id:q.id, selected:[], custom}]}
  }, {prepend:true})
}

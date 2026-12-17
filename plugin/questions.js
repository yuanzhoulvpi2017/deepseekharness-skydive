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

function requestAccess(panel, appName, canRemember, signal) {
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
    panel.socket.write(JSON.stringify({approvalId:id, appName, canRemember}) + '\n')
  })
}

// Match a prompt claimed by this session in this turn, never a shared global preference.
export function installQuestions(ctx, current) {
  ctx.on('agent/pre-step', ({agent, turn, messages}, next) => {
    const panel = current()
    if (panel?.armed && agent.id === panel.sessionId &&
        messages.some(m => Array.isArray(m.content) && m.content.some(b => b.type === 'text' && b.text === panel.armed))) {
      panel.turn = {agent, turn}
      panel.armed = undefined
    } else if (panel?.turn?.agent === agent && panel.turn.turn !== turn) {
      panel.turn = undefined
    }
    return next()
  })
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
    if (appName) {
      const canRemember = q.intent.remember?.approve === 'Always allow' &&
        q.options.some(o => o.label === q.intent.remember.approve)
      const choice = await requestAccess(panel, appName, canRemember, signal)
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
    const choices = q.options?.map(o => o.description ? o.label + '（' + o.description + '）' : o.label)
    const text = [q.header, q.question, q.detail, choices?.join(' / ')].filter(Boolean).join(' · ')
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
      panel.pending = {id, finish}
      signal?.addEventListener('abort', abort, {once:true})
      panel.socket.write(JSON.stringify({questionId:id, question:text}) + '\n')
    })
    signal?.throwIfAborted()
    if (!custom) return next()
    return {answers:[{id:q.id, selected:[], custom}]}
  }, {prepend:true})
}

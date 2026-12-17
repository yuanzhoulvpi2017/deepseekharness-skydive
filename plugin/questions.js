import { randomUUID } from 'node:crypto'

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
        !panel.socket?.writable || questions.length !== 1 || wait?.timed || signal?.aborted) return next()
    const [q] = questions
    if (q.intent || q.multiSelect) return next()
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

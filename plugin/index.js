import { installAgent } from './agent.js'
import { installQuestions } from './questions.js'
import {guide, installVision} from './vision.js'
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import { fileURLToPath } from 'node:url'
import { createServer } from 'node:net'
import { chmodSync, mkdtempSync, rmdir } from 'node:fs'

export const inject = ['sessionController', 'agentDefaultModel', 'connection', 'webServer', 'llm', 'attachments']
const appPath = fileURLToPath(new URL('./dsh-skydive.app', import.meta.url))
const executable = fileURLToPath(new URL('./dsh-skydive.app/Contents/MacOS/dsh-skydive', import.meta.url))
const success = value => ({ ok: true, value })
const failure = message => ({ ok: false, error: { code: 'skydive/unavailable', message, details: {} } })

export function apply(ctx) {
  installVision(ctx)
  let active
  const agent = installAgent(ctx, () => active)
  installQuestions(ctx, () => active)
  function close(panel, message) {
    if (active !== panel) return
    active = undefined
    panel.pending?.finish()
    panel.guide?.abort()
    panel.admission?.abort()
    clearTimeout(panel.lease)
    panel.resolve?.(failure(message))
    panel.socket?.end()
    panel.server.close(() => rmdir(panel.directory, () => {}))
  }

  function start(token) {
    if (process.platform !== 'darwin' || process.arch !== 'arm64') throw Error('悬浮窗需要 Apple 芯片的 Mac')
    // Package managers can strip the executable bit when unpacking a tarball.
    chmodSync(executable, 0o755)
    const directory = mkdtempSync('/private/tmp/skydive-')
    const path = directory + '/socket'
    const server = createServer()
    const panel = { token, server, directory, queue: [] }
    panel.notify = event => {
      if (panel.resolve) panel.resolve(success(event))
      else if (event.action === 'meter' && panel.queue.at(-1)?.action === 'meter')
        panel.queue[panel.queue.length-1] = event
      else panel.queue.push(event)
    }
    active = panel
    server.on('error', error => close(panel, error.message))
    server.listen(path, () => {
      if (active !== panel) return
      // macOS must associate speech and microphone requests with dsh-skydive.app.
      const child = spawn('/usr/bin/open', ['-n', '-W', appPath, '--args', '--skydive-channel', path], {stdio:'ignore'})
      child.once('error', error => close(panel, error.message))
      child.once('exit', code => close(panel, code === 0 && panel.socket ? '悬浮窗已关闭' : '悬浮窗启动失败或已意外退出'))
    })
    server.on('connection', socket => {
      if (active !== panel || panel.socket) return socket.destroy()
      panel.socket = socket
      socket.on('error', () => close(panel, '悬浮窗连接已断开'))
      socket.on('close', () => close(panel, '悬浮窗已关闭'))
      createInterface({input:socket}).on('line', receive)
    })
    function receive(line) {
      try {
        const event = JSON.parse(line)
        if (active !== panel) return
        if (event.action === 'ready') {
          agent.publish()
          event.running = agent.running
        }
        if (['newSession','ask','stop','execute','observe','steer'].includes(event.action)) {
          agent.dispatch(panel,event).catch(error => ({ok:false,message:error.message || '提交失败'}))
            .then(reply => {
              if (active === panel && panel.socket.writable) panel.socket.write(JSON.stringify(reply) + '\n')
            })
          return
        }
        if (event.action === 'expanded') panel.expanded = true
        if (event.action === 'compact') {
          panel.expanded = false
          panel.pending?.finish()
        }
        if (event.action === 'appDecision') {
          const pending = panel.pending
          if (panel.expanded && pending?.approval && pending.id === event.approvalId &&
              ['session','deny','always'].includes(event.choice)) pending.finish(event.choice)
          return
        }
        if (event.action === 'choose') {
          if (panel.expanded && panel.pending?.id === event.questionId && typeof event.index === 'string' && /^\d$/.test(event.index))
            panel.pending?.choose?.(Number(event.index))
          return
        }
        if (event.action === 'answer') {
          if (panel.pending && !panel.pending.approval && panel.pending.id === event.questionId &&
              typeof event.text === 'string' && event.text.length <= 4000 && event.text.trim()) {
            panel.pending.finish(event.text.trim())
          }
          return
        }
        if (event.action === 'guide' || event.action === 'cancelGuide') {
          panel.guide?.abort()
          if (event.action === 'cancelGuide') return
          const controller = new AbortController()
          panel.guide = controller
          const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(20000)])
          guide(ctx, event, signal).catch(error => ({hint:error.message, failed:true})).then(reply => {
            if (controller.signal.aborted || active !== panel) return
            panel.socket.write(JSON.stringify({...reply, guideId:event.guideId}) + '\n')
          })
          return
        }
        panel.notify(event)
      } catch { close(panel, '悬浮窗返回格式错误') }
    }
    return panel
  }

  ctx.effect(() => () => { if (active) close(active, '插件已停用') })
  ctx.connection.rpc.handle('/dsh-skydive', async (method, body, signal, peer) => {
    if (peer?.principal?.kind !== 'owner' || typeof body?.token !== 'string' || body.token.length < 24) {
      return failure('需要 DSH 所有者权限')
    }
    if (method === 'open') {
      if (active) return failure('另一个会话已打开悬浮窗，请先关闭')
      try { start(body.token) } catch (error) { return failure(error.message) }
    }
    const panel = active
    if (!panel || panel.token !== body.token) return failure('悬浮窗已断开')
    if (method === 'close') {
      close(panel, '悬浮窗已关闭')
      return success({})
    }
    // Only the plugin-level owner connection renews this, never a chat component.
    clearTimeout(panel.lease)
    panel.lease = setTimeout(() => close(panel,'所有者连接超时'), 120000)
    if (method === 'expand') {
      panel.socket?.write(JSON.stringify({expand:true}) + '\n')
      return success({})
    }
    if (method !== 'open' && method !== 'next') return failure('未知请求')
    if (panel.queue.length) return success(panel.queue.shift())
    if (panel.resolve) return failure('已有请求正在等待')
    return new Promise(resolve => {
      const finish = result => {
        clearTimeout(timer)
        signal.removeEventListener('abort', abort)
        panel.resolve = undefined
        resolve(result)
      }
      const abort = () => finish(failure('已取消等待'))
      const timer = setTimeout(() => finish(success({ action: 'idle' })), 4000)
      panel.resolve = finish
      signal.addEventListener('abort', abort, { once: true })
      if (signal.aborted) abort()
    })
  })
}

import {guide, installVision} from './vision.js'
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import { fileURLToPath } from 'node:url'
import { chmodSync } from 'node:fs'

export const inject = ['connection', 'webServer', 'llm', 'attachments']
const executable = fileURLToPath(new URL('./Pilot.app/Contents/MacOS/Pilot', import.meta.url))
const success = value => ({ ok: true, value })
const failure = message => ({ ok: false, error: { code: 'pilot/unavailable', message, details: {} } })

export function apply(ctx) {
  installVision(ctx)
  let active
  function close(panel, message) {
    if (active !== panel) return
    active = undefined
    panel.guide?.abort()
    clearTimeout(panel.lease)
    panel.resolve?.(failure(message))
    panel.child.stdin.end()
    const timer = setTimeout(() => panel.child.kill(), 1500)
    timer.unref()
  }

  function start(token) {
    if (process.platform !== 'darwin' || process.arch !== 'arm64') throw Error('悬浮窗需要 Apple 芯片的 Mac')
    // Package managers can strip the executable bit when unpacking a tarball.
    chmodSync(executable, 0o755)
    const child = spawn(executable, [], { stdio: ['pipe', 'pipe', 'ignore'], env: {
      HOME: process.env.HOME, TMPDIR: process.env.TMPDIR, PATH: '/usr/bin:/bin',
    } })
    const panel = { token, child, queue: [] }
    active = panel
    const exited = code => close(panel, code === 0 ? '悬浮窗已关闭' : '悬浮窗启动失败或已意外退出')
    child.once('exit', exited)
    child.on('error', exited)
    child.stdin.on('error', exited)
    createInterface({ input: child.stdout }).on('line', line => {
      try {
        const event = JSON.parse(line)
        if (active !== panel) return
        if (event.action === 'guide' || event.action === 'cancelGuide') {
          panel.guide?.abort()
          if (event.action === 'cancelGuide') return
          const controller = new AbortController()
          panel.guide = controller
          const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(20000)])
          guide(ctx, event, signal).catch(error => ({hint:error.message, failed:true})).then(reply => {
            if (controller.signal.aborted || active !== panel) return
            child.stdin.write(JSON.stringify({...reply, guideId:event.guideId}) + '\n')
          })
          return
        }
        if (panel.resolve) panel.resolve(success(event))
        else panel.queue.push(event)
      } catch { close(panel, '悬浮窗返回格式错误') }
    })
    return panel
  }

  ctx.effect(() => () => { if (active) close(active, '插件已停用') })
  ctx.connection.rpc.handle('/dsh-pilot', async (method, body, signal, peer) => {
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
    clearTimeout(panel.lease)
    panel.lease = setTimeout(() => close(panel, '会话连接超时'), 30000)
    if (method === 'update') {
      panel.child.stdin.write(JSON.stringify(body.state) + '\n')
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

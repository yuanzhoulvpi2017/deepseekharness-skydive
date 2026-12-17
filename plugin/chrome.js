import {spawn} from 'node:child_process'
import {mkdtemp, rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {once} from 'node:events'
import {setTimeout as delay} from 'node:timers/promises'

// Private Chrome pipe, no listening port, no user profile. Only the startup
// handshake sees an opaque target id. No page evaluation or document queries.
export async function openChrome(url, signal) {
  const folder = await mkdtemp(join(tmpdir(), 'skydive-chrome-'))
  const child = spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', [
    '--user-data-dir=' + folder, '--no-first-run', '--no-default-browser-check',
    '--disable-background-networking', '--disable-extensions', '--window-size=960,640',
    '--remote-debugging-pipe', '--force-device-scale-factor=1', 'about:blank',
  ], {stdio:['ignore','ignore','ignore','pipe','pipe']})
  const pending = new Map()
  let id = 0
  let buffer = ''
  let sessionId
  let closed = false
  const finished = once(child, 'exit').catch(() => {})
  function fail() {
    closed = true
    for (const request of pending.values()) request.reject(Error('Chrome 窗口已关闭'))
    pending.clear()
  }
  child.on('error', fail)
  child.on('exit', fail)
  child.stdio[3].on('error', fail)
  child.stdio[4].setEncoding('utf8').on('data', data => {
    const frames = (buffer + data).split('\0')
    buffer = frames.pop()
    for (const frame of frames) {
      const response = JSON.parse(frame)
      const request = pending.get(response.id)
      if (!request) continue
      pending.delete(response.id)
      if (response.error) request.reject(Error(response.error.message))
      else request.resolve(response.result)
    }
  })
  function send(method, params = {}) {
    if (closed) throw Error('Chrome 不可用')
    return new Promise((resolve, reject) => {
      const key = ++id
      const timer = setTimeout(() => {
        pending.delete(key)
        reject(Error('Chrome 响应超时'))
      }, 6000)
      pending.set(key, {
        resolve(value) { clearTimeout(timer); resolve(value) },
        reject(error) { clearTimeout(timer); reject(error) },
      })
      child.stdio[3].write(JSON.stringify({id:key, method, params, sessionId}) + '\0')
    })
  }
  async function close() {
    signal.removeEventListener('abort', close)
    if (!closed) child.kill()
    fail()
    await finished
    await rm(folder, {recursive:true, force:true, maxRetries:4}).catch(() => {})
  }
  signal.addEventListener('abort', close, {once:true})
  try {
    signal.throwIfAborted()
    for (let n = 0; n < 35; n++) {
      const {targetInfos} = await send('Target.getTargets')
      const page = targetInfos.find(item => item.type === 'page')
      if (page) {
        const connection = await send('Target.attachToTarget', {targetId:page.targetId, flatten:true})
        sessionId = connection.sessionId
        break
      }
      await delay(150, undefined, {signal})
    }
    if (!sessionId) throw Error('没有找到 Chrome 窗口')
    await send('Page.navigate', {url})
    await delay(900, undefined, {signal})
  } catch (error) {
    await close()
    throw error
  }

  return {
    close,
    async capture() {
      const {data} = await send('Page.captureScreenshot', {format:'jpeg', quality:85})
      return Buffer.from(data, 'base64')
    },
    async act(action) {
      signal.throwIfAborted()
      switch (action.kind) {
        case 'WAIT': return
        case 'SPACE':
        case 'ENTER': {
          const space = action.kind === 'SPACE'
          const key = {key:space ? ' ' : 'Enter', code:space ? 'Space' : 'Enter',
            windowsVirtualKeyCode:space ? 32 : 13, nativeVirtualKeyCode:space ? 49 : 36}
          await send('Input.dispatchKeyEvent', {...key, type:'keyDown'})
          await delay(90, undefined, {signal})
          return send('Input.dispatchKeyEvent', {...key, type:'keyUp'})
        }
        case 'CLICK': {
          const point = {x:action.x, y:action.y, button:'left', clickCount:1}
          await send('Input.dispatchMouseEvent', {...point, type:'mousePressed'})
          return send('Input.dispatchMouseEvent', {...point, type:'mouseReleased'})
        }
        case 'SCROLL':
          return send('Input.dispatchMouseEvent', {type:'mouseWheel', x:200, y:200, deltaX:0, deltaY:action.y})
        case 'TYPE': return send('Input.insertText', {text:action.text})
        default: throw Error('动作未授权')
      }
    },
  }
}

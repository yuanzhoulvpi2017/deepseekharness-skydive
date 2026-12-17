import { randomUUID } from 'node:crypto'
import { mkdirSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

const quiet = '结合授权窗口的可见文字和最新纠正判断语音误识别。可逆导航先尝试。优先用控件操作和应用内输入，避免移动系统鼠标或接管键盘。系统输入被拒绝或超时后改用非系统操作，不重复申请。查询、核实或比较时先用上下文和已授权页面找答案，多个结果可分别列出，不要把核实请求变成选择题。只有必须用户决定时才提问，给出简短可点选的选项。提交、发布、发送、付款、删除或改权限前需明确确认，孤立的“提交”不算授权。'
const prompts = {
  execute: quiet + '普通问题直接回答。需要操作桌面时，请用 DSH 内置 Computer Use（cua）操作用户授权的应用。先观察目标窗口，在同一次工具调用中完成相关的可逆步骤并核对结果。优先使用现有窗口和已知控件，避免反复列窗口、读相同状态或截图。连续两次没有进展就换策略，仍受阻则说明原因并询问用户。用户要看屏幕或操作指定应用时，不擅自改用后台检索、终端或文件搜索。工具不可用时说明原因并暂停。任务：',
  guide: '请用 DSH Computer Use 只读观察用户授权的目标窗口，指出具体控件和下一步操作。禁止点击、输入或修改。无法观察时说明原因。问题：',
  ask: '只根据对话和已有知识回答。不要调用工具、查看屏幕或操作电脑。信息不足时说明已知和未知，避免重复追问。提问：',
  steer: quiet + '请调整当前桌面任务，优先按以下新指令继续：',
}

// Keep using the dedicated session until an explicit reset. Never fall back to the foreground chat.
export function installAgent(ctx, current) {
  let sessionId, creating, running = false, answer = '', error = '', timer, stepText = false
  const actions = new Map(Object.entries({
    launchApp:'打开应用', activate:'切换应用', listWindows:'查找窗口', getState:'读取界面',
    screenshot:'查看画面', click:'点击控件', invoke:'操作控件', performAction:'操作控件',
    drag:'拖动', scroll:'滚动', pressKey:'按键', paste:'粘贴', setValue:'填写内容',
    typeText:'输入文字', listActions:'查找控件', getApp:'连接应用', findApps:'查找应用',
  }))
  ctx.on('cua/operation-submit', event => {
    if (!running || !sessionId || event.sessionId !== sessionId) return
    const socket = current()?.socket
    const action = actions.get(event.method)
    if (!action || !socket?.writable) return
    // Never forward tool arguments, keystrokes, window titles or screen contents.
    const app = typeof event.target?.appName === 'string'
      ? event.target.appName.replace(/[\p{Cc}\p{Cf}]/gu, '').slice(0,40) : ''
    socket.write(JSON.stringify({operation:app ? app + ' · ' + action : action}) + '\n')
  })
  let turnMode = 'execute'
  const controller = ctx.sessionController
  function publish() {
    clearTimeout(timer)
    timer = undefined
    const panel = current()
    if (!panel?.socket?.writable) return
    panel.sessionId = sessionId
    panel.socket.write(JSON.stringify({running, reply:error || answer}) + '\n')
  }
  let releaseTools
  function restoreTools() {
    const dispose = releaseTools
    releaseTools = undefined
    dispose?.()
  }
  function limitTools(agent, action, verify) {
    restoreTools()
    const tools = agent.ctx.tools
    // CUA is registered directly on this agent. DSH masks inherited tools only.
    const names = action === 'execute' ? ['web_search', 'web_fetch'] : []
    if (action === 'execute' && !verify) names.push('ask_user_question')
    const available = new Set(tools.getAll(agent).map(tool => tool.name))
    releaseTools = tools.restrict({allow:names.filter(name => available.has(name))})
    if (action === 'ask') {
      const unmask = releaseTools
      const unguard = tools.guard(() => '只问答模式不使用工具，请直接回答。')
      releaseTools = () => { unguard(); unmask() }
    }
  }
  ctx.effect(() => () => { clearTimeout(timer); restoreTools() })
  ctx.on('agent/status', ({agent, status}) => {
    if (!sessionId || agent.id !== sessionId) return
    if (status === 'idle') restoreTools()
    running = status === 'running'
    if (running) { answer = ''; error = '' }
    publish()
    current()?.notify({action:'status', running})
  })
  ctx.on('agent/error', event => {
    if (!sessionId || event.agent.id !== sessionId) return
    error = '执行出错 · ' + (event.error?.message || '请查看 DSH 会话').slice(0,300)
    publish()
  })
  ctx.on('agent/assistant-stream', ({agent, frame}) => {
    if (!sessionId || agent.id !== sessionId) return
    if (frame.type === 'start') stepText = false
    if (frame.type === 'end') return publish()
    const chunk = frame.chunk
    if (chunk?.type !== 'text-delta' || !chunk.text) return
    answer = (answer + (!stepText && answer ? '\n' : '') + chunk.text).slice(-12000)
    stepText = true
    timer ??= setTimeout(publish, 70)
  })
  async function create() {
    const cwd = join(process.env.DSH_HOME || join(homedir(), '.dsh'), 'skydive-workspace')
    mkdirSync(cwd, {recursive:true, mode:0o700})
    const created = await controller.create({cwd})
    sessionId = created.sessionId
    await controller.rename({sessionId, title:'Skydive · 桌面助手'}).catch(() => {})
    return sessionId
  }
  // controller.selectModel also saves the global default. Only change this agent.
  async function disableThinking(signal) {
    const resolved = await controller.resolveAgent(sessionId)
    if (resolved.error) throw resolved.error
    const {agent} = resolved
    const currentModel = agent.model.current()
    if (currentModel?.reasoningEffort === 'off') return agent
    const {provider, model} = currentModel ?? ctx.agentDefaultModel.currentSelection()
    const selection = {provider, model, reasoningEffort:'off'}
    await ctx.llm.resolveCallConfig(selection)
    signal.throwIfAborted()
    if (agent.status !== 'running') agent.model.select(selection)
    return agent
  }
  async function dispatch(panel, {action, text}) {
    if (action === 'stop') {
      panel.admission?.abort()
      if (sessionId && running) await controller.cancel({sessionId})
      return {ok:true, message:'已请求停止本轮'}
    }
    if (action === 'newSession') {
      if (running || creating || panel.admission || panel.pending || panel !== current())
        throw Error('请先结束当前任务')
      sessionId = panel.sessionId = panel.armed = panel.turn = undefined
      answer = error = ''
      stepText = false
      publish()
      return {ok:true, message:'已切换到新会话 · 发送后创建'}
    }
    if (!['execute','ask','observe','steer'].includes(action) || typeof text !== 'string' || !text.trim() || text.length > 8000)
      throw Error('指令无效')
    if (panel.admission) throw Error('上一条指令正在提交')
    const admission = new AbortController()
    panel.admission = admission
    try {
      if (!sessionId) await (creating ??= create().finally(() => { creating = undefined }))
      const agent = !running && action !== 'steer' ? await disableThinking(admission.signal) : undefined
      admission.signal.throwIfAborted()
      if (panel !== current()) throw Error('浮窗已断开')
      if ((action === 'steer') !== running) throw Error('任务状态已变化，请重新确认')
      panel.sessionId = sessionId
      if (action !== 'steer') turnMode = action === 'observe' ? 'guide' : action
      const prefix = action === 'steer' && turnMode === 'execute' ? prompts.steer : prompts[turnMode]
      panel.verify = /到底是|究竟是|核实|核对|查证|确认一下|看一下.{0,32}还是|现在显示|当前显示|刚才显示/.test(text) &&
        !/发送|提交|删除|付款|支付|下单|购买|预订|预约|改成|修改|转账|发布|授权|权限|选择|问我|让我选/.test(text)
      if (agent) limitTools(agent, action, panel.verify)
      const verify = panel.verify ? '本次只核实事实。先说明上次看到的结果；如需核实当前页面且模式允许，读取已授权窗口的标题、选中标签和正文。不要切换到候选项再当作证据。无法确定就说明依据和局限，不调用 ask_user_question。' : ''
      panel.armed = '除非用户明确要求其他语言，所有回复（包括报错和工具失败说明）都用简体中文。以下模式仅适用于本轮任务及其补充指令。' + verify + prefix + text
      await controller.prompt({sessionId, requestId:randomUUID(), mode: action === 'steer' ? 'steer' : 'queue',
        content:[{type:'text', text:panel.armed}]}, admission.signal)
      return {ok:true, clear:true, running, message:'已提交至独立会话'}
    } catch (e) {
      if (!running) restoreTools()
      panel.armed = undefined
      throw e
    } finally {
      panel.admission = undefined
    }
  }
  return {dispatch,publish, get running() { return running }}
}

window.__ModuleLoader__.load({
  id: '@yuanzhoulvpi2017/dsh-pilot',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const prompts = {
      execute: '请用 DSH 内置 Computer Use（cua）操作用户授权的应用。先观察目标窗口，分步执行并核对结果。工具不可用时说明原因并暂停。发送、付款或删除前先征求确认。任务：',
      guide: '请用 DSH Computer Use 只读观察用户授权的目标窗口，指出具体控件和下一步操作。禁止点击、输入或修改。无法观察时说明原因。问题：',
      steer: '请调整当前桌面任务，优先按以下新指令继续：',
    }
    const style = {
      display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: 6,
      fontSize: 12, padding: '5px 8px', lineHeight: 1.5,
    }
    function button(label, onClick, disabled = false, color) {
      return h('button', {
        type: 'button', onClick, disabled,
        style: {
          border: 'none', borderRadius: 8, padding: '5px 10px', font: 'inherit',
          background: color || 'color-mix(in srgb, currentColor 7%, transparent)',
          color: color ? 'white' : 'inherit', opacity: disabled ? 0.48 : 1,
          cursor: disabled ? 'default' : 'pointer',
        },
      }, label)
    }
    return {
      inject: ['slots', 'locale', 'sessions', 'connection'],
      apply(ctx) {
        const locale = 'dshPilot'
        ctx.effect(() => ctx.locale.register(locale, { zh: { title: '桌面助手' }, en: { title: 'Desktop assistant' } }))
        function usePanel(sessionId, running, tell) {
          const [open, setOpen] = React.useState(false)
          const current = React.useRef(null)
          const busy = React.useRef(running)
          const rpc = ctx.connection.rpc
          async function call(panel, method, state) {
            const signal = method === 'close' ? new AbortController().signal : panel.abort.signal
            const result = await rpc.call('/dsh-pilot', method, { token: panel.token, state }, signal)
            if (!result.ok) throw Error(result.error.message)
            return result.value
          }
          function disconnect(panel) {
            if (!panel || current.current !== panel) return
            current.current = null
            panel.abort.abort()
            call(panel, 'close').catch(() => {})
          }
          React.useEffect(() => () => disconnect(current.current), [])
          React.useEffect(() => {
            busy.current = running
            const panel = current.current
            if (panel?.ready) call(panel, 'update', {running}).catch(() => {})
          }, [running])
          async function handle(panel, event) {
            const {action, text} = event
            if (action === 'ready' || action === 'idle') {
              panel.ready = true
              return { running: busy.current }
            }
            if (action === 'stop') {
              await ctx.sessions.scope(sessionId).get('conversation').cancel()
              return { ok: true, message: '已请求停止本轮，队列保留' }
            }
            if (!['execute', 'observe', 'steer'].includes(action) || !text?.trim()) throw Error('指令无效')
            if ((action === 'steer') !== busy.current) throw Error('会话状态变化，请重新确认')
            const target = ctx.sessions.binding(sessionId)?.session
            if (!target) throw Error('会话已关闭')
            const prefix = action === 'observe' ? prompts.guide : prompts[action]
            const result = await target.prompt([{ type: 'text', text: prefix + text }],
              action === 'steer' ? 'steer' : 'queue', panel.abort.signal)
            if (!result.ok) throw Error(result.error.message)
            return { ok: true, clear: true, message: '已提交至 DSH' }
          }
          async function toggle() {
            if (current.current) {
              disconnect(current.current)
              setOpen(false)
              return
            }
            const panel = { token: crypto.randomUUID(), abort: new AbortController() }
            current.current = panel
            setOpen(true)
            tell('正在打开悬浮窗…')
            try {
              let event = await call(panel, 'open')
              while (current.current === panel) {
                if (event.action === 'ready') tell('悬浮窗已连接 · ' + event.shortcut)
                const state = await handle(panel, event).catch(error => ({ok: false, message: error.message}))
                if (current.current !== panel) break
                await call(panel, 'update', state)
                event = await call(panel, 'next')
              }
            } catch (error) {
              if (current.current === panel) tell(error.message || '悬浮窗已断开')
            } finally {
              if (current.current === panel) {
                disconnect(panel)
                setOpen(false)
              }
            }
          }
          return button(open ? '关闭悬浮窗' : '打开悬浮窗', () => { tell(''); toggle() })
        }
        function Vision({draft}) {
          const [game, setGame] = React.useState(true)
          const [url, setUrl] = React.useState('')
          const [provider, setProvider] = React.useState('deepseek-account')
          const [status, setStatus] = React.useState('')
          const [image, setImage] = React.useState('')
          const [active, setActive] = React.useState(false)
          const owner = React.useRef(null)
          function request(run, method, data = {}) {
            const signal = method === 'stop' ? new AbortController().signal : run.controller.signal
            return ctx.connection.rpc.call('/pilot-vision', method, {token:run.token, ...data}, signal)
              .then(result => {
                if (!result.ok) throw Error(result.error.message)
                return result.value
              })
          }
          function release() {
            const run = owner.current
            if (!run) return
            owner.current = null
            run.controller.abort()
            request(run, 'stop').catch(() => {})
          }
          React.useEffect(() => () => release(), [])
          async function start() {
            if (owner.current) return
            const run = {token:crypto.randomUUID(), controller:new AbortController()}
            owner.current = run
            setActive(true)
            setImage('')
            setStatus('正在打开独立 Chrome…')
            try {
              await request(run, 'start', {mode:game ? 'game' : 'browser', goal:game ? '' : draft, url, provider})
              while (owner.current === run) {
                const step = await request(run, 'step')
                if (owner.current !== run) break
                setImage('data:image/jpeg;base64,' + step.image)
                setStatus('第 ' + step.count + ' 步 · ' + step.action + ' · ' + step.ms + ' ms' +
                  (step.done ? ' · 已结束' : ''))
                if (step.done) break
              }
            } catch (error) {
              if (owner.current === run) setStatus(error.message)
            } finally {
              if (owner.current === run) {
                release()
                setActive(false)
              }
            }
          }
          function stop() {
            release()
            setActive(false)
            setStatus('已停止')
          }
          const valid = game || (url.startsWith('https://') && draft.trim())
          return h('section', {style:{...style, width:'100%', padding:0}},
            h('select', {disabled:active, value:game ? 'game' : 'web',
              onChange:e => setGame(e.target.value === 'game'), 'aria-label':'视觉任务'},
              h('option', {value:'game'}, 'Chrome 恐龙 · 目标超过 150 分'),
              h('option', {value:'web'}, '浏览器 · 使用下方文字任务')),
            h('select', {disabled:active, value:provider, onChange:e => setProvider(e.target.value),
              'aria-label':'模型来源'},
              h('option', {value:'deepseek-account'}, 'DeepSeek 账号'),
              h('option', {value:'deepseek-official'}, 'DeepSeek API Key')),
            !game && h('input', {value:url, disabled:active, placeholder:'https://', 'aria-label':'目标网页',
              onChange:e => setUrl(e.target.value), style:{width:190}}),
            active ? button('停止视觉任务', stop, false, '#b33b42') :
              button('启动纯视觉', start, !valid, '#3462c3'),
            h('small', {style:{width:'100%'}},
              '独立 Chrome 截图将存入 DSH 附件并发送给 DeepSeek Flash，每次最多 ' + (game ? 54 : 30) + ' 张。',
              game ? '仅允许空格、等待和结束。' : '允许点击、键入和滚动，请使用公开网页。'),
            image && h('img', {alt:'最近一次模型观察', src:image, style:{width:218, borderRadius:8}}),
            h('span', {role:'status'}, status))
        }
        function Pilot({ sessionId, input, inputActions, session }) {
          const [vision, setVision] = React.useState(false)
          const [expanded, expand] = React.useState(false)
          const [message, tell] = React.useState('')
          const [pending, setPending] = React.useState(false)
          const lock = React.useRef(false)
          const running = session.running
          const panelButton = usePanel(sessionId, running, tell)
          const enabled = !pending && input.phase === 'plain' && !!input.draft.trim()
          function settings(id) {
            const navigation = ctx.get('pluginNavigation')
            if (!navigation) return tell('请从插件管理页打开内置插件设置。')
            if (id === 'voice') navigation.openBundle('@deepseek-ai/dsh-experimental-voice-input-bundle')
            else navigation.openItem('ui-cua')
          }
          async function perform(action) {
            if (lock.current) return
            lock.current = true
            setPending(true)
            tell('')
            try {
              const conversation = ctx.sessions.scope(sessionId)?.get('conversation')
              if (!conversation) throw Error('会话已关闭，请重新打开。')
              if (action === 'stop') {
                await conversation.cancel()
                tell('已请求停止当前轮次，排队消息仍会保留。')
                return
              }
              if (!enabled || inputActions.captureInsertion().draftRev !== input.draftRev) {
                throw Error('输入已变化，请核对后重试。')
              }
              if (action === 'steer') {
                if (input.attachmentIds.length || input.occurrences.length) {
                  throw Error('补充指令仅支持纯文本，请使用 DSH 原生发送来提交附件或引用。')
                }
                const binding = ctx.sessions.binding(sessionId)
                if (!binding) throw Error('当前会话不可用。')
                const result = await binding.session.prompt([{ type: 'text', text: prompts.steer + input.draft }], 'steer')
                if (!result.ok) throw Error(result.error.message)
                if (inputActions.captureInsertion().draftRev === input.draftRev) inputActions.setDraft('')
                tell('已提交调整指令。')
                return
              }
              // Keep DSH's attachment handling, admission and draft recovery on normal sends.
              const previous = Object.values(prompts).find(prefix => input.draft.startsWith(prefix))
              const span = { start: 0, end: previous?.length || 0, draftRev: input.draftRev }
              if (!inputActions.insertText(prompts[action], span)) throw Error('无法编辑草稿，请稍后重试。')
              inputActions.submit()
            } catch (error) {
              tell(error.message || '操作失败，请检查会话状态。')
            } finally {
              lock.current = false
              setPending(false)
            }
          }
          return h('div', { 'data-pilot': '', style },
            button(expanded ? 'Pilot  −' : 'Pilot  ＋', () => expand(!expanded)),
            expanded && button(vision ? '返回普通模式' : '纯视觉模式', () => setVision(!vision), running),
            expanded && vision && h(Vision, {draft:input.draft}),
            expanded && !vision && h(React.Fragment, null,
              running ? button('补充指令', () => perform('steer'), !enabled, '#3462c3') :
                h(React.Fragment, null,
                  button('执行桌面任务', () => perform('execute'), !enabled, '#3462c3'),
                  button('仅指导', () => perform('guide'), !enabled)),
              panelButton,
              button('语音设置', () => settings('voice')),
              button('电脑控制设置', () => settings('computer'))),
            running && button('停止本轮', () => perform('stop'), pending, '#b33b42'),
            expanded && !vision && h('div', { style: { width: '100%', opacity: 0.76 } },
              '在下方输入或用麦克风转写，核对后点上方按钮。仅指导通过提示词约束操作。'),
            message && h('span', { role: 'status' }, message))
        }
        const name = 'conversation.input.dock'
        ctx.effect(() => ctx.slots.inject(name, () => ctx.slots.register({
          name, locale, id: 'dsh-pilot', order: 80,
        }, props => h(Pilot, { ...props, key: props.sessionId }))))
      },
    }
  },
})

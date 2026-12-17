window.__ModuleLoader__.load({
  id: '@yuanzhoulvpi2017/dsh-skydive',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const quiet = '结合授权窗口的可见文字和最新纠正判断语音误识别。可逆导航先尝试，确有歧义只问一个短问题。提交、发布、发送、付款、删除或改权限前需明确确认，孤立的“提交”不算授权。'
    const prompts = {
      execute: quiet + '请用 DSH 内置 Computer Use（cua）操作用户授权的应用。先观察目标窗口，分步执行并核对结果。工具不可用时说明原因并暂停。任务：',
      guide: '请用 DSH Computer Use 只读观察用户授权的目标窗口，指出具体控件和下一步操作。禁止点击、输入或修改。无法观察时说明原因。问题：',
      steer: quiet + '请调整当前桌面任务，优先按以下新指令继续：',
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
        const locale = 'dshSkydive'
        ctx.effect(() => ctx.locale.register(locale, { zh: { title: 'dsh-skydive' }, en: { title: 'dsh-skydive' } }))
        function usePanel(sessionId, running, tell) {
          const [open, setOpen] = React.useState(false)
          const current = React.useRef(null)
          const busy = React.useRef(running)
          const rpc = ctx.connection.rpc
          async function call(panel, method, state) {
            const signal = method === 'close' ? new AbortController().signal : panel.abort.signal
            const result = await rpc.call('/dsh-skydive', method, { token: panel.token, state }, signal)
            if (!result.ok) throw Error(result.error.message)
            return result.value
          }
          function disconnect(panel) {
            if (!panel || current.current !== panel) return
            current.current = null
            panel.abort.abort()
            call(panel, 'close').catch(() => {})
          }
          React.useEffect(() => {
            const timer = setTimeout(() => {
              if (!current.current && document.visibilityState === 'visible') toggle(true)
            }, 500)
            return () => { clearTimeout(timer); disconnect(current.current) }
          }, [])
          React.useEffect(() => {
            busy.current = running
            const panel = current.current
            if (panel?.ready) call(panel, 'update', {running}).catch(() => {})
          }, [running])
          async function handle(panel, event) {
            const {action, text} = event
            if (action === 'expanded' || action === 'compact') {
              panel.compact = action === 'compact'
              setOpen(!panel.compact)
              return {running: busy.current}
            }
            if (action === 'ready' || action === 'idle' || action === 'listening') {
              panel.ready = true
              return { running: busy.current, expand: action === 'ready' && !panel.compact }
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
            await call(panel, 'arm', {sessionId, text: prefix + text})
            const result = await target.prompt([{ type: 'text', text: prefix + text }],
              action === 'steer' ? 'steer' : 'queue', panel.abort.signal)
            if (!result.ok) throw Error(result.error.message)
            return { ok: true, clear: true, message: '已提交至 DSH' }
          }
          async function toggle(compact = false) {
            const existing = current.current
            if (existing?.compact) {
              existing.compact = false
              setOpen(true)
              if (existing.ready) call(existing, 'update', {expand:true}).catch(error => tell(error.message))
              return
            }
            if (current.current) {
              disconnect(current.current)
              setOpen(false)
              return
            }
            const panel = { compact, token: crypto.randomUUID(), abort: new AbortController() }
            current.current = panel
            setOpen(!compact)
            tell('')
            try {
              let event = await call(panel, 'open')
              while (current.current === panel) {
                if (event.action === 'ready') tell('')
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
          return {open, toggle}
        }
        function Vision({draft: initialDraft}) {
          const [draft, setDraft] = React.useState(initialDraft)
          const [url, setUrl] = React.useState('')
          const [provider, setProvider] = React.useState('deepseek-account')
          const [status, setStatus] = React.useState('')
          const [image, setImage] = React.useState('')
          const [active, setActive] = React.useState(false)
          const owner = React.useRef(null)
          function request(run, method, data = {}) {
            const signal = method === 'stop' ? new AbortController().signal : run.controller.signal
            return ctx.connection.rpc.call('/skydive-vision', method, {token:run.token, ...data}, signal)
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
              await request(run, 'start', {goal:draft, url, provider})
              while (owner.current === run) {
                const step = await request(run, 'step')
                if (owner.current !== run) break
                setImage('data:image/jpeg;base64,' + step.image)
                setStatus('第 ' + step.count + ' 步 · ' + step.action + ' · ' + step.ms + ' ms' +
                  (step.done ? ' · ' + (step.summary || '已结束') : ''))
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
          const valid = url.startsWith('https://') && draft.trim()
          return h('section', {style:{...style, width:'100%', padding:0}},
            h('select', {disabled:active, value:provider, onChange:e => setProvider(e.target.value),
              'aria-label':'模型来源'},
              h('option', {value:'deepseek-account'}, 'DeepSeek 账号'),
              h('option', {value:'deepseek-official'}, 'DeepSeek API Key')),
            h('input', {value:draft, disabled:active, placeholder:'输入网页任务', 'aria-label':'网页任务',
              onChange:e => setDraft(e.target.value), style:{width:'100%'}}),
            h('input', {value:url, disabled:active, placeholder:'https://', 'aria-label':'目标网页',
              onChange:e => setUrl(e.target.value), style:{width:190}}),
            active ? button('停止视觉任务', stop, false, '#b33b42') :
              button('启动纯视觉', start, !valid, '#3462c3'),
            h('small', {style:{width:'100%'}},
              '独立 Chrome 最多发送 30 张截图至 DeepSeek Flash，截图会存入 DSH 附件。'),
            image && h('img', {alt:'最近一次模型观察', src:image, style:{width:218, borderRadius:8}}),
            h('span', {role:'status'}, status))
        }
        function Skydive({sessionId, useSession, useInput}) {
          const running = useSession(state => state.running)
          const draft = useInput(input => input.draft)
          const [message, tell] = React.useState('')
          const [options, setOptions] = React.useState(false)
          const [vision, setVision] = React.useState(false)
          const dialog = React.useRef(null)
          const {open, toggle} = usePanel(sessionId, running, tell)
          const label = open ? '关闭悬浮窗' : '打开悬浮窗'
          function settings(id) {
            dialog.current.close()
            const navigation = ctx.get('pluginNavigation')
            if (!navigation) return tell('请从插件管理页打开内置插件设置。')
            if (id === 'voice') navigation.openBundle('@deepseek-ai/dsh-experimental-voice-input-bundle')
            else navigation.openItem('ui-cua')
          }
          function showOptions(event) {
            event.preventDefault()
            event.stopPropagation()
            setOptions(true)
            dialog.current.showModal()
          }
          const error = !open && message && message !== '悬浮窗已关闭'
          return h(React.Fragment, null,
            h('button', {
              type:'button', 'data-skydive':'', 'aria-label':label, 'aria-pressed':open,
              title:(error ? message : label + ' · 打开即聆听') + ' · 右键查看更多选项',
              onContextMenu:showOptions,
              onClick:event => event.shiftKey ? showOptions(event) : toggle(),
              style:{display:'grid',placeItems:'center',width:28,height:28,padding:0,
                border:'none',borderRadius:9,cursor:'pointer',background:open ? '#087761' : '#073f3b',
                boxShadow:error ? '0 0 0 2px #ed7062' : 'none'},
            }, h('svg',{viewBox:'0 0 24 24',width:20,height:20,'aria-hidden':true},
              h('path',{fill:'#5ff3bc',d:'M3 12 22 2 15 22 10 16 7 20 8 14Z'}),
              h('path',{fill:'#fff',d:'M2 12 22 2 8 14 7 20 6 14Z'}))),
            h('dialog', {ref:dialog, onClose:() => { setOptions(false); setVision(false) },
              style:{padding:16,borderRadius:16,border:'1px solid #ffffff30',background:'#112b2b',
                color:'white',width:vision ? 460 : 'fit-content',maxWidth:'90vw'}},
              options && h('div',{style},
                error && h('span',{role:'alert'},message),
                vision ? h(Vision,{draft}) : h(React.Fragment,null,
                  button('纯视觉模式', () => setVision(true), running),
                  button('语音设置', () => settings('voice')),
                  button('电脑控制设置', () => settings('computer'))),
                button('关闭', () => dialog.current.close()))))
        }
        const name = 'conversation.input.left'
        ctx.effect(() => ctx.slots.inject(name, () => ctx.slots.register({
          name, locale, id: 'dsh-skydive', order: 80,
        }, props => h(Skydive, { ...props, key: props.sessionId }))))
      },
    }
  },
})

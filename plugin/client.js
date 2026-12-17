window.__ModuleLoader__.load({
  id: '@yuanzhoulvpi2017/dsh-skydive',
  factory(require) {
    const React = require('react')
    const h = React.createElement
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
      inject: ['slots', 'locale', 'connection'],
      apply(ctx) {
        const locale = 'dshSkydive'
        ctx.effect(() => ctx.locale.register(locale, { zh: { title: 'dsh-skydive' }, en: { title: 'dsh-skydive' } }))
        // One controller per plugin, independent of composer and route lifetimes.
        let current, attempted = false
        const listeners = new Set()
        let snapshot = {open:false, running:false, error:''}
        function update(patch) {
          snapshot = {...snapshot, ...patch}
          for (const notify of listeners) notify()
        }
        function subscribe(notify) {
          listeners.add(notify)
          return () => listeners.delete(notify)
        }
        async function call(panel, method, state) {
          const signal = method === 'close' ? new AbortController().signal : panel.abort.signal
          const result = await ctx.connection.rpc.call('/dsh-skydive', method, {token:panel.token, state}, signal)
          if (!result.ok) throw Error(result.error.message)
          return result.value
        }
        function disconnect() {
          if (!current) return
          const old = current
          current = undefined
          old.abort.abort()
          call(old, 'close').catch(() => {})
          update({open:false})
        }
        ctx.effect(() => disconnect)
        async function toggle(compact = false) {
          attempted = true
          if (current) {
            if (compact) return
            if (snapshot.open) return disconnect()
            current.expand = true
            update({open:true})
            if (current.ready) await call(current,'expand').catch(e => update({error:e.message,open:false}))
            return
          }
          const panel = {token:crypto.randomUUID(), abort:new AbortController(), expand:!compact}
          current = panel
          update({open:!compact,error:''})
          try {
            let event = await call(panel,'open')
            while (current === panel) {
              if (event.action === 'ready') {
                panel.ready = true
                if (panel.expand) await call(panel,'expand')
              }
              if (event.action === 'expanded' || event.action === 'compact') update({open:event.action === 'expanded'})
              if (typeof event.running === 'boolean') update({running:event.running})
              event = await call(panel,'next')
            }
          } catch (error) {
            if (current === panel) {
              disconnect()
              if (error.message !== '悬浮窗已关闭') update({error:error.message})
            }
          }
        }
        function usePanel() {
          React.useEffect(() => {
            function launch() {
              if (!attempted && document.visibilityState === 'visible') toggle(true)
            }
            const timer = setTimeout(launch, 500)
            document.addEventListener('visibilitychange', launch)
            return () => { clearTimeout(timer); document.removeEventListener('visibilitychange',launch) }
          }, [])
          return React.useSyncExternalStore(subscribe, () => snapshot)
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
        function Skydive({useInput}) {
          const draft = useInput(input => input.draft)
          const {open,running,error:message} = usePanel()
          const [options, setOptions] = React.useState(false)
          const [vision, setVision] = React.useState(false)
          const dialog = React.useRef(null)
          const label = open ? '关闭悬浮窗' : '打开悬浮窗'
          function settings(id) {
            dialog.current.close()
            const navigation = ctx.get('pluginNavigation')
            if (!navigation) return update({error:'请从插件管理页打开内置插件设置。'})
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

window.__ModuleLoader__.load({
  id: '@yuanzhoulvpi2017/dsh-skydive',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const {createPortal} = require('react-dom')
    const orbStyle = `
      [data-skydive] {
        -webkit-app-region:no-drag; pointer-events:auto; display:grid; place-items:center;
        width:28px; height:28px; padding:0; border:0; border-radius:50%; cursor:pointer;
        background:transparent; --flow:12s; --pulse:3.8s;
      }
      [data-skydive]:hover, [data-skydive][aria-pressed=true] { --flow:4s; --pulse:1.8s }
      [data-skydive][data-busy=true] { --flow:2.4s; --pulse:1.2s }
      [data-skydive]:focus-visible { outline:2px solid #759fff; outline-offset:2px }
      [data-skydive] .sky-orb {
        width:23px; height:23px; position:relative; border-radius:50%; isolation:isolate;
        background:radial-gradient(circle at 38% 22%,#d7e7ff,#668fdf 53%,#355eac 92%);
        box-shadow:inset 0 0 2px #fff,0 1px 4px #355eac38;
        animation:sky-breathe var(--pulse) ease-in-out infinite alternate;
      }
      .sky-orb::before, .sky-orb::after, .sky-orb i {
        content:""; position:absolute; inset:0; border-radius:50%; mix-blend-mode:screen;
      }
      .sky-orb::before {
        background:conic-gradient(from 30deg,#91b8f380,transparent 21%,#527ccd55 35%,#e7f1ff80 55%,transparent 74%,#91b8f380);
        animation:sky-flow var(--flow) linear infinite;
      }
      .sky-orb::after {
        background:radial-gradient(ellipse 45% 19% at center,white 3%,#c3d8ff 35%,transparent 97%),
          radial-gradient(ellipse 47% 21% at 55% 15%,#ffffffaa,transparent);
      }
      .sky-orb i {
        inset:25% 4%; border:1px solid #d9ebff; box-shadow:inset 0 0 5px 1px #8bb8ed;
        transform:rotate(-34deg); animation:sky-wave var(--pulse) ease-in-out infinite alternate;
      }
      .sky-orb i+i { border-color:#f1f6ff; box-shadow:inset 0 0 5px 1px #abc2ff; transform:rotate(38deg); animation-direction:alternate-reverse }
      [data-skydive][data-busy=true] .sky-orb {
        background:conic-gradient(#4875cc 0 25%,transparent 25% 33%,#85a7e2 33% 58%,transparent 58% 66%,#bad6ff 66% 91%,transparent 91%);
        animation:sky-flow .95s linear infinite;
      }
      [data-busy=true] .sky-orb::before {
        inset:3px; background:radial-gradient(circle,#4575da 0 14%,#e5efff 20%); mix-blend-mode:normal; animation:none;
      }
      [data-busy=true] .sky-orb::after, [data-busy=true] .sky-orb i,
      [data-speaking=true] .sky-orb i { display:none }
      [data-speaking=true] .sky-orb::after {
        background:none; border-radius:0; inset:2px;
        background-color:white; transform:scaleY(var(--voice)); transition:transform 100ms linear;
        clip-path:polygon(0 40%,10% 40%,10% 60%,0 60%,0 40%,18% 40%,18% 23%,29% 23%,29% 77%,18% 77%,18% 50%,39% 50%,39% 3%,51% 3%,51% 97%,39% 97%,39% 50%,61% 50%,61% 17%,73% 17%,73% 83%,61% 83%,61% 50%,84% 50%,84% 35%,96% 35%,96% 65%,84% 65%,84% 50%,0 50%);
      }
      .sky-options::backdrop { background:#132a501c }
      .sky-options :is(input,select) {
        background:#ffffffbf; color:#243451; padding:6px 9px; box-sizing:border-box;
        border:1px solid #355eac26; border-radius:10px;
      }
      .sky-options input::placeholder { color:#536780 }
      .sky-options button:enabled:hover { box-shadow:inset 0 0 0 1px #4875cc66 }
      @media (prefers-reduced-transparency:reduce) {
        dialog.sky-options { background:#eff5ff !important; backdrop-filter:none !important }
      }
      @keyframes sky-flow { to { transform:rotate(360deg) } }
      @keyframes sky-breathe { to { transform:scale(1.05); box-shadow:inset 0 0 2px #fff,0 1px 6px #4875cc55 } }
      @keyframes sky-wave { to { scale:1 .48; rotate:26deg } }
      @media (prefers-reduced-motion:reduce) {
        .sky-orb, .sky-orb::before, .sky-orb i { animation:none !important }
        [data-speaking=true] .sky-orb::after { transition:none; transform:scaleY(.75) }
      }
    `
    const style = {
      display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: 6,
      fontSize: 12, padding: '5px 8px', lineHeight: 1.5,
    }
    function button(label, onClick, disabled = false, color) {
      return h('button', {
        type: 'button', onClick, disabled,
        style: {
          border: 'none', borderRadius: 14, padding: '7px 13px', font: 'inherit',
          background: color || '#355eac12',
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
        let snapshot = {open:false, running:false, level:0, error:''}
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
          update({open:false,running:false,level:0})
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
              if (event.action === 'meter') update({level:Number(event.level)})
              if (typeof event.running === 'boolean') update({running:event.running,level:0})
              event = await call(panel,'next')
            }
          } catch (error) {
            if (current === panel) {
              disconnect()
              if (error.message !== '悬浮窗已关闭') update({error:error.message})
            }
          }
        }
        // Keep automatic compact launch and draft access scoped to the composer.
        let draft = ''
        function Composer({useInput}) {
          const value = useInput(input => input.draft)
          React.useLayoutEffect(() => {
            draft = value
            return () => { draft = '' }
          }, [value])
          React.useEffect(() => {
            function launch() {
              if (!attempted && document.visibilityState === 'visible') toggle(true)
            }
            const timer = setTimeout(launch, 500)
            document.addEventListener('visibilitychange', launch)
            return () => { clearTimeout(timer); document.removeEventListener('visibilitychange',launch) }
          }, [])
          return null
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
        function Skydive() {
          const {open,running,level,error:message,header,settingsHost} = React.useSyncExternalStore(subscribe, () => snapshot)
          const host = settingsHost || header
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
          const launcher = h('button', {
              type:'button', 'data-skydive':'', 'aria-label':label, 'aria-pressed':open,
              title:(error ? message : label + ' · 打开即聆听') + ' · 右键查看更多选项',
              onContextMenu:showOptions,
              onClick:event => event.shiftKey ? showOptions(event) : toggle(),
              'data-busy':running, 'data-speaking':!running && level > 0,
              style:{...(!host && {position:'fixed',top:11,right:50,zIndex:20}),
                boxShadow:error ? '0 0 0 2px #ed7062' : 'none'},
            }, h('span',{className:'sky-orb','aria-hidden':true,style:{'--voice':0.22+level/10}},h('i'),h('i')))
          return h(React.Fragment, null,
            h('style',null,orbStyle),
            host ? createPortal(launcher, host) : launcher,
            h('dialog', {className:'sky-options',ref:dialog, onClose:() => { setOptions(false); setVision(false) },
              style:{padding:12,borderRadius:22,border:'1px solid #ffffffde',background:'linear-gradient(145deg,#fffffff2,#dfebffdf)',
                backdropFilter:'blur(24px)',boxShadow:'0 10px 36px #263f6e26',colorScheme:'light',
                color:'#243451',width:vision ? 460 : 'fit-content',maxWidth:'90vw'}},
              options && h('div',{style},
                error && h('span',{role:'alert'},message),
                vision ? h(Vision,{draft}) : h(React.Fragment,null,
                  button('纯视觉模式', () => setVision(true), running),
                  button('语音设置', () => settings('voice')),
                  button('电脑控制设置', () => settings('computer'))),
                button('关闭', () => dialog.current.close()))))
        }
        function register(name, render, order = 80) {
          ctx.effect(() => ctx.slots.inject(name, () => ctx.slots.register({
            name, locale, id: 'dsh-skydive', order,
          }, render)))
        }
        // Keep the dialog and panel controller alive while the toolbar changes.
        function anchor(key) {
          const ref = node => update({[key]:node})
          return () => h('span', {ref, style:{display:'inline-flex'}})
        }
        register('shell.overlay', Skydive)
        register('conversation.session.header.utilities', anchor('header'))
        register('settings.action', anchor('settingsHost'))
        register('conversation.input.left', Composer)
      },
    }
  },
})

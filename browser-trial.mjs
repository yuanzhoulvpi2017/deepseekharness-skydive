import {execFileSync, spawn} from 'node:child_process'
import {mkdtempSync, writeFileSync, mkdirSync, rmSync} from 'node:fs'
import {tmpdir, homedir} from 'node:os'
import {join, resolve} from 'node:path'
import {once} from 'node:events'
import {randomUUID} from 'node:crypto'

const dsh = '/Applications/DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh'
const home = mkdtempSync(join(tmpdir(),'skydive-trial-'))
const env = {...process.env, DSH_HOME:home}
for (const key of ['DSH_PROFILE','DSH_PROFILE_DIR','DEEPSEEK_API_KEY','DEEPSEEK_BASE_URL']) delete env[key]
const token = randomUUID()
const cwd = join(home, 'work')
mkdirSync(cwd)
let server
let request
try {
  execFileSync(dsh, ['plugin','--profile','web','add',resolve('dist/yuanzhoulvpi2017-dsh-skydive-0.8.4.tgz'),'--offline'], {env,cwd})
  writeFileSync(join(home, 'profiles/web/cordis.patch.yml'), '- id: credentials\n  config:\n    path: ' + JSON.stringify(join(homedir(), '.dsh/.credentials.yaml')) + '\n')
  server = spawn(dsh, ['web','--no-open','--host','127.0.0.1','--port','0'], {cwd,env})
  const url = await new Promise((resolve,reject) => {
    const timer = setTimeout(()=>reject(Error('DSH 启动超时')),30000)
    function read(data) {
      const url = String(data).match(/http:\/\/127\.0\.0\.1:\d+\/\?\S+/)
      if (url) { clearTimeout(timer); resolve(new URL(url[0])) }
    }
    server.stdout.on('data', read)
    server.stderr.on('data', read)
    server.once('exit',()=>{ clearTimeout(timer); reject(Error('DSH exited')) })
  })
  const {request:playwright} = await import('playwright')
  request = await playwright.newContext()
  await request.get(url.href)
  async function rpc(action) {
    const method = 'skydive-vision/' + action
    const r = await request.post(url.origin + '/' + method,{data:{
      type:'client-request', rpcId:randomUUID(), method:action, payload:{token,url:'https://www.selenium.dev/selenium/web/web-form.html',goal:'只在 Selenium 测试表单中点击 Default checkbox 使它选中。选中后用 DONE 回答状态。不要提交表单，不要操作其他控件。'},
    }})
    if (!r.ok()) throw Error('HTTP ' + r.status())
    const {result} = await r.json()
    if (!result.ok) throw Error(result.error.message)
    return result.value
  }
  await rpc('start')
  const out = mkdtempSync(join(tmpdir(),'skydive-frames-'))
  console.log(out)
  try {
    for (let i=0; i<5; i++) {
      const step = await rpc('step')
      writeFileSync(join(out,step.count+'.jpg'),Buffer.from(step.image,'base64'))
      console.log(step.count,step.action,step.ms,step.summary)
      if (step.done) break
    }
  } finally { await rpc('stop').catch(()=>{}) }
} finally {
  await request?.dispose()
  if (server && server.exitCode === null) {
    const end = once(server,'exit')
    server.kill()
    await end
  }
  rmSync(home,{recursive:true,force:true,maxRetries:4})
}

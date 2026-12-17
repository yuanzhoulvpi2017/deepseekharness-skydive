// Smoke test against an installed, unmodified DSH. Never connect to the user's running profile.
import {execFileSync, spawn} from 'node:child_process';
import {cpSync,readFileSync,writeFileSync,existsSync, mkdtempSync, realpathSync, rmSync, mkdirSync} from 'node:fs';
import {createServer} from 'node:http'
import {once} from 'node:events';
import {resolve, join} from 'node:path';
import {tmpdir} from 'node:os';
import assert from 'node:assert/strict';
import {chromium} from 'playwright';

const macCLI = '/Applications/DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh';
const dsh = process.env.DSH_BIN || (existsSync(macCLI) ? macCLI : 'dsh');
const dir = mkdtempSync(join(realpathSync(tmpdir()), 'skydive-e2e-'));
const home = join(dir, 'profile');
const env = {...process.env, DSH_HOME: home};
for (const k of ['DSH_PROFILE', 'DSH_PROFILE_DIR', 'DEEPSEEK_API_KEY', 'DEEPSEEK_BASE_URL']) delete env[k];
const requests = []
let switched = false, hostLog = ''
function sendText(res, content, complete = false) {
  function frame(type, data) {
    res.write('event: '+type+'\ndata: '+JSON.stringify({type, ...data})+'\n\n')
  }
  frame('message_start', {message:{id:'msg_test',type:'message',role:'assistant',content:[],model:'deepseek-v4-pro',
    stop_reason:null,stop_sequence:null,usage:{input_tokens:1,output_tokens:0}}})
  if (typeof content === 'object') {
    frame('content_block_start',{index:0,content_block:{type:'tool_use',id:'call_weather',name:'ask_user_question',input:{}}})
    frame('content_block_delta',{index:0,delta:{type:'input_json_delta',partial_json:JSON.stringify(content)}})
    frame('content_block_stop',{index:0})
    frame('message_delta',{delta:{stop_reason:'tool_use',stop_sequence:null},usage:{output_tokens:10}})
    frame('message_stop',{})
    return res.end()
  }
  frame('content_block_start', {index:0,content_block:{type:'text',text:''}})
  frame('content_block_delta', {index:0,delta:{type:'text_delta',text:content}})
  if (complete) {
    frame('content_block_stop', {index:0})
    frame('message_delta',{delta:{stop_reason:'end_turn',stop_sequence:null},usage:{output_tokens:10}})
    frame('message_stop',{})
    res.end()
  }
}
const mock = createServer(async (req, res) => {
  let body = ''
  for await (const part of req) body += part

  if (req.url === '/v1/files') {
    res.setHeader('Content-Type', 'application/json')
    return res.end(JSON.stringify({id:'file-skydive', object:'file', bytes:body.length, created_at:Math.floor(Date.now()/1000),
      expires_at:Math.floor(Date.now()/1000)+3600, purpose:'vision', filename:'test.jpeg', status:'processed'}))
  }
  requests.push(body)
  if (req.method === 'GET') res.end(JSON.stringify({data:[{id:'deepseek-v4-pro'}]}))
  else {
    res.writeHead(200, {'Content-Type':'text/event-stream'}).flushHeaders()
    if (process.env.SKYDIVE_TEST && body.includes('到底是杭州还是北京的')) {
      if (body.includes('call_weather')) return sendText(res,'上次显示北京',true)
      return sendText(res,{questions:[{id:'weather_city',header:'确认地点',question:'杭州还是北京？',options:[{label:'杭州'},{label:'北京'}]}]})
    }
    if (process.env.SKYDIVE_TEST && body.includes('提问：接着做')) return sendText(res,'第三轮完成',true)
    if (process.env.SKYDIVE_TEST && body.includes('提问：再说一遍')) return sendText(res,'第二轮完成',true)
    if (process.env.SKYDIVE_TEST && body.includes('提问：介绍一下科学模式')) {
      return sendText(res,'科学模式可以计算三角函数、对数和幂。打开计算器的「显示」菜单，选择「科学型」即可切换。',true)
    }
    if (process.env.SKYDIVE_TEST && body.includes('任务：打开计算器') && !body.includes('问题：如何切换模式')) {
      const timer = setInterval(() => {
        if (!switched) return
        clearInterval(timer)
        sendText(res,'已切换页面')
      }, 50)
      res.on('close', () => clearInterval(timer))
    }
  }
})
mock.listen(0, '127.0.0.1')
await once(mock, 'listening')
env.DEEPSEEK_API_KEY = 'sk-skydive-test'
env.DEEPSEEK_BASE_URL = 'http://127.0.0.1:' + mock.address().port
let server, browser, page;
const errors = [];

async function waitForRequest(text) {
  for (let i = 0; i < 160; i++) {
    if (requests.some(body => body.includes(text))) return
    await new Promise(resolve => setTimeout(resolve, 100))
  }
  throw Error('Missing model request: ' + text)
}

async function run() {
  const cwd = join(dir, 'sample-repo');
  mkdirSync(cwd);
  let bundle = resolve('dist/yuanzhoulvpi2017-dsh-skydive-0.9.3.tgz')
  if (process.env.SKYDIVE_TEST) {
    // Compile test actions into a disposable copy only. The shipped helper has no test channel.
    bundle = join(dir, 'plugin')
    cpSync('plugin', bundle, { recursive: true })
    const main = join(dir, 'main.swift')
    const host = join(bundle, 'index.js')
    const preview = JSON.stringify(resolve('docs/screenshots/0.9.3/panel-preview.png'))
    writeFileSync(host, readFileSync(host, 'utf8').replace("'attachments'", "'attachments','userQuestions'").replace("'--skydive-channel', path]", "'--skydive-channel', path, " + preview + "]"))
    // Exercise the installed DSH question waterfall without a real model or account.
    const questions = join(bundle, 'questions.js')
    writeFileSync(questions, readFileSync(questions,'utf8')
      .replace('      panel.armed = undefined', `      panel.armed = undefined
      if (!panel.testAsked) {
        panel.testAsked = true
        const approve = 'Allow for this session', reject = 'Deny', remember = {approve:'Always allow',reject:'Always deny'}
        const decision = await ctx.userQuestions.ask({agent, timeoutMs:10000, questions:[{
          id:'cua-app-access',question:'Allow test access?',detail:'Test app only',options:[approve,reject,remember.approve,remember.reject].map(label => ({label})),
          intent:{kind:'approval',approve,reject,remember,subject:{name:'Calculator'}}
        }]})
        if (decision.answers[0]?.selected[0] !== remember.approve) throw Error('Bad test decision')
        const input = await ctx.userQuestions.ask({agent, timeoutMs:10000, questions:[{
          id:'cua-system-input',detail:'Test session only',question:'Allow the agent to directly control your keyboard and mouse?',
          options:[{label:approve},{label:reject}],intent:{kind:'approval',approve,reject}
        }]})
        if (input.answers[0]?.selected[0] !== reject) throw Error('Bad system input decision')
        const response = await ctx.userQuestions.ask({agent, questions:[{id:'mode',question:'需要哪种模式？',options:[{label:'标准模式'},{label:'科学模式'}]}]})
        if (response.answers[0]?.id !== 'mode' || response.answers[0]?.selected[0] !== '标准模式') throw Error('Bad answer')
      }`))
    // Record only admitted requests in the disposable host.
    const backend = join(bundle, 'agent.js')
    writeFileSync(backend, readFileSync(backend, 'utf8')
      .replace("return {ok:true, clear:true", "console.log('SKYTEST',sessionId,action); return {ok:true, clear:true"))
    const actions = readFileSync('native/PanelTest.txt', 'utf8')
    writeFileSync(main, readFileSync('native/main.swift', 'utf8').replace('app.run()', actions + '\napp.run()'))
    const app = join(bundle, 'dsh-skydive.app')
    execFileSync('swiftc', ['-swift-version','5','-target','arm64-apple-macosx14.0',
      '-module-cache-path', join(tmpdir(),'skydive-swift'), main, 'native/Channel.swift', 'native/Watch.swift', 'native/Guidance.swift', 'native/Style.swift', 'native/Ink.swift',
      '-o', join(app, 'Contents/MacOS/dsh-skydive')])
    execFileSync('codesign', ['--force','--sign','-',app])
  }
  execFileSync(dsh, ['plugin', '--profile', 'web', 'add', bundle, '--offline'], {cwd, env, stdio: 'pipe'});
  server = spawn(dsh, ['web', '--no-open', '--host', '127.0.0.1', '--port', '0'], {cwd, env});
  const url = await new Promise((resolve, reject) => {
    let text = '';
    const timeout = setTimeout(() => reject(Error('Harness did not start')), 30000);
    function read(bytes) {
      hostLog += bytes
      text += bytes;
      const entry = text.match(/http:\/\/127\.0\.0\.1:\d+\/\?\S+/);
      if (entry) { clearTimeout(timeout); resolve(entry[0]); }
    }
    server.stdout.on('data', read);
    server.stderr.on('data', read);
    server.on('error', reject);
    server.on('exit', code => { clearTimeout(timeout); reject(Error('Harness exited ' + code)); });
  });
  const origin = new URL(url).origin;
  browser = await chromium.launch(process.env.CHROME_TEST ? {channel:'chrome'} : {});
  page = await browser.newPage({locale: 'zh-CN', viewport: {width: 1440, height: 890}});
  page.setDefaultTimeout(8000);
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', msg => {
    if (msg.type() === 'error' && /skydive|slot entry|TypeError/i.test(msg.text())) errors.push(msg.text().slice(0, 350));
  });
  const q = selector => page.locator(selector);

  const button = name => page.getByRole('button', {name, exact: true});
  await page.goto(url, {waitUntil: 'domcontentloaded'});
  const method = 'workspace/create';
  const r = await page.request.post(origin + '/api/' + method, {data: {
    type: 'client-request', rpcId: crypto.randomUUID(), method, payload: {args: {request: {path: cwd}}},
  }});
  const {result} = await r.json();
  assert.equal(result.ok, true);
  const workspace = result.value.workspace;
  await page.reload({waitUntil: 'domcontentloaded'});
  await button('继续').click();
  const launcher = q('[data-skydive]')
  async function checkLauncher() {
    await launcher.waitFor()
    assert.equal(await launcher.count(),1)
    const box = await launcher.boundingBox()
    assert.equal(await launcher.locator('.sky-orb').count(),1)
    assert(box && box.y < 60 && box.x > page.viewportSize().width - 300)
    await launcher.click({trial:true})
  }
  await checkLauncher()
  if (process.env.METADATA_TEST) {
    await page.getByText('插件', {exact:true}).first().click()
    const skydive = page.getByText('dsh-skydive', {exact:true}).first()
    await skydive.waitFor()
    assert.doesNotMatch(await q('body').innerText(), /包元信息错误|icon exceeds|Plugin metadata for/)
    const icon = skydive.locator('xpath=ancestor::div[.//img][1]').locator('img').first()
    await icon.evaluate(image => image.decode())
    assert.equal(await icon.evaluate(image => image.naturalWidth), 256)
    await checkLauncher()
    await launcher.click({button:'right'})
    await button('纯视觉模式').waitFor()
    await page.keyboard.press('Escape')
    console.log('Skydive metadata, global launcher and icon loaded')
    return
  }
  await q('[data-row-key="workspace:' + (workspace.workspaceId || workspace.id) + '"]').click();
  await button('选择工作区').filter({hasText: 'sample-repo'}).waitFor();
  await checkLauncher()
  if (process.env.SKY_PREVIEW) {
    await page.screenshot({path:process.env.SKY_PREVIEW,clip:{x:1140,y:0,width:300,height:70}})
  }
  const orb = launcher.locator('.sky-orb')
  await page.emulateMedia({reducedMotion:'reduce'})
  assert.equal(await orb.evaluate(el => el.getAnimations({subtree:true}).length),0)
  await page.emulateMedia({reducedMotion:'no-preference'})
  assert(await orb.evaluate(el => el.getAnimations({subtree:true}).length) > 0)
  assert.equal(await button('执行桌面任务').count(), 0)
  if (process.env.VISION_TEST) {
    await q('[contenteditable=true]').last().fill('查找网页标题')
    await launcher.click({button:'right'})
    await button('纯视觉模式').click()
    await page.getByLabel('目标网页').fill('https://www.selenium.dev/selenium/web/web-form.html')
    await page.getByLabel('模型来源').selectOption('deepseek-official')
    await button('启动纯视觉').click()
    await waitForRequest('查找网页标题').catch(async error => { console.log(await q('[data-skydive]').innerText(), requests.length); throw error })
    const prompt = JSON.parse(requests.find(body => body.includes('查找网页标题')))
    assert(!prompt.tools?.length)
    assert(prompt.messages.some(message => message.content.some(part => part.type === 'image')))
    await button('停止视觉任务').click()
    await button('启动纯视觉').waitFor()
    console.log('Screenshot-only request and cancel passed')
    return
  }
  if (process.env.SKYDIVE_TEST) {
    await button('关闭悬浮窗').waitFor()
    await q('[data-skydive][data-speaking=true]').waitFor()
    await waitForRequest('任务：打开计算器')
    await q('[data-skydive][data-busy=true][data-speaking=false]').waitFor()
    assert.equal(await page.getByText(/任务：打开计算器/).count(), 0)
    await page.getByText('插件', {exact:true}).first().click()
    await page.getByText('dsh-skydive', {exact:true}).first().waitFor()
    await checkLauncher()
    switched = true
    await waitForRequest('问题：如何切换模式')
    await page.getByText('新会话', {exact:true}).first().click()
    await launcher.waitFor()
    await waitForRequest('提问：介绍一下科学模式')
    await waitForRequest('提问：接着做')
    await waitForRequest('call_weather')
    assert(requests.find(body => body.includes('提问：接着做')).includes('第二轮完成'))
    for (const [task, tools] of [
      ['任务：打开计算器',['ask_user_question','cua_run_code','web_fetch','web_search']],
      ['问题：如何切换模式',['cua_run_code']],
      ['提问：介绍一下科学模式',['cua_run_code']],
      ['到底是杭州还是北京的',['cua_run_code','web_fetch','web_search']],
    ]) {
      const body = JSON.parse(requests.find(body => body.includes(task)))
      assert.deepEqual(body.tools.map(t => t.name).sort(), tools)
      assert(!JSON.stringify(body).includes('<available_skills>'))
      assert.equal(body.thinking?.type, 'disabled', task + ' thinking=' + JSON.stringify(body.thinking))
    }
    await button('打开悬浮窗').waitFor()
    assert(!await launcher.getAttribute('title').then(value => value.includes('意外退出')))
    assert.deepEqual(errors, [])
    const admissions = [...hostLog.matchAll(/SKYTEST (session-[\w-]+) (\w+)/g)]
    assert.deepEqual(admissions.map(m=>m[2]), ['execute','steer','observe','ask','ask','ask','execute'])
    assert.equal(new Set(admissions.slice(0,3).map(m=>m[1])).size,1)
    assert.notEqual(admissions[0][1], admissions[3][1])
    assert.equal(new Set(admissions.slice(3).map(m=>m[1])).size,1)
    assert(!requests.find(body => body.includes('提问：介绍一下科学模式')).includes('任务：打开计算器'))
    console.log('Independent stream after unmount, mode switch, fresh session, inline DSH question and reply, auto-listen, hide, resume, draft, typing, steer and stop passed')
    return
  }
  await launcher.click({button:'right'})
  await button(process.env.VOICE ? '语音设置' : '电脑控制设置').click()
  await page.getByText(process.env.VOICE ? '@deepseek-ai/dsh-experimental-voice-input-bundle' : '自动电脑操作', {exact:true}).first().waitFor()
  assert.deepEqual(errors, [])
  console.log('skydive ok')
}
try { await run() } finally {

  await browser?.close()
  if (server && server.exitCode === null && server.signalCode === null) {
    const stopped = once(server, 'exit')
    server.kill()
    await stopped
  }
  mock.closeAllConnections()
  mock.close()
  rmSync(dir, {recursive: true, force: true, maxRetries: 3})
}

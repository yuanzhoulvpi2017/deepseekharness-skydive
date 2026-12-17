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
const dir = mkdtempSync(join(realpathSync(tmpdir()), 'pilot-e2e-'));
const home = join(dir, 'profile');
const env = {...process.env, DSH_HOME: home};
for (const k of ['DSH_PROFILE', 'DSH_PROFILE_DIR', 'DEEPSEEK_API_KEY', 'DEEPSEEK_BASE_URL']) delete env[k];
const requests = []
const mock = createServer(async (req, res) => {
  let body = ''
  for await (const part of req) body += part

  if (req.url === '/v1/files') {
    res.setHeader('Content-Type', 'application/json')
    return res.end(JSON.stringify({id:'file-pilot', object:'file', bytes:body.length, created_at:Math.floor(Date.now()/1000),
      expires_at:Math.floor(Date.now()/1000)+3600, purpose:'vision', filename:'test.jpeg', status:'processed'}))
  }
  requests.push(body)
  if (req.method === 'GET') res.end(JSON.stringify({data:[{id:'deepseek-v4-pro'}]}))
  else res.writeHead(200, {'Content-Type':'text/event-stream'}).flushHeaders()
})
mock.listen(0, '127.0.0.1')
await once(mock, 'listening')
env.DEEPSEEK_API_KEY = 'sk-pilot-test'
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
  let bundle = resolve('dist/yuanzhoulvpi2017-dsh-pilot-0.4.1.tgz')
  if (process.env.PILOT_TEST) {
    // Compile test actions into a disposable copy only. The shipped helper has no test channel.
    bundle = join(dir, 'plugin')
    cpSync('plugin', bundle, { recursive: true })
    const main = join(dir, 'main.swift')
    const host = join(bundle, 'index.js')
    const preview = JSON.stringify(resolve('panel-preview.png'))
    writeFileSync(host, readFileSync(host, 'utf8').replace('spawn(executable, []', 'spawn(executable, [' + preview + ']'))
    const actions = readFileSync('native/PanelTest.txt', 'utf8')
    writeFileSync(main, readFileSync('native/main.swift', 'utf8').replace('app.run()', actions + '\napp.run()'))
    const app = join(bundle, 'Pilot.app')
    execFileSync('swiftc', ['-swift-version','5','-target','arm64-apple-macosx14.0',
      '-module-cache-path', join(tmpdir(),'pilot-swift'), main, 'native/Watch.swift', 'native/Guidance.swift', 'native/Style.swift', 'native/Ink.swift',
      '-o', join(app, 'Contents/MacOS/Pilot')])
    execFileSync('codesign', ['--force','--sign','-',app])
  }
  execFileSync(dsh, ['plugin', '--profile', 'web', 'add', bundle, '--offline'], {cwd, env, stdio: 'pipe'});
  server = spawn(dsh, ['web', '--no-open', '--host', '127.0.0.1', '--port', '0'], {cwd, env});
  const url = await new Promise((resolve, reject) => {
    let text = '';
    const timeout = setTimeout(() => reject(Error('Harness did not start')), 30000);
    function read(bytes) {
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
  browser = await chromium.launch();
  page = await browser.newPage({locale: 'zh-CN', viewport: {width: 1440, height: 890}});
  page.setDefaultTimeout(8000);
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', msg => {
    if (msg.type() === 'error' && /pilot|slot entry|TypeError/i.test(msg.text())) errors.push(msg.text().slice(0, 350));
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
  if (process.env.METADATA_TEST) {
    await page.getByText('插件', {exact:true}).first().click()
    const pilot = page.getByText('DSH Pilot', {exact:true}).first()
    await pilot.waitFor()
    assert.doesNotMatch(await q('body').innerText(), /包元信息错误|icon exceeds|Plugin metadata for/)
    const icon = pilot.locator('xpath=ancestor::div[.//img][1]').locator('img').first()
    await icon.evaluate(image => image.decode())
    assert.equal(await icon.evaluate(image => image.naturalWidth), 256)
    console.log('Pilot metadata and icon loaded')
    return
  }
  await q('[data-row-key="workspace:' + (workspace.workspaceId || workspace.id) + '"]').click();
  await button('选择工作区').filter({hasText: 'sample-repo'}).waitFor();
  await q('[data-pilot] button').first().click()
  await button('纯视觉模式').click()
  await button('启动纯视觉').waitFor()
  assert(await button('启动纯视觉').isDisabled())
  await page.getByLabel('目标网页').fill('https://www.selenium.dev/selenium/web/web-form.html')
  if (process.env.VISION_TEST) {
    await q('[contenteditable=true]').last().fill('查找网页标题')
    await page.getByLabel('模型来源').selectOption('deepseek-official')
    await button('启动纯视觉').click()
    await waitForRequest('查找网页标题').catch(async error => { console.log(await q('[data-pilot]').innerText(), requests.length); throw error })
    const prompt = JSON.parse(requests.find(body => body.includes('查找网页标题')))
    assert(!prompt.tools?.length)
    assert(prompt.messages.some(message => message.content.some(part => part.type === 'image')))
    await button('停止视觉任务').click()
    await button('启动纯视觉').waitFor()
    console.log('Screenshot-only request and cancel passed')
    return
  }
  await button('返回普通模式').click()
  if (!process.env.VOICE) {
    await button('打开悬浮窗').click()
    await page.getByText(/悬浮窗已连接/).waitFor().catch(async error => {
      console.error(await q('[data-pilot]').innerText())
      throw error
    })
    if (process.env.PILOT_TEST) {
      await waitForRequest('任务：打开计算器')
      await waitForRequest('问题：如何切换模式')
      await page.getByText(/新指令继续：改为科学模式/).first().waitFor()
      await page.getByText('悬浮窗已关闭', {exact:true}).waitFor()
      await button('停止本轮').waitFor({state:'hidden'})
      assert.deepEqual(errors, [])
      console.log('Voice commands, cancellation, guidance marker and window differences passed')
      return
    }
    await button('关闭悬浮窗').click()
    await button('打开悬浮窗').waitFor()
  }
  await q('[contenteditable=true]').last().fill('打开计算器')
  await button('执行桌面任务').click()
  await page.getByText(/请用 DSH 内置 Computer Use/).first().waitFor()
  await button('停止本轮').waitFor()
  await q('[contenteditable=true]').last().fill('改为科学模式')
  await button('补充指令').click()
  await page.getByText('已提交调整指令。').waitFor()
  await waitForRequest('任务：打开计算器')
  await button('停止本轮').click()
  await button('停止本轮').waitFor({state:'hidden'})
  await q('[contenteditable=true]').last().fill('如何切换模式')
  await button('仅指导').click()
  await button('停止本轮').waitFor()
  await waitForRequest('问题：如何切换模式')
  assert(requests.some(body => body.includes('问题：如何切换模式')))
  await button('停止本轮').click()
  await button('停止本轮').waitFor({state:'hidden'})
  await button(process.env.VOICE ? '语音设置' : '电脑控制设置').click()
  await page.getByText(process.env.VOICE ? '@deepseek-ai/dsh-experimental-voice-input-bundle' : '自动电脑操作', {exact:true}).first().waitFor()
  assert.deepEqual(errors, [])
  console.log('pilot ok')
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

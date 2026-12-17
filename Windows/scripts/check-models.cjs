'use strict';

// Windows x64 GitHub runner, Node 22 and playwright-core. Use the runner's
// installed Chrome and an isolated, disposable profile, never a user's data.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {createHash} = require('node:crypto');

const base = path.resolve(__dirname,'..');
const tmp = process.env.RUNNER_TEMP || os.tmpdir();
const output = path.join(tmp,'lingowave-model-check.json');
const planned = ['en','zh','speech','quality','mic','system','both'];
const checks = Object.fromEntries(planned.map(name => [name,{status:'unverified'}]));
const report = {
  started:new Date().toISOString(), platform:process.platform, arch:process.arch,
  scope:'Installed Chrome, file://, synthetic WAV streams. No physical microphone or desktop capture.',
  checks, browserErrors:[]
};
function save(name) {
  fs.writeFileSync(output,JSON.stringify(report,null,2) + '\n');
  if (name) console.log(name + ' ' + JSON.stringify(checks[name]));
}

async function check() {
  if (process.platform !== 'win32' || process.arch !== 'x64' || process.env.GITHUB_ACTIONS !== 'true') {
    throw Error('Requires a Windows x64 GitHub Actions runner');
  }
  const {chromium} = require('playwright-core');
  const dir = fs.mkdtempSync(path.join(tmp,'lingowave-models-'));
  const profile = path.join(dir,'profile');
  const url = file => pathToFileURL(path.join(dir,file)).href;
  let context;
  try {
    const voices = ['en','zh'].map(tag => path.join(tmp,'hardware-' + tag + '.wav'));
    const files = ['src/engine.js','tests/hardware-runner.js','tests/quality.html','tests/quality.js'];
    report.sha256 = {};
    for (const file of [...voices,...files.map(file => path.join(base,file))]) {
      const data = fs.readFileSync(file);
      report.sha256[path.basename(file)] = createHash('sha256').update(data).digest('hex');
      if (!voices.includes(file)) fs.writeFileSync(path.join(dir,path.basename(file)),data);
    }
    const buttons = planned.filter(name => name !== 'quality').map(name =>
      '<button id="' + name + '">' + name + '</button>').join('');
    fs.writeFileSync(path.join(dir,'index.html'), '<!doctype html><meta charset="utf-8">' +
      '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'self\' file:; connect-src \'none\'">' +
      '<input id="voices" type="file" multiple>' + buttons + '<pre id="report"></pre>' +
      '<script src="engine.js"></script><script src="hardware-runner.js"></script>');

    // Playwright defaults disable component updates and background networking,
    // which Chrome needs to install its own translation and speech packs.
    context = await chromium.launchPersistentContext(profile,{
      channel:'chrome',headless:false,ignoreDefaultArgs:true,permissions:[],
      args:['--user-data-dir=' + profile,'--remote-debugging-pipe',
        '--no-first-run','--no-default-browser-check','about:blank']
    });
    report.chrome = context.browser().version();
    const page = context.pages()[0] || await context.newPage();
    page.on('pageerror',error => report.browserErrors.push(String(error)));
    await page.goto(url('index.html'));
    await page.locator('#voices').setInputFiles(voices);
    async function run(name, timeout) {
      console.log('Checking ' + name);
      const button = page.locator('#' + name);
      await button.click({timeout:5000});
      try {
        await page.locator('#' + name + '[data-done]').waitFor({state:'attached',timeout});
        checks[name] = JSON.parse(await page.locator('#report').textContent());
      } catch (error) {
        checks[name].error = String(error);
        checks[name].partial = await page.locator('#report').textContent();
      }
      save(name);
    }
    await run('en',90000);
    await run('zh',60000);
    await run('speech',120000);

    // Reuse the shipped eight-sentence quality check. Run it independently
    // even when Chrome lacks speech support, and save every actual translation.
    const quality = await context.newPage();
    try {
      await quality.goto(url('quality.html'));
      await quality.locator('#run').click({timeout:5000});
      await quality.locator('#copy:enabled').waitFor({timeout:80000});
      const samples = await quality.locator('#samples .sample').evaluateAll(rows => rows.map(row => ({
        source:row.querySelector('.source').textContent, output:row.querySelector('.target').textContent,
        result:row.lastElementChild.textContent, state:row.lastElementChild.dataset.state
      })));
      const state = await quality.locator('#summary').getAttribute('data-state');
      const status = samples.some(s => s.state === 'review') ? 'failed' :
        state === 'ok' && samples.length === 8 && samples.every(s => s.state === 'ok') ? 'passed' : 'unverified';
      checks.quality = {status,samples,summary:await quality.locator('#detail').textContent(),
        models:await quality.locator('#models .model').allTextContents()};
    } catch (error) { checks.quality.error = String(error); }
    finally { await quality.close(); save('quality'); }

    const ready = ['en','zh','speech'].every(name => checks[name].status === 'passed');
    for (const name of ['mic','system','both']) {
      if (ready) await run(name,35000);
      else { checks[name].error = 'Local models unavailable'; save(name); }
    }
  } finally {
    try { await context?.close(); }
    finally { fs.rmSync(dir,{recursive:true,force:true,maxRetries:5,retryDelay:300}); }
  }
}

check().catch(error => { report.error = String(error); }).finally(() => {
  report.finished = new Date().toISOString();
  const failed = report.browserErrors.length || planned.some(name => checks[name].status === 'failed');
  const complete = !report.error && planned.every(name => checks[name].status === 'passed');
  report.status = failed ? 'failed' : complete ? 'passed' : 'unverified';
  save();
  console.log(JSON.stringify(report));
  process.exitCode = failed ? 1 : complete ? 0 : 2;
  if (process.exitCode) console.error('::error::Windows local model test ' + report.status + '. See lingowave-model-check.json');
});

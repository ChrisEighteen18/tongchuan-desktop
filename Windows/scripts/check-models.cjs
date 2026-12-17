'use strict';

// Windows x64 GitHub runner, Node 22 and playwright-core. Use the runner's
// installed Chrome and an isolated, disposable profile, never a user's data.
const fs = require('node:fs');
const os = require('node:os');
const http = require('node:http');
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

// Read-only diagnostics. Neither endpoint can satisfy the file:// gate.
async function snapshot() {
  const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
  async function state(call) {
    let timer;
    try {
      return await Promise.race([call(),new Promise(resolve => {
        timer = setTimeout(() => resolve('timeout'),5000);
      })]);
    } catch (error) { return error.name; }
    finally { clearTimeout(timer); }
  }
  const speech = {}, translation = {};
  const pairs = [['en','zh'],['zh','en']];
  await Promise.all([
    ...pairs.map(async ([sourceLanguage,targetLanguage]) => {
      translation[sourceLanguage] = await state(()=>window.Translator.availability({sourceLanguage,targetLanguage}));
    }),
    ...['conversation','dictation','command','default'].map(async quality => {
      const options = {processLocally:true};
      if (quality !== 'default') options.quality = quality;
      speech[quality] = Object.fromEntries(await Promise.all(['en-US','zh-CN'].map(async lang =>
        [lang,await state(()=>Speech.available({...options,langs:[lang]}))])));
    })
  ]);
  return {protocol:location.protocol,origin:self.origin,secure:isSecureContext,translation,speech};
}
async function compareOrigins(context,page) {
  const data = checks.origins = {diagnosticOnly:true};
  const server = http.createServer((_request,response) => {
    response.writeHead(200,{'Content-Type':'text/html','Content-Security-Policy':"default-src 'none'"});
    response.end('<!doctype html><title>Local model availability</title>');
  });
  let local;
  try {
    data.file = await page.evaluate(snapshot);
    await new Promise((resolve,reject) => {
      server.once('error',reject);
      server.listen(0,'127.0.0.1',resolve);
    });
    local = await context.newPage();
    await local.goto('http://127.0.0.1:' + server.address().port + '/', {timeout:5000});
    data.localhost = await local.evaluate(snapshot);
  } catch (error) { data.error = String(error); }
  finally {
    server.close();
    server.closeAllConnections();
    await local?.close();
    save('origins');
  }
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
    const files = ['src/engine.js','tests/hardware-runner.js','tests/quality.js'];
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
      '<input id="voices" type="file" multiple>' + buttons +
      '<script src="engine.js"></script><script src="quality.js" data-ci></script><script src="hardware-runner.js"></script>');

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
        checks[name] = JSON.parse(await button.getAttribute('data-result'));
      } catch (error) {
        checks[name].error = String(error);
        checks[name].partial = await button.getAttribute('data-result');
      }
      save(name);
    }
    // A new Chrome profile can report downloadable before its component
    // service is ready. Retry the user action only on an actual setup error.
    // Never retry or discard a failed translation or speech sample.
    const installErrors = [];
    for (const name of ['en','zh']) {
      await run(name,90000);
      for (const delay of [4000,10000]) {
        const item = checks[name];
        if (item.status !== 'unverified' || item.samples ||
            !['downloadable','downloading'].includes(item.before) ||
            !/^(NotSupported|Network|Operation)Error:/.test(item.error || '')) break;
        installErrors.push({name,error:item.error});
        await new Promise(resolve => setTimeout(resolve,delay));
        await page.locator('#' + name).evaluate(button => {
          button.disabled = false;
          delete button.dataset.done;
          delete button.dataset.result;
        });
        await run(name,45000);
      }
    }
    if (installErrors.length) checks.installErrors = installErrors;
    const samples = ['en','zh'].flatMap(name => {
      const rows = checks[name].samples || [];
      delete checks[name].samples;
      return rows.map(row => ({from:name,...row}));
    });
    const matched = samples.filter(row => row.state === 'ok').length;
    const complete = ['en','zh'].every(name => samples.filter(row => row.from === name).length === 4);
    const status = samples.some(row => row.state === 'review') ? 'failed' :
      complete && matched === 8 ? 'passed' : 'unverified';
    checks.quality = {status,matched,samples};
    save('quality');
    await run('speech',120000);
    await compareOrigins(context,page);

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

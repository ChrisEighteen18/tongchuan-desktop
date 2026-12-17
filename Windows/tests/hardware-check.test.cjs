'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {verifyAudio} = require('./hardware-runner.js');

const en = 'Please do not cancel the meeting.';
const zh = '请不要取消会议。';
const english = {from:'en-US',to:'zh-CN',original:en,translation:'请勿取消会议。',final:true};
const chinese = {from:'zh-CN',to:'en-US',original:zh,translation:'Please don’t cancel the meeting.',final:true};
const mic = [english,chinese].map(line => ({...line,channel:'mic'}));
const system = [chinese,english].map(line => ({...line,channel:'system'}));
const concurrent = [mic[0],system[0],system[1],mic[1]];
const peaks = {mic:0.42,system:0.37};

test('Audio acceptance requires a language change on every active input', () => {
  assert.ok(verifyAudio('mic',mic,peaks));
  assert.ok(verifyAudio('system',system,peaks));
  assert.ok(verifyAudio('both',concurrent,peaks));
  assert.equal(verifyAudio('both',mic,peaks),false);
  assert.equal(verifyAudio('mic',system,peaks),false);
  assert.equal(verifyAudio('both',concurrent,{mic:1,system:0}),false);
  assert.equal(verifyAudio('both',[...mic,...[...system].reverse()],peaks),false);
});

test('Audio acceptance rejects partial, duplicate, dropped or incorrectly routed subtitles', () => {
  assert.equal(verifyAudio('mic',[mic[0]],peaks),false);
  assert.equal(verifyAudio('mic',[...mic,mic[0]],peaks),false);
  for (const patch of [{final:false},{from:'zh-CN'},{to:'en-US'},{channel:'system'}]) {
    assert.equal(verifyAudio('mic',[{...mic[0],...patch},mic[1]],peaks),false);
  }
});

test('Audio acceptance rejects missing negation, missing subject and untranslated text', () => {
  for (const patch of [{translation:'取消会议。'},{translation:'不要取消会议。取消会议。'},{translation:en},{original:'Please cancel the meeting.'},{translation:''}]) {
    assert.equal(verifyAudio('mic',[{...mic[0],...patch},mic[1]],peaks),false);
  }
  for (const patch of [{translation:'Please cancel the meeting.'},{translation:en + ' Cancel it now.'},{translation:'Do not cancel the flight.'},{original:'请取消会议。'}]) {
    assert.equal(verifyAudio('mic',[mic[0],{...mic[1],...patch}],peaks),false);
  }
});

function probe(browser = {}) {
  const elements = {};
  const document = { currentScript:{hasAttribute:name=>name === 'data-ci'}, getElementById(id) { return elements[id] ??= {dataset:{}}; } };
  const scope = {document,navigator:{userAgent:'Chrome/159 Windows'},AbortController,DOMException,setTimeout,clearTimeout,LiveEngine:class {},...browser};
  scope.window = scope;
  for (const name of ['./quality.js','./hardware-runner.js']) {
    const source = require('node:fs').readFileSync(require.resolve(name),'utf8');
    require('node:vm').runInNewContext(source,scope);
  }
  return async id => {
    await elements[id].onclick();
    return JSON.parse(elements[id].dataset.result);
  };
}

test('A browser without local APIs cannot pass or start cloud recognition', async () => {
  let started = false;
  const run = probe({webkitSpeechRecognition:class { start() { started = true; } }});
  for (const id of ['en','zh','speech']) assert.equal((await run(id)).status,'unverified');
  assert.equal(started,false);
});

test('A failed speech pack install remains unverified and only uses on-device requests', async () => {
  const requests = [];
  class SpeechRecognition {
    processLocally = false;
    static async available(options) { requests.push(options); return 'downloadable'; }
    static async install(options) { requests.push(options); return false; }
  }
  const result = await probe({SpeechRecognition})('speech');
  assert.equal(result.status,'unverified');
  assert.equal(result.installed,false);
  assert.ok(requests.every(request => request.processLocally === true));
  assert.deepEqual([...requests.find(request => request.langs.length === 2).langs],['en-US','zh-CN']);
});

test('Eight translations run on the original models before destruction, independent of speech', async () => {
  const outputs = {
    en:['请勿取消 4827 号订单。','会议在星期五下午3:45开始。','预算是12,600美元。','比例从12%上升到18%。'],
    zh:['Do not cancel order 4827.','The meeting starts at 3:45 PM on Friday.','The budget is 12,600 US dollars.','The rate rose from 12% to 18%.']
  };
  const calls = [];
  const run = probe({Translator:{
    async availability({sourceLanguage}) { return calls.includes(sourceLanguage) ? 'available' : 'downloadable'; },
    async create({sourceLanguage}) {
      calls.push(sourceLanguage);
      const remaining = outputs[sourceLanguage].slice();
      return {
        async translate() { return remaining.shift(); },
        destroy() { calls.push('destroy:' + remaining.length); }
      };
    }
  }});
  for (const name of ['en','zh']) {
    const result = await run(name);
    assert.equal(result.status,'passed');
    assert.deepEqual(result.samples.map(row => row.output),outputs[name]);
    assert.ok(result.samples.every(row => row.state === 'ok'));
  }
  assert.deepEqual(calls,['en','destroy:0','zh','destroy:0']);
  assert.equal((await run('speech')).status,'unverified');
});

test('An incorrect translation and a native error both remain visible',async () => {
  const run = probe({Translator:{
    async availability() { return 'available'; },
    async create() { return {destroy(){},async translate(input) {
      if (input.includes('budget')) throw new Error();
      return '请取消 4827 号订单。';
    }}; }
  }});
  const {samples} = await run('en');
  assert.equal(samples[0].state,'review');
  assert.equal(samples[2].state,'pending');
});

for (const quality of ['command','default']) test('Speech install uses local ' + quality + ' when other tiers unavailable',async () => {
  let request;
  class SpeechRecognition {
    processLocally = false;
    quality = 'command';
    static async available(options) {
      assert.equal(options.processLocally,true);
      if (options.quality === 'conversation') throw new DOMException('','NotSupportedError');
      if ((options.quality ?? 'default') !== quality) return 'unavailable';
      return request ? 'available' : 'downloadable';
    }
    static async install(options) { request = options; return true; }
  }
  const result = await probe({SpeechRecognition})('speech');
  assert.equal(result.selected,quality);
  assert.equal(result.status,'passed');
  assert.equal(request.processLocally,true);
  assert.equal('quality' in request,quality !== 'default');
  assert.deepEqual([...request.langs],['en-US','zh-CN']);
});

test('Installed local models take precedence over higher tiers requiring a download',async () => {
  class SpeechRecognition {
    processLocally = false;
    quality = 'command';
    static async available({quality}) { return quality === 'command' ? 'available' : 'downloadable'; }
    static async install() { throw Error('Unexpected install'); }
  }
  const result = await probe({SpeechRecognition})('speech');
  assert.equal(result.selected,'command');
  assert.equal(result.status,'passed');
});

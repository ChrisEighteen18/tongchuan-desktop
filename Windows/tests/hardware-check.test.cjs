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
  const document = { getElementById(id) { return elements[id] ??= {dataset:{}}; } };
  const scope = { document, LiveEngine:class {}, ...browser };
  scope.window = scope;
  const source = require('node:fs').readFileSync(require.resolve('./hardware-runner.js'),'utf8');
  require('node:vm').runInNewContext(source,scope);
  return async id => {
    await elements[id].onclick();
    return JSON.parse(elements.report.textContent);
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

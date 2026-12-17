'use strict';
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');
const { randomUUID } = require('node:crypto');
const code = readFileSync(join(__dirname, '../src/engine.js'), 'utf8');
const pair = { from:'en-US', to:'zh-CN' };
const turn = () => new Promise(resolve => setImmediate(resolve));
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));

const {mockDevices,stream} = require('./engine-fixture.cjs');

function fixture() {
  const { Speech, Translator, AudioContext, media, seen } = mockDevices();
  const env = {
    SpeechRecognition: Speech, Translator, navigator: { mediaDevices: media },
    AudioContext, crypto: { randomUUID }, performance, DOMException, AbortController,
    setTimeout, clearTimeout, setInterval, clearInterval
  };
  env.window = env;
  runInNewContext(code, env);
  const engine = new env.LiveEngine({
    status: text => seen.states.push(text),
    line: row => seen.lines.push(row),
    error: message => seen.errors.push(message),
    level: (source, power) => seen.levels.push([source,power])
  });
  return { engine, seen, env, media, Speech, Translator };
}

test('local only: refuse unsupported browser, uninstalled language, and failed installs before requesting capture', async () => {
  const { engine, seen, env, Speech } = fixture();
  env.SpeechRecognition = undefined;
  await assert.rejects(engine.prepare(pair), /本机语音识别/);
  env.SpeechRecognition = class extends Speech { constructor() { super(); delete this.processLocally; } };
  await assert.rejects(engine.prepare(pair), /本机语音识别/);
  env.SpeechRecognition = Speech;
  Speech.available = async () => 'unavailable';
  await assert.rejects(engine.prepare(pair), /所选语言/);
  Speech.available = async () => 'downloadable';
  await assert.rejects(engine.prepare(pair), /未安装完成/);
  assert.equal(seen.installs[0].processLocally, true);
  assert.equal(seen.events.length, 0);
  assert.equal(seen.starts.length, 0);
  await engine.dispose();
});

test('only distinct languages can be prepared, and both require a local translator', async () => {
  const { engine, seen, env } = fixture();
  delete env.Translator;
  await assert.rejects(engine.prepare({ ...pair, to:'en-GB' }), /请选择两种语言/);
  await assert.rejects(engine.prepare({ ...pair, to:pair.from }), /请选择两种语言/);
  await assert.rejects(engine.prepare(pair), /本机翻译/);
  assert.equal(seen.events.length, 0);
  assert.equal(seen.models.length, 0);
  assert.equal(seen.installs.length, 0);
  await engine.dispose();
});

test('direct click opens display picker; distinct tracks, no video retained, live power and pause/restart reuse translators', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  assert.equal(seen.events.length, 0);
  assert.deepEqual(seen.models.map(m=>m.options.targetLanguage), ['zh','en']);
  const started = engine.start('both');
  assert.deepEqual(seen.events, ['system']);
  await started;
  assert.deepEqual(seen.events, ['system','mic']);
  assert.equal(seen.display.systemAudio, 'include');
  assert.equal(seen.microphone.video, false);
  assert.equal(seen.devices[0].getVideoTracks()[0].readyState, 'ended');
  assert.equal(seen.gains.length,0);
  assert.equal(seen.starts.length,4);
  assert.equal(seen.starts[0].track, seen.devices[0].getAudioTracks()[0]);
  assert.equal(seen.starts[2].track, seen.devices[1].getAudioTracks()[0]);
  await delay(130);
  assert.deepEqual(seen.levels.slice(0,2), [['system',0.5],['mic',0.5]]);
  const first = seen.starts[0];
  first.result('hello', true);
  first.result('hello', true);
  await engine.stop();
  assert.equal(seen.lines.length, 2);
  assert.equal(seen.lines[1].translation, '译hello');
  assert.ok(seen.devices.every(s => s.getTracks().every(t => t.readyState === 'ended')));
  assert.equal(seen.contexts[0].state, 'closed');
  assert.equal(seen.models[0].destroyed, undefined);
  await engine.start('system');
  first.result('discarded', true, 1);
  seen.starts[4].result('hello', true);
  await engine.stop();
  assert.equal(seen.models.length, 2);
  assert.equal(seen.lines.length, 4);
  assert.notEqual(seen.lines[0].id, seen.lines[2].id);
  await engine.dispose();
  assert.equal(seen.models[0].destroyed,true);
});

test('test-only monitoring never starts a recognizer and needs no prepared language', async () => {
  const { engine, seen } = fixture();
  await engine.start('mic', true);
  await delay(125);
  assert.equal(seen.starts.length, 0);
  assert.equal(seen.checks.length, 0);
  assert.deepEqual(seen.levels[0], ['mic',0.5]);
  await engine.stop();
  assert.equal(seen.devices[0].getTracks()[0].readyState, 'ended');
  await engine.dispose();
});

test('missing display audio and denied second permission release all streams', async () => {
  const { engine, seen, media } = fixture();
  const display = media.getDisplayMedia;
  const silent = stream(false,true);
  media.getDisplayMedia = async () => silent;
  await assert.rejects(engine.start('system', true), /共享音频/);
  assert.equal(silent.getVideoTracks()[0].readyState, 'ended');
  media.getDisplayMedia = display;
  media.getUserMedia = async () => { throw new DOMException('', 'NotAllowedError'); };
  await assert.rejects(engine.start('both', true), /麦克风许可/);
  assert.ok(seen.devices[0].getTracks().every(t => t.readyState === 'ended'));
  assert.ok(seen.contexts.every(c => c.state === 'closed'));
  await engine.dispose();
});

test('cancelled chooser closes a late permission grant, no microphone opened', async () => {
  const { engine, seen, media } = fixture();
  const late = Promise.withResolvers();
  media.getDisplayMedia = () => late.promise;
  const started = assert.rejects(engine.start('both', true), { name: 'AbortError' });
  await engine.stop();
  await started;
  const grant = stream(true,true);
  late.resolve(grant);
  await turn();
  assert.ok(grant.getTracks().every(track => track.readyState === 'ended'));
  assert.deepEqual(seen.events, []);
  await engine.dispose();
});

test('late translator creation is destroyed after cancellation and cannot displace the next model', async () => {
  const { engine, Translator } = fixture();
  const late = Promise.withResolvers();
  const create = Translator.create;
  Translator.create = () => late.promise;
  const prep = assert.rejects(engine.prepare(pair), { name: 'AbortError' });
  await turn();
  Translator.create = create;
  await engine.prepare({ from:'en-US',to:'fr-FR' });
  await prep;
  let destroyed = false;
  late.resolve({ destroy() { destroyed = true; } });
  await turn();
  assert.equal(destroyed, true);
  assert.equal(engine.prepared.to,'fr-FR');
  await engine.dispose();
});

test('outdated interim translation never overwrites a final correction', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  const first = Promise.withResolvers();
  seen.models[0].translate = text => text === 'one' ? first.promise : Promise.resolve('正确');
  await engine.start('mic');
  const rec = seen.starts[0];
  rec.result('one');
  await delay(250);
  rec.result('one two',true);
  first.resolve('迟到');
  await engine.stop();
  assert.equal(seen.lines.at(-1).translation, '正确');
  assert.equal(seen.lines.at(-1).final, true);
  assert.ok(seen.lines.every(x => x.id === seen.lines[0].id && x.translation !== '迟到'));
  await engine.dispose();
});

test('nonfatal speech end restarts using same live audio track, device end closes graph', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  await engine.start('system');
  const first = seen.starts[0];
  first.onerror({error:'no-speech'});
  first.onend();
  await delay(350);
  assert.equal(seen.starts.length,3);
  assert.equal(seen.starts[2].track, first.track);
  assert.equal(seen.starts[2].lang, first.lang);
  first.result('stale',true);
  assert.equal(seen.lines.length,0);
  seen.devices[0].getAudioTracks()[0].disconnect();
  await turn();
  assert.equal(seen.contexts[0].state, 'closed');
  assert.match(seen.errors[0], /共享已结束/);
  await engine.dispose();
});

test('fatal speech error stops instead of switching to remote mode; dispose cancels stale translation', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  seen.starts[0].onerror({ error:'network' });
  await turn();
  assert.match(seen.errors[0], /云端/);
  assert.equal(seen.starts.length,2);
  const late = Promise.withResolvers();
  seen.models[0].translate = () => late.promise;
  await engine.start('mic');
  seen.starts[2].result('old',true);
  seen.starts[3].result('old',true);
  await turn();
  await engine.dispose();
  late.resolve('不应出现');
  await turn();
  assert.equal(seen.lines.length,1);
  assert.equal(seen.models[0].destroyed,true);
  await assert.rejects(engine.start('mic'), { name:'AbortError' });
});

test('unavailable translation never triggers a speech language download', async () => {
  const { engine, seen, Speech, Translator } = fixture();
  Speech.available = async () => 'downloadable';
  Translator.availability = async () => 'unavailable';
  await assert.rejects(engine.prepare(pair), /本机翻译/);
  assert.equal(seen.installs.length,0);
  assert.equal(seen.models.length,0);
  await engine.dispose();
});

test('final correction preempts a stalled provisional translation', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  const pending = Promise.withResolvers();
  let provisional;
  seen.models[0].translate = (text, {signal}) => {
    if (text === 'new') return Promise.resolve('新');
    provisional = signal;
    return pending.promise;
  };
  await engine.start('mic');
  const rec = seen.starts[0];
  rec.result('old');
  await delay(250);
  rec.result('new',true);
  seen.starts[1].result('new',true);
  await turn();
  assert.equal(provisional.aborted, true);
  assert.equal(seen.lines.at(-1).translation,'新');
  pending.resolve('旧');
  await engine.stop();
  await engine.dispose();
});

test('failure to start recognition releases both sources and never retries with a missing track', async () => {
  const { engine, seen, Speech } = fixture();
  let attempts = 0;
  Speech.prototype.start = function(track) {
    attempts++;
    assert.ok(track);
    throw new DOMException('', 'InvalidStateError');
  };
  await engine.prepare(pair);
  await assert.rejects(engine.start('both'), /所选音轨/);
  assert.equal(attempts,1);
  assert.ok(seen.devices.every(s => s.getTracks().every(t => t.readyState === 'ended')));
  assert.equal(seen.contexts[0].state,'closed');
  await engine.dispose();
});

const conversation = { ...pair, bidirectional:true };

test('bidirectional preparation verifies both ASR languages, installs missing speech once and builds both translators', async () => {
  const { engine, seen, Speech } = fixture();
  const missing = new Set([pair.from, pair.to]);
  Speech.available = async ({langs,processLocally}) => {
    assert.equal(processLocally,true);
    assert.equal(langs.length,1);
    return missing.has(langs[0]) ? 'downloadable' : 'available';
  };
  Speech.install = async ({langs,processLocally}) => {
    assert.equal(processLocally,true);
    assert.deepEqual([...langs],[pair.from,pair.to]);
    seen.installs.push(langs);
    missing.clear();
    return true;
  };
  await engine.prepare(conversation);
  assert.equal(seen.installs.length,1);
  assert.deepEqual(seen.models.map(m=>[m.options.sourceLanguage,m.options.targetLanguage]),[['en','zh'],['zh','en']]);
  assert.equal(seen.events.length,0);
  await engine.prepare({from:pair.to,to:pair.from,bidirectional:true});
  assert.equal(engine.prepared.translator,seen.models[1]);
  assert.equal(seen.models.length,2);
  await engine.prepare({...pair,bidirectional:false});
  assert.equal(engine.prepared.bidirectional,true);
  assert.equal(engine.prepared.translator,seen.models[0]);
  assert.ok(seen.models.every(model=>!model.destroyed));
  assert.equal(seen.models.length,2);
  await engine.prepare({ ...pair, to:'fr-FR' });
  assert.ok(seen.models.slice(0,2).every(model=>model.destroyed));
  await engine.dispose();
});

test('missing reverse language blocks downloads and capture, including misreported successful installation', async () => {
  const { engine, seen, Speech, Translator } = fixture();
  Speech.available = async ({langs}) => langs[0] === pair.from ? 'downloadable' : 'unavailable';
  await assert.rejects(engine.prepare(conversation), /zh-CN → en-US/);
  Speech.available = async ({langs}) => langs[0] === pair.from ? 'available' : 'downloadable';
  Translator.availability = async ({sourceLanguage}) => sourceLanguage === 'zh' ? 'unavailable' : 'available';
  await assert.rejects(engine.prepare(conversation),/zh-CN → en-US.*本机翻译/);
  assert.equal(seen.installs.length,0);
  assert.equal(seen.models.length,0);
  Translator.availability = async () => 'available';
  await assert.rejects(engine.prepare(conversation),/未安装完成/);
  assert.deepEqual([...seen.installs[0].langs],[pair.to]);
  assert.ok(seen.models.every(model=>model.destroyed));
  assert.equal(engine.prepared,null);
  await assert.rejects(engine.start('both'), /准备语言/);
  assert.equal(seen.events.length,0);
  await engine.dispose();
});

test('each track supports both languages and a delayed English sentence never blocks Chinese', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(conversation);
  const late = Promise.withResolvers();
  seen.models[0].translate = text => { assert.equal(text,'Time?'); return late.promise; };
  seen.models[1].translate = async text => { assert.equal(text,'三点。'); return 'Three.'; };
  await engine.start('both');
  const [system, systemZh, micEn, mic] = seen.starts;
  assert.equal(system.track,seen.devices[0].getAudioTracks()[0]);
  assert.equal(mic.track,seen.devices[1].getAudioTracks()[0]);
  assert.equal(seen.gains.length,0);
  assert.deepEqual(seen.starts.map(s=>s.lang),[pair.from,pair.to,pair.from,pair.to]);
  assert.equal(system.track,systemZh.track);
  assert.equal(mic.track,micEn.track);
  system.result('Time?',true);
  mic.result('三点。',true);
  await delay(480);
  assert.equal(seen.lines.length,3);
  const [first,second,reverse] = seen.lines;
  assert.notEqual(first.id,second.id);
  assert.equal(reverse.id,second.id);
  assert.deepEqual([reverse.channel,reverse.from,reverse.to,reverse.translation],['mic',pair.to,pair.from,'Three.']);
  late.resolve('几点？');
  await engine.stop();
  const forward = seen.lines.at(-1);
  assert.equal(first.id,forward.id);
  assert.deepEqual([forward.channel,forward.from,forward.to,forward.translation],['system',pair.from,pair.to,'几点？']);
  assert.ok(seen.devices.every(s=>s.getTracks().every(t=>t.readyState === 'ended')));
  await engine.dispose();
  assert.ok(seen.models.every(m=>m.destroyed));
});

test('both sources change direction per sentence with no chooser, and save only one winning candidate per utterance', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  seen.models[0].translate = async text => 'zh:' + text;
  seen.models[1].translate = async text => 'en:' + text;
  await engine.start('both');
  const [sysEn,sysZh,micEn,micZh] = seen.starts;
  sysEn.result('way come',false,0,.1);
  sysZh.result('欢迎大家。',false,0,.93);
  sysEn.result('way come',true,0,.2);
  sysZh.result('欢迎大家。',true,0,.96);
  micZh.result('嗨哦',true,0,.05);
  micEn.result('Hello',true,0,.97);
  sysEn.result('Welcome',true,1,.89);
  sysZh.result('微孔',true,1,.15);
  micEn.result('she she',true,1,.10);
  micZh.result('谢谢',true,1,.98);
  await engine.stop();
  const finals = seen.lines.filter(row=>row.final && row.translation);
  assert.equal(finals.length,4);
  assert.equal(new Set(finals.map(row=>row.id)).size,4);
  assert.equal(seen.lines[0].id,finals.find(row=>row.original==='欢迎大家。').id);
  assert.deepEqual(finals.filter(r=>r.channel==='system').map(r=>r.translation).sort(),['zh:Welcome','en:欢迎大家。'].sort());
  assert.deepEqual(finals.filter(r=>r.channel==='mic').map(r=>r.translation).sort(),['en:谢谢','zh:Hello'].sort());
  assert.deepEqual(seen.events,['system','mic']);
  assert.equal(seen.starts.length,4);
  assert.equal(seen.errors.length,0);
  await engine.dispose();
});

test('a lone microphone or display can change language without manual action, including adjacent turns', async () => {
  for (const source of ['mic','system']) {
    const {engine,seen} = fixture();
    await engine.prepare(pair);
    await engine.start(source);
    const [en,zh] = seen.starts;
    en.onspeechstart();
    en.result('Ready?',true);
    zh.onspeechstart();
    zh.result('好了。',true);
    assert.deepEqual(seen.events,[source]);
    assert.equal(en.track,zh.track);
    await engine.stop();
    const finalized = seen.lines.filter(row=>row.translation);
    assert.deepEqual(finalized.map(row=>[row.channel,row.from,row.to]),
      [[source,pair.from,pair.to],[source,pair.to,pair.from]]);
    await engine.start(source);
    assert.deepEqual(seen.starts.slice(2).map(s=>s.lang),[pair.from,pair.to]);
    await engine.dispose();
  }
});

test('recognition concurrency failure is explicit, releases every device and permits a retry', async () => {
  for (const [source,limit,reason] of [['mic',1,/两种语言/],['system',1,/两种语言/],['both',2,/两个声音来源/],['both',3,/两个声音来源/]]) {
    const {engine,seen,Speech} = fixture();
    const start = Speech.prototype.start;
    Speech.prototype.start = function(track) {
      if (seen.starts.length === limit) throw new DOMException('Busy','InvalidStateError');
      start.call(this,track);
    };
    await engine.prepare(pair);
    await assert.rejects(engine.start(source),reason);
    assert.ok(seen.devices.every(s=>s.getTracks().every(t=>t.readyState === 'ended')));
    assert.equal(engine.run,null);
    Speech.prototype.start = start;
    await engine.start('mic');
    assert.deepEqual(seen.starts.slice(-2).map(s=>s.lang),[pair.from,pair.to]);
    await engine.dispose();
  }
});

test('stop waits for asynchronous last results and ignores callbacks after a new run', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  const [old,other] = seen.starts;
  old.stop = () => {};
  other.stop = () => {};
  old.result('first draft',false,0,.4);
  const close = engine.stop();
  assert.equal(engine.stop(), close);
  other.result('你好，明天见。',true,0,.98);
  old.onend();
  other.onend();
  await close;
  assert.equal(seen.lines.at(-1).original,'你好，明天见。');
  assert.equal(seen.lines.at(-1).from,'zh-CN');
  assert.equal(seen.lines.at(-1).final,true);
  assert.equal(new Set(seen.lines.map(l=>l.id)).size,1);
  assert.equal(engine.run,null);
  assert.equal(seen.devices[0].getAudioTracks()[0].readyState,'ended');
  await engine.start('system');
  const count = seen.lines.length;
  old.result('too late',true,1);
  other.onerror({error:'network'});
  assert.equal(seen.lines.length,count);
  assert.equal(seen.errors.length,0);
  await engine.dispose();
});

test('reverse ASR interruption identifies the failed device and only a model error invalidates prepared packs', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(conversation);
  await engine.start('both');
  seen.starts[3].onerror({error:'language-not-supported'});
  await turn();
  assert.equal(engine.run,null);
  assert.equal(engine.prepared,null);
  assert.match(seen.errors[0],/麦克风.*无法识别/);
  assert.doesNotMatch(seen.errors[0],/同时识别/);
  assert.ok(seen.models.every(m=>m.destroyed));
  await engine.prepare(conversation);
  await engine.start('both');
  seen.starts[4].onerror({error:'aborted'});
  await turn();
  assert.match(seen.errors[1],/电脑声音.*两个声音来源/);
  assert.equal(engine.run,null);
  assert.equal(engine.prepared.bidirectional,true);
  await engine.dispose();
});

test('empty translation warns once and preserves the original without blocking the other direction', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(conversation);
  seen.models[1].translate = async () => ' ';
  await engine.start('both');
  seen.starts[0].result('Yes',true);
  seen.starts[3].result('好',true);
  await engine.stop();
  assert.equal(seen.lines.filter(row=>row.channel==='mic' && row.original==='好' && !row.translation).length,1);
  assert.equal(seen.lines.filter(row=>row.channel==='system' && row.translation).length,1);
  assert.equal(seen.states.filter(status=>status.includes('已保留原文')).length,1);
  await engine.dispose();
});

test('screen chooser gets a fresh focus controller before each request and tolerates unsupported focus settings', async () => {
  const {engine,seen,env} = fixture();
  env.CaptureController = class { setFocusBehavior(value) { this.behavior = value; } };
  await engine.prepare(conversation);
  const pending = engine.start('both');
  const first = seen.display.controller;
  assert.equal(first.behavior,'no-focus-change');
  assert.deepEqual(seen.events,['system']);
  await pending;
  await engine.stop();
  await engine.start('system');
  assert.notEqual(seen.display.controller,first);
  assert.equal(seen.display.controller.behavior,'no-focus-change');
  await engine.stop();
  env.CaptureController = class { setFocusBehavior() { throw Error('unsupported option'); } };
  await engine.start('system');
  assert.equal('controller' in seen.display,false);
  await engine.dispose();
});

test('local meeting quality when installed, otherwise continuous dictation; punctuation when available', async () => {
  for (const meeting of [true,false]) {
    const {engine,seen,Speech} = fixture();
    Speech.prototype.quality = 'command';
    Speech.prototype.unspokenPunctuation = false;
    let installed = false;
    Speech.available = async options => {
      seen.checks.push(options);
      assert.equal(options.processLocally,true);
      if (options.quality === 'conversation') return meeting ? 'available' : 'downloadable';
      if (options.quality !== 'dictation') return 'unavailable';
      return installed ? 'available' : 'downloadable';
    };
    Speech.install = async options => {
      seen.installs.push(options);
      assert.equal(options.quality,'dictation');
      assert.deepEqual([...options.langs],[pair.from,pair.to]);
      installed = true;
      return true;
    };
    await engine.prepare(pair);
    await engine.start('both');
    assert.equal(seen.installs.length,meeting ? 0 : 1);
    assert.equal(seen.starts.length,4);
    assert.ok(seen.starts.every(s=>s.unspokenPunctuation && s.quality === (meeting ? 'conversation' : 'dictation')));
    await engine.dispose();
  }
});

test('wrong recognizer script, mixed terms and Chinese/Japanese overlap respect the utterance', async () => {
  for (const [from,to,text,source] of [
    ['en-US','zh-CN','请把 AI 模型放到 Windows 上。','zh-CN'],
    ['zh-CN','en-US','Could you please send 微信 messages tomorrow?','en-US'],
    ['zh-CN','ja-JP','会議は明日です。','ja-JP'],
    ['ja-JP','zh-CN','東京大学','ja-JP'],
    ['ko-KR','zh-CN','새로운 회의 시간은 10시입니다.','ko-KR'],
    ['zh-CN','en-US','API','zh-CN']
  ]) {
    const {engine,seen} = fixture();
    await engine.prepare({from,to});
    await engine.start('mic');
    seen.starts[0].result(text,true);
    await engine.stop();
    const row = seen.lines.at(-1);
    assert.equal(row.from,source);
    assert.equal(row.to,source === from ? to : from);
    assert.equal(row.original,text);
    assert.ok(row.translation);
    await engine.dispose();
  }
});

test('installed detector corrects identical text in a shared script, cancels stale translation and is released', async () => {
  const {engine,seen,env} = fixture();
  let destroyed = false;
  const sentence = 'Le rendez-vous est fixé à quinze heures.';
  const detector = {
    async detect(text) {
      assert.equal(text,sentence);
      return [{detectedLanguage:'fr',confidence:.97}];
    },
    destroy() { destroyed = true; }
  };
  env.LanguageDetector = {availability:async ()=>'available',create:async ()=>detector};
  await engine.prepare({...pair,to:'fr-FR'});
  const late = Promise.withResolvers();
  let provisional;
  seen.models[0].translate = (_, {signal}) => { provisional = signal; return late.promise; };
  seen.models[1].translate = async () => 'The meeting is set for 3 p.m.';
  await engine.start('mic');
  const [en] = seen.starts;
  en.result(sentence,false);
  await delay(255);
  en.result(sentence,true);
  await engine.stop();
  assert.equal(provisional.aborted,true);
  late.resolve('stale');
  await turn();
  const last = seen.lines.at(-1);
  assert.equal(last.from,'fr-FR');
  assert.equal(last.to,pair.from);
  assert.equal(last.translation,'The meeting is set for 3 p.m.');
  assert.equal(last.final,true);
  assert.equal(last.id,seen.lines[0].id);
  assert.equal(seen.states.some(s=>s.includes('已保留原文')),false);
  await engine.dispose();
  assert.equal(destroyed,true);
});

test('a detector is not downloaded and unavailable, stalled or weak detection never blocks final captions', async () => {
  for (const state of ['downloadable','throws','pending','low']) {
    const {engine,seen,env} = fixture();
    let created = false;
    env.LanguageDetector = {
      availability:async ()=>state === 'downloadable' ? state : 'available',
      async create() {
        created = true;
        return {
          async detect() {
            if (state === 'throws') throw Error('unavailable');
            if (state === 'pending') return new Promise(()=>{});
            return [{detectedLanguage:'fr',confidence:.46}];
          },
          destroy() {}
        };
      }
    };
    await engine.prepare({...pair,to:'fr-FR'});
    assert.equal(created,state !== 'downloadable');
    await engine.start('system');
    seen.starts[0].result('Welcome to the meeting.',true);
    await engine.stop();
    const last = seen.lines.at(-1);
    assert.equal(last.from,pair.from);
    assert.ok(last.final && last.translation);
    await engine.dispose();
  }
});

test('late identical alternative is ignored, while a deliberate repetition or separate source is preserved', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('both');
  const [systemEn,systemZh,micEn] = seen.starts;
  systemEn.result('Hello.',true);
  micEn.result('Hello.',true);
  await delay(475);
  systemZh.result('hello！',true);
  systemEn.result('Hello.',true,1);
  await engine.stop();
  const translated = seen.lines.filter(r=>r.translation);
  assert.deepEqual(translated.map(r=>r.channel).sort(),['mic','system','system']);
  assert.equal(new Set(translated.map(r=>r.id)).size,3);
  assert.equal(seen.translated.length,3);
  await engine.dispose();
});

test('one recognizer ending does not turn a late peer final into a second caption', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  const [en,zh] = seen.starts;
  en.result('The next meeting is on Monday',false,0,.96);
  zh.result('没听',false,0,.1);
  en.onend();
  await delay(480);
  zh.result('没听',true,0,.15);
  await engine.stop();
  assert.equal(new Set(seen.lines.map(r=>r.id)).size,1);
  assert.equal(seen.lines.at(-1).original,'The next meeting is on Monday');
  assert.ok(seen.lines.at(-1).translation);
  await engine.dispose();
});

test('an interim edit followed by an identical final still preempts a stalled older draft', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  const pending = Promise.withResolvers();
  let old;
  seen.models[0].translate = (text, {signal}) => {
    if (text === 'confirmed') return Promise.resolve('已确认');
    old = signal;
    return pending.promise;
  };
  await engine.start('mic');
  const [en] = seen.starts;
  en.result('confirm');
  await delay(250);
  en.result('confirmed');
  en.result('confirmed',true);
  await engine.stop();
  assert.equal(old.aborted,true);
  assert.equal(seen.lines.at(-1).translation,'已确认');
  pending.resolve('迟到');
  await engine.dispose();
});

test('an empty final retains the last valid interim and does not swallow the next sentence', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  const [en] = seen.starts;
  en.result('The meeting starts at 3:45.',false,0,.95);
  en.result('   ',true);
  en.result('Do not cancel order 4827.',true,1,.96);
  await engine.stop();
  const translated = seen.lines.filter(r=>r.final && r.translation);
  assert.deepEqual(translated.map(row=>row.original),['The meeting starts at 3:45.','Do not cancel order 4827.']);
  await engine.dispose();
});

test('delayed language detection commits the sentences on one source in speaking order', async () => {
  const {engine,seen,env} = fixture();
  const pending = Promise.withResolvers();
  const first = 'The first sentence.';
  const second = 'The second sentence.';
  const result = [{detectedLanguage:'en',confidence:.95}];
  env.LanguageDetector = {
    availability:async ()=>'available',
    create:async ()=>({
      async detect(text) { return text === first ? pending.promise : result; },
      destroy() {}
    })
  };
  await engine.prepare({...pair,to:'fr-FR'});
  await engine.start('system');
  const [en,fr] = seen.starts;
  en.result(first,true,0,.95);
  fr.result(first,true,0,.2);
  en.result(second,true,1,.95);
  fr.result(second,true,1,.2);
  const close = engine.stop();
  await turn();
  pending.resolve(result);
  await close;
  assert.deepEqual(seen.lines.filter(r=>r.translation).map(r=>r.original),[first,second]);
  await engine.dispose();
});

test('restore missing clock punctuation only for a time of day, never an ID or quantity', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  const [en,zh] = seen.starts;
  const values = ['The meeting starts at 330 tomorrow afternoon.', 'Meet at 1120 AM.', 'Flight 1230', 'Budget was 330 this morning.'];
  for (const [i,text] of values.entries()) {
    en.result(text,true,i,.97);
    zh.result(text,true,i,.2);
  }
  await engine.stop();
  const results = seen.lines.filter(r=>r.translation).map(r=>r.original);
  assert.deepEqual(results,['The meeting starts at 3:30 tomorrow afternoon.', 'Meet at 11:20 AM.',...values.slice(2)]);
  await engine.dispose();
});

test('a late correction after the other language finalized cannot drop a negation', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('mic');
  const [en,zh] = seen.starts;
  en.result('Please cancel the meeting.',false,0,.91);
  zh.result('取消',true,0,.15);
  await delay(480);
  assert.ok(seen.lines.every(row => !row.final));
  en.result('Please do not cancel the meeting.',true,0,.98);
  await engine.stop();
  assert.equal(new Set(seen.lines.map(row=>row.id)).size,1);
  assert.equal(seen.lines.at(-1).translation,'译Please do not cancel the meeting.');
  assert.equal(seen.lines.at(-1).final,true);
  await engine.dispose();
});

test('a shrinking results list revokes a draft, aborts its translation and permits reusing that index', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  const late = Promise.withResolvers();
  let signal;
  seen.models[0].translate = (text, options) => {
    if (text !== 'discard') return Promise.resolve('译'+text);
    signal = options.signal;
    return late.promise;
  };
  await engine.start('mic');
  const [en] = seen.starts;
  en.result('discard');
  await delay(250);
  en.onresult({resultIndex:0,results:[]});
  assert.ok(signal.aborted);
  assert.ok(seen.lines.at(-1).withdrawn);
  assert.equal(seen.lines.at(-1).id,seen.lines[0].id);
  en.result('replacement',true);
  late.resolve('过期');
  await engine.stop();
  assert.ok(seen.lines.every(r=>r.translation !== '过期'));
  assert.deepEqual(seen.lines.filter(r=>r.final && r.translation).map(r=>r.original),['replacement']);
  await engine.dispose();
});

test('withdrawal leaves the peer intact and a lone revoked draft is absent after stop', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('both');
  const [en,zh,mic] = seen.starts;
  en.result('draft',false,0,.98);
  zh.result('明天见。',true,0,.7);
  mic.result('noise');
  for (const rec of [en,mic]) rec.onresult({resultIndex:0,results:[]});
  await engine.stop();
  assert.deepEqual(seen.lines.filter(r=>r.final && r.translation).map(r=>r.original),['明天见。']);
  assert.equal(seen.lines.filter(r=>r.withdrawn).length,1);
  await engine.dispose();
});

test('interleaved recognition bursts pair once per sentence instead of stealing the next sentence', async () => {
  for (const reverse of [false,true]) {
    const {engine,seen} = fixture();
    await engine.prepare(pair);
    await engine.start('system');
    const [en,zh] = seen.starts;
    const events = [
      () => { en.result('Where is the station?',true,0,.99); en.result('thought so',true,1,.08); },
      () => { zh.result('未知',true,0,.15); zh.result('车站在前面。',true,1,.97); }
    ];
    if (reverse) events.reverse();
    events.forEach(fn=>fn());
    await engine.stop();
    const rows = seen.lines.filter(r=>r.final && r.translation);
    assert.deepEqual(rows.map(r=>r.original),['Where is the station?','车站在前面。']);
    assert.deepEqual(rows.map(r=>r.from),['en-US','zh-CN']);
    await engine.dispose();
  }
});

test('separate audio time ranges on a continuous track are two turns without speechstart', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('system');
  const [en,zh] = seen.starts;
  for (const [rec,transcript,start,end] of [[en,'Really?',0,800],[zh,'真的。',900,1500]]) {
    const result = Object.assign([{transcript,confidence:1}],{audioStartTime:start,audioEndTime:end,isFinal:true});
    rec.onresult({resultIndex:0,results:[result]});
  }
  await engine.stop();
  assert.deepEqual(seen.lines.filter(r=>r.final && r.translation).map(r=>r.original),['Really?','真的。']);
  await engine.dispose();
});

test('constant SODA confidence uses text quality in both directions regardless of arrival or preset order', async () => {
  for (const reverse of [false,true]) {
    for (const alternate of [false,true]) {
      const {engine,seen} = fixture();
      await engine.prepare(alternate ? {from:pair.to,to:pair.from} : pair);
      await engine.start('mic');
      const [en,zh] = alternate ? [...seen.starts].reverse() : seen.starts;
      const samples = [
        ['Do not cancel order 4827.','动物 开搜 我的'],
        ['she she she','请将文件放在桌上。']
      ];
      samples.forEach(([a,b],i) => {
        const events = [()=>en.result(a,true,i,1),()=>zh.result(b,true,i,1)];
        if (reverse) events.reverse();
        events.forEach(fn=>fn());
      });
      await engine.stop();
      assert.deepEqual(seen.lines.filter(r=>r.final && r.translation).map(r=>r.original).sort(),
        [samples[0][0],samples[1][1]].sort());
      await engine.dispose();
    }
  }
});

test('start awaits all real listeners and buffers an early result until the session exists', async () => {
  const {engine,seen,Speech} = fixture();
  Speech.prototype.start = function() { seen.starts.push(this); };
  await engine.prepare(pair);
  let ready = false;
  const opening = engine.start('both').then(()=>{ ready = true; });
  await turn();
  const [a,b,c,d] = seen.starts;
  a.onstart();
  b.result('第一句。',false);
  c.onstart();
  await turn();
  assert.equal(ready,false);
  assert.equal(seen.lines.length,0);
  assert.ok(!seen.states.includes('正在本机识别…'));
  d.onstart();
  await opening;
  await delay(15);
  assert.equal(ready,true);
  assert.equal(seen.lines[0].original,'第一句。');
  await engine.dispose();
});

test('a silent, interrupted or cancelled startup cannot stay live or leak either audio capture', async () => {
  for (const reason of ['timeout','error','cancel','end']) {
    const {engine,seen,Speech,env} = fixture();
    Speech.prototype.start = function() { seen.starts.push(this); };
    env.setTimeout = (fn,ms) => setTimeout(fn,ms === 10000 ? 15 : ms);
    await engine.prepare(pair);
    const opening = assert.rejects(engine.start('both'), reason === 'cancel' ? {name:'AbortError'} :
      reason === 'error' ? /本机识别权限/ : /启动本机识别/);
    await turn();
    const [a,b] = seen.starts;
    a.onstart();
    if (reason === 'error') b.onerror({error:'not-allowed'});
    if (reason === 'cancel') await engine.stop();
    if (reason === 'end') b.onend();
    await opening;
    b.onstart();
    assert.equal(engine.run,null);
    assert.ok(!seen.states.includes('正在本机识别…'));
    assert.ok(seen.devices.every(s => s.getTracks().every(t => t.readyState === 'ended')));
    assert.equal(seen.contexts[0].state,'closed');
    await engine.dispose();
  }
});

test('unsupported optional conversation quality falls back to local dictation', async () => {
  const {engine,seen,Speech} = fixture();
  Speech.prototype.quality = 'command';
  Speech.available = async ({quality,processLocally}) => {
    assert.ok(processLocally);
    if (quality === 'conversation') throw new DOMException('', 'NotSupportedError');
    assert.equal(quality,'dictation');
    return 'available';
  };
  await engine.prepare(pair);
  await engine.start('mic');
  assert.ok(seen.starts.every(rec => rec.processLocally && rec.quality === 'dictation'));
  await engine.dispose();
});

test('Chrome with experimental engines disabled uses the ordinary local pack on every input', async () => {
  const {engine,seen,Speech} = fixture();
  Speech.prototype.quality = 'command';
  let installed = false;
  Speech.available = async options => {
    seen.checks.push(options);
    assert.equal(options.processLocally,true);
    if (options.quality && options.quality !== 'command') return 'unavailable';
    return installed || options.langs[0] === 'en-US' ? 'available' : 'downloadable';
  };
  Speech.install = async options => {
    assert.equal(options.processLocally,true);
    assert.equal(options.quality,'command');
    assert.deepEqual([...options.langs],['zh-CN']);
    seen.installs.push(options);
    installed = true;
    return true;
  };
  await engine.prepare(pair);
  assert.equal(seen.installs.length,1);
  assert.equal(seen.events.length,0);
  await engine.start('both');
  assert.equal(seen.starts.length,4);
  for (const rec of seen.starts) {
    assert.ok(rec.processLocally && rec.continuous && rec.interimResults);
    assert.equal(rec.quality,'command');
  }
  const [en,zh] = seen.starts;
  en.onspeechstart();
  en.result('Ready?',true);
  zh.onspeechstart();
  zh.result('准备好了。',true);
  await engine.stop();
  assert.deepEqual(seen.lines.filter(r=>r.translation).map(r=>r.from),['en-US','zh-CN']);
  await engine.dispose();
});

test('prefer installed quality across both languages, then download the best supported backend', async () => {
  for (const [states,expected,downloads] of [
    [['available','available','available','available'],'conversation',0],
    [['downloadable','available','available','available'],'dictation',0],
    [['downloadable','downloadable','available','available'],'command',0],
    [['downloadable','downloadable','downloadable','available'],undefined,0],
    [['downloadable','downloadable','downloadable','downloadable'],'dictation',1],
    [['downloadable','unavailable','downloadable','downloadable'],'command',1],
    [['downloadable','unavailable','unavailable','downloadable'],undefined,1],
    [['downloadable','unavailable','unavailable','unavailable'],'conversation',1]
  ]) {
    const {engine,seen,Speech} = fixture();
    Speech.prototype.quality = 'browser-default';
    const options = ['conversation','dictation','command',undefined];
    Speech.available = async plan => {
      assert.equal(plan.processLocally,true);
      if (plan.quality === undefined) assert.ok(!('quality' in plan));
      return states[options.indexOf(plan.quality)];
    };
    Speech.install = async plan => {
      seen.installs.push(plan);
      assert.equal(plan.quality,expected);
      assert.equal(plan.processLocally,true);
      assert.deepEqual([...plan.langs],[pair.from,pair.to]);
      states[options.indexOf(plan.quality)] = 'available';
      return true;
    };
    await engine.prepare(pair);
    assert.equal(seen.installs.length,downloads);
    await engine.start('mic');
    assert.ok(seen.starts.every(rec=>rec.quality === (expected || 'browser-default') && rec.processLocally));
    await engine.dispose();
  }
});

test('unsupported quality values skip to browser default, permission refusal never triggers alternative installs', async () => {
  const {engine,seen,Speech} = fixture();
  Speech.prototype.quality = 'browser-default';
  Speech.available = async options => {
    if ('quality' in options) throw new TypeError('unknown enum');
    return 'available';
  };
  await engine.prepare(pair);
  assert.equal(engine.prepared.quality,undefined);
  Speech.available = async () => { throw new DOMException('', 'NotAllowedError'); };
  await assert.rejects(engine.prepare({...pair,to:'fr-FR'}),/允许 Chrome/);
  assert.equal(seen.installs.length,0);
  assert.equal(seen.events.length,0);
  await engine.dispose();
});

test('continuous Chrome dictation separates turns after silence even when the first draft index is reused', async () => {
  const {engine,seen,env} = fixture();
  let tick, time = 0;
  env.performance = {now:()=>time};
  env.setInterval = fn=>{tick=fn;};
  await engine.prepare(pair);
  await engine.start('both');
  const [systemEn,systemZh,micEn,micZh] = seen.starts;
  tick();
  systemEn.result('ching',false,0,1);
  systemZh.result('请 不 要 取 消 会 议。',true,0,1);
  micEn.result('Please do not cancel the meeting',false,0,1);
  micZh.result('打',false,0,1);
  time = 2200;
  tick();
  systemEn.result('Please do not cancel the meeting',false,0,1);
  micEn.result('Please do not cancel the meeting',true,0,1);
  micZh.result('请 不 要 取 消 会 议。',true,0,1);
  await engine.stop();
  const rows = new Map();
  for (const row of seen.lines) {
    if (row.withdrawn) rows.delete(row.id);
    else rows.set(row.id,row);
  }
  assert.equal(rows.size,4);
  for (const kind of ['mic','system']) {
    const actual = [...rows.values()].filter(r=>r.channel === kind);
    const expected = ['Please do not cancel the meeting','请不要取消会议。'];
    if (kind === 'system') expected.reverse();
    assert.deepEqual(actual.map(r=>r.original),expected);
    assert.ok(actual.every(r=>r.final && r.translation === '译'+r.original));
  }
  await engine.dispose();
});

test('SODA character spaces are removed without merging English words or numbers', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(pair);
  await engine.start('system');
  seen.starts[1].result('请 参 加 Open AI 组 的 第 3 次 会 议 。',true,0,1);
  await engine.stop();
  assert.equal(seen.lines.at(-1).original,'请参加 Open AI 组的第 3 次会议。');
  await engine.dispose();
});

test('SODA cumulative transcripts across a silence keep both speakers without the other model’s repeated suffix', async () => {
  const {engine,seen,env} = fixture();
  let tick, time = 0;
  env.performance = {now:()=>time};
  env.setInterval = fn => { tick = fn; };
  await engine.prepare(pair);
  await engine.start('both');
  const [computerEn,computerZh,micEn,micZh] = seen.starts;
  // One result index throughout, including a trailing English word that the
  // Chinese engine first spells letter by letter. Finals lag by several seconds.
  function voice(at) { time = at; tick(); }
  voice(1500);
  micEn.result('Please do not',false,0,1);
  computerZh.result('请 不 要',false,0,1);
  voice(2200);
  computerZh.result('请 不 要 更 改 预 算',false,0,1);
  micEn.result('Please do not change the budget',false,0,1);
  voice(3100);
  micZh.result('B u d g e t',false,0,1);
  micZh.result('Budget',false,0,1);
  voice(5400);
  computerEn.result('Please do',false,0,1);
  micZh.result('Budget 请 不',false,0,1);
  micZh.result('Budget， 请 不 要 更 改',false,0,1);
  voice(6100);
  micEn.result('Please do not change the budget.',true,0,1);
  computerEn.result('Please do not change the budget',false,0,1);
  computerZh.result('请 不 要 更 改 预 算 b u d g',false,0,1);
  voice(6800);
  computerZh.result('请 不 要 更 改 预 算 budget',false,0,1);
  micZh.result('Budget 请 不 要 更 改 预 算',false,0,1);
  time = 11000;
  computerEn.result('Please do not change the budget.',true,0,1);
  computerZh.result('请 不 要 更 改 预 算 budget。',true,0,1);
  micZh.result('Budget 请 不 要 更 改 预 算。',true,0,1);
  await engine.stop();
  const rows = new Map();
  for (const row of seen.lines) {
    if (row.withdrawn) rows.delete(row.id);
    else rows.set(row.id,row);
  }
  assert.equal(rows.size,4);
  const byInput = kind => [...rows.values()].filter(row => row.channel === kind).map(r=>r.original);
  assert.deepEqual(byInput('mic'),['Please do not change the budget.','请不要更改预算。']);
  assert.deepEqual(byInput('system'),['请不要更改预算','Please do not change the budget.']);
  assert.ok([...rows.values()].every(r=>r.final && r.translation === '译'+r.original));
  await engine.dispose();
});

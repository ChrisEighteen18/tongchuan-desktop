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
  await assert.rejects(engine.prepare(pair), /原文语言/);
  Speech.available = async () => 'downloadable';
  await assert.rejects(engine.prepare(pair), /未安装完成/);
  assert.equal(seen.installs[0].processLocally, true);
  assert.equal(seen.events.length, 0);
  assert.equal(seen.starts.length, 0);
  await engine.dispose();
});

test('download requires successful local recheck, no translator for transcription-only', async () => {
  const { engine, seen, Speech, env } = fixture();
  let installed = false;
  Speech.available = async options => {
    assert.equal(options.processLocally,true);
    assert.equal(options.langs[0], 'en-US');
    return installed ? 'available' : 'downloadable';
  };
  Speech.install = async () => (installed = true);
  delete env.Translator;
  await engine.prepare({ ...pair, to: 'en-GB' });
  await engine.start('mic');
  seen.starts[0].result(' Hello ', true);
  assert.equal(seen.lines[0].original, 'Hello');
  assert.equal(seen.lines[0].translation, '');
  assert.equal(seen.models.length, 0);
  await engine.dispose();
});

test('direct click opens display picker; both tracks mix, no video retained, live power and pause/restart reuse translator', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(pair);
  assert.equal(seen.events.length, 0);
  assert.equal(seen.languagePair.targetLanguage, 'zh');
  const started = engine.start('both');
  assert.deepEqual(seen.events, ['system']);
  await started;
  assert.deepEqual(seen.events, ['system','mic']);
  assert.equal(seen.display.systemAudio, 'include');
  assert.equal(seen.microphone.video, false);
  assert.equal(seen.devices[0].getVideoTracks()[0].readyState, 'ended');
  assert.deepEqual(seen.gains.map(x=>x.gain.value), [0.5,0.5]);
  assert.equal(seen.starts[0].track, seen.contexts[0].mix.stream.getAudioTracks()[0]);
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
  seen.starts[1].result('hello', true);
  await engine.stop();
  assert.equal(seen.models.length, 1);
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
  Translator.create = () => late.promise;
  const prep = assert.rejects(engine.prepare(pair), { name: 'AbortError' });
  await turn();
  await engine.prepare({ from:'en-US',to:'en-US' });
  await prep;
  let destroyed = false;
  late.resolve({ destroy() { destroyed = true; } });
  await turn();
  assert.equal(destroyed, true);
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
  assert.equal(seen.starts[1].track, first.track);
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
  assert.equal(seen.starts.length,1);
  const late = Promise.withResolvers();
  seen.models[0].translate = () => late.promise;
  await engine.start('mic');
  seen.starts[1].result('old',true);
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
  await assert.rejects(engine.prepare(pair), /仅转写/);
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
  await engine.prepare(pair);
  assert.ok(seen.models.slice(0,2).every(model=>model.destroyed));
  await assert.rejects(engine.swapDirections(),/双向/);
  await engine.dispose();
});

test('missing reverse language blocks downloads and capture, including misreported successful installation', async () => {
  const { engine, seen, Speech, Translator } = fixture();
  Speech.available = async ({langs}) => langs[0] === pair.from ? 'downloadable' : 'unavailable';
  await assert.rejects(engine.prepare(conversation), /zh-CN → en-US/);
  Speech.available = async ({langs}) => langs[0] === pair.from ? 'available' : 'downloadable';
  Translator.availability = async ({sourceLanguage}) => sourceLanguage === 'zh' ? 'unavailable' : 'available';
  await assert.rejects(engine.prepare(conversation),/单向翻译/);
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

test('same language in conversation mode requires one local ASR model and no translation', async () => {
  const { engine, seen, env } = fixture();
  delete env.Translator;
  await engine.prepare({...conversation,to:pair.from});
  assert.equal(seen.checks.length,1);
  assert.equal(engine.prepared.bidirectional,false);
  await engine.start('both');
  assert.equal(seen.starts.length,1);
  seen.starts[0].result('original',true);
  await assert.rejects(engine.swapDirections(),/双向/);
  await engine.stop();
  assert.equal(seen.lines[0].channel,'both');
  assert.equal(seen.lines[0].from,seen.lines[0].to);
  assert.equal(seen.lines[0].translation,'');
  await engine.dispose();
});

test('two independent tracks use opposite recognizers and a delayed English sentence never blocks Chinese', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(conversation);
  const late = Promise.withResolvers();
  seen.models[0].translate = text => { assert.equal(text,'Time?'); return late.promise; };
  seen.models[1].translate = async text => { assert.equal(text,'三点。'); return 'Three.'; };
  await engine.start('both');
  const [system, mic] = seen.starts;
  assert.equal(system.track,seen.devices[0].getAudioTracks()[0]);
  assert.equal(mic.track,seen.devices[1].getAudioTracks()[0]);
  assert.equal(seen.gains.length,0);
  assert.deepEqual([system.lang,mic.lang],[pair.from,pair.to]);
  system.result('Time?',true);
  mic.result('三点。',true);
  await turn();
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

test('swap both directions without a new chooser, finalize partials and reject stale recognizer callbacks', async () => {
  const { engine, seen } = fixture();
  await engine.prepare(conversation);
  seen.models[0].translate = async text => 'zh:' + text;
  seen.models[1].translate = async text => 'en:' + text;
  await engine.start('both');
  const [a,b] = seen.starts;
  a.result('Welcome');
  b.result('谢谢');
  const swap = engine.swapDirections();
  await assert.rejects(engine.swapDirections(),/等待/);
  const direction = await swap;
  assert.equal(direction.from,pair.to);
  assert.equal(engine.reversed,true);
  assert.equal(engine.prepared.to,pair.from);
  assert.deepEqual(seen.events,['system','mic']);
  assert.deepEqual(seen.starts.map(s=>s.lang),[pair.from,pair.to,pair.to,pair.from]);
  const [c,d] = seen.starts.slice(2);
  assert.equal(c.track,a.track);
  assert.equal(d.track,b.track);
  a.result('ignored',true);
  b.result('忽略',true);
  b.onerror({error:'network'});
  c.result('换向',true);
  d.result('Yes',true);
  await engine.stop();
  const finals = seen.lines.filter(row=>row.final && row.translation);
  assert.equal(finals.length,4);
  assert.equal(new Set(finals.map(row=>row.id)).size,4);
  assert.deepEqual(finals.map(row=>row.translation).sort(),['zh:Welcome','zh:Yes','en:谢谢','en:换向'].sort());
  assert.equal(seen.errors.length,0);
  await engine.start('both');
  assert.deepEqual(seen.starts.slice(-2).map(s=>s.lang),[pair.to,pair.from]);
  await engine.stop();
  await engine.dispose();
});

test('a single microphone or display can change language live or while paused without changing devices', async () => {
  for (const source of ['mic','system']) {
    const {engine,seen} = fixture();
    await engine.prepare(conversation);
    await engine.start(source);
    seen.starts[0].result('Ready?',true);
    await engine.swapDirections();
    seen.starts[1].result('好了。',true);
    assert.deepEqual(seen.events,[source]);
    assert.equal(seen.starts[0].track,seen.starts[1].track);
    await engine.stop();
    const finalized = seen.lines.filter(row=>row.translation);
    assert.deepEqual(finalized.map(row=>[row.channel,row.from,row.to]),
      [[source,pair.from,pair.to],[source,pair.to,pair.from]]);
    await engine.swapDirections();
    assert.equal(engine.reversed,false);
    await engine.start(source);
    assert.equal(seen.starts[2].lang,pair.from);
    await engine.dispose();
  }
});

test('concurrent recognition unavailable releases both devices and returns a usable single-source option', async () => {
  const {engine,seen,Speech} = fixture();
  const start = Speech.prototype.start;
  Speech.prototype.start = function(track) {
    if (seen.starts.length === 1) throw new DOMException('Busy','InvalidStateError');
    start.call(this,track);
  };
  await engine.prepare(conversation);
  await assert.rejects(engine.start('both'),/单个声音来源/);
  assert.ok(seen.devices.every(s=>s.getTracks().every(t=>t.readyState === 'ended')));
  assert.equal(engine.run,null);
  Speech.prototype.start = start;
  await engine.start('mic');
  await engine.swapDirections();
  assert.equal(seen.starts.at(-1).lang,pair.to);
  await engine.dispose();
});

test('swap startup error rolls back without changing prepared languages and failed rollback shuts down', async () => {
  const {engine,seen,Speech} = fixture();
  await engine.prepare(conversation);
  await engine.start('mic');
  const start = Speech.prototype.start;
  Speech.prototype.start = function(track) {
    if (this.lang === pair.to) throw Error('temporary failure');
    start.call(this,track);
  };
  await assert.rejects(engine.swapDirections(),/已恢复原方向/);
  assert.equal(seen.starts.at(-1).lang,pair.from);
  assert.equal(engine.prepared.from,pair.from);
  assert.equal(engine.reversed,false);
  assert.equal(seen.errors.length,0);
  Speech.prototype.start = () => { throw Error('failure'); };
  await assert.rejects(engine.swapDirections(),/本机识别/);
  await turn();
  assert.equal(engine.run,null);
  assert.equal(seen.errors.length,1);
  assert.ok(seen.devices.every(s=>s.getTracks().every(t=>t.readyState === 'ended')));
  await engine.dispose();
});

test('stop interrupts a pending language change and cannot restart recording', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(conversation);
  await engine.start('mic');
  const first = seen.starts[0];
  first.stop = () => {};
  const swap = assert.rejects(engine.swapDirections(),{name:'AbortError'});
  const stop = engine.stop();
  first.onend();
  await Promise.all([swap,stop]);
  assert.equal(seen.starts.length,1);
  assert.equal(engine.prepared.from,pair.from);
  assert.equal(engine.run,null);
  assert.equal(seen.devices[0].getAudioTracks()[0].readyState,'ended');
  await engine.dispose();
});

test('reverse ASR interruption identifies the failed device and only a model error invalidates prepared packs', async () => {
  const {engine,seen} = fixture();
  await engine.prepare(conversation);
  await engine.start('both');
  seen.starts[1].onerror({error:'language-not-supported'});
  await turn();
  assert.equal(engine.run,null);
  assert.equal(engine.prepared,null);
  assert.match(seen.errors[0],/麦克风.*无法识别/);
  assert.doesNotMatch(seen.errors[0],/同时识别/);
  assert.ok(seen.models.every(m=>m.destroyed));
  await engine.prepare(conversation);
  await engine.start('both');
  seen.starts[2].onerror({error:'aborted'});
  await turn();
  assert.match(seen.errors[1],/电脑声音.*单个声音来源/);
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
  seen.starts[1].result('好',true);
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

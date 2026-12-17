'use strict';

// Optional integration suite: Node 22+ with jsdom 22.1.0 available on NODE_PATH.
// No browser, network requests, microphone, captured recordings or real account data.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { webcrypto } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { setTimeout: sleep } = require('node:timers/promises');
const { JSDOM, VirtualConsole } = require('jsdom');
const memoryDB = require('./memory-db.cjs');
const { mockDevices } = require('./engine-fixture.cjs');

const source = file => readFileSync(join(__dirname,'../src',file), 'utf8');
async function waitFor(check, message) {
  for (let i=0; i<500; i++) {
    if (check()) return;
    await sleep(10);
  }
  assert.fail(message);
}

async function boot(t, devices) {
  const errors = [], calls = [], downloads = [];
  const console = new VirtualConsole();
  console.on('jsdomError', e => errors.push(e.message));
  const dom = new JSDOM(source('index.html'), {
    runScripts:'outside-only', url:'https://local.invalid/', virtualConsole:console
  });
  let pip, callbacks;
  const w = dom.window, doc = w.document;
  t.after(() => {
    w.dispatchEvent(new w.Event('pagehide'));
    pip?.close();
    w.close();
    assert.deepEqual(errors, []);
  });
  const $ = id => doc.getElementById(id);
  const q = selector => doc.querySelector(selector);
  const click = id => {
    assert.ok($(id), id + ' missing');
    assert.equal($(id).disabled, false, id + ' disabled');
    $(id).click();
  };
  w.HTMLDialogElement.prototype.showModal = function(){ this.open = true; };
  w.HTMLDialogElement.prototype.close = function(){ this.open = false; this.onclose?.(); };
  w.focus = () => {};
  w.URL.createObjectURL = blob => {
    downloads.push({blob});
    return 'blob:mock';
  };
  w.HTMLAnchorElement.prototype.click = function(){ downloads.at(-1).name = this.download; };
  w.documentPictureInPicture = {requestWindow: async () => {
    pip = new JSDOM('<body></body>',{virtualConsole:console}).window;
    pip.scrollTo = () => {};
    return pip;
  }};
  if (devices) {
    Object.assign(w, { SpeechRecognition:devices.Speech, Translator:devices.Translator,
      AudioContext:devices.AudioContext, AbortController });
    Object.defineProperty(w.navigator, 'mediaDevices', {value:devices.media});
    w.eval(source('engine.js'));
  } else w.LiveEngine = class {
    constructor(c){ callbacks = c; }
    async prepare(pair) { calls.push('prepare'); this.prepared = pair; callbacks.status('就绪'); }
    async start(s, testing) {
      assert.ok(testing || this.prepared);
      calls.push(testing ? 'test' : 'start');
      callbacks.status('连接中');
      callbacks.level(s, 0.13);
    }
    async stop(){ calls.push('stop'); }
    dispose(){}
  };
  Object.defineProperty(w, 'crypto', {value:webcrypto});
  Object.assign(w, {TextEncoder,TextDecoder,indexedDB:memoryDB()});
  const style = doc.createElement('style');
  style.textContent = source('style.css');
  doc.head.append(style);
  w.eval(source('store.js'));
  w.eval(source('locale.js'));
  w.eval(source('app.js'));
  await waitFor(() => !!q('#recent .empty'), 'home failed to initialize');
  const submit = async () => {
    click('confirmDialog');
    await waitFor(() => !$('confirmDialog').disabled, 'submit did not finish');
  };
  const launch = async () => {
    q('.scene[data-source=mic]').click();
    click('test');
    await sleep(0);
    click('test');
    await sleep(0);
    assert.match($('testText').textContent,/检测到声音/);
    click('launch');
    await sleep(0);
    assert.match($('launch').textContent,/开始同传/);
    click('launch');
    await sleep(0);
    assert.equal($('room').hidden,false);
    assert.equal($('home').hidden,true);
    assert.deepEqual(calls,['test','stop','prepare','start']);
  };
  const line = (id, original, translation, final = true) => callbacks.line({id,original,translation,final});
  const clickPip = id => pip.document.getElementById(id).click();
  return {w,doc,$,q,click,submit,launch,line,clickPip,callbacks,downloads,pip:id=>pip.document.getElementById(id)};
}

test('实际页面、真存储与模拟音频交互，覆盖中断、悬浮、搜索、导出及账号隔离', async t => {
  const {w,doc,$,q,click,submit,launch,line,clickPip,callbacks,downloads,pip} = await boot(t);
  assert.equal(doc.querySelectorAll('.scene[aria-pressed=true]').length,1);
  await launch();
  const input = '<img src=x onerror=alert(1)>';
  line('a',input,'',false);
  line('a',input,'你好');
  assert.equal($('transcript').querySelectorAll('article').length,1);
  assert.equal(q('#transcript img'),null);
  assert.equal(q('#transcript .original').textContent,input);
  click('openPip');
  await sleep(0);
  assert.equal(pip('tr').textContent,'你好');
  clickPip('lock');
  assert.ok(pip('pause').disabled && pip('end').disabled);
  clickPip('hide');
  assert.ok(pip('tools').hidden);
  clickPip('captions');
  assert.ok(!pip('tools').hidden);
  clickPip('lock');
  clickPip('mode');
  assert.equal(pip('org').textContent,'');
  clickPip('pause');
  await waitFor(() => w.indexedDB.tables.get('records').size === 1, 'checkpoint not persisted');
  assert.equal($('roomTitle').textContent,'同传已暂停');
  click('pause');
  await sleep(0);
  callbacks.error('连接中断');
  await sleep(0);
  assert.equal($('roomStatus').textContent,'连接中断');
  click('pause');
  await sleep(0);
  line('b','Hello','您好');
  click('end');
  await submit();
  assert.equal($('recordActions').hidden,false);
  const guest = new w.LiveStore();
  assert.equal((await guest.list())[0].lines.length,2);
  click('rename');
  q('#dialogContent textarea').value='安全测试';
  await submit();
  assert.equal($('roomTitle').textContent,'安全测试');
  click('export');
  await submit();
  assert.equal(downloads.at(-1).name,'安全测试.txt');
  assert.ok(downloads.at(-1).blob.size > 20);
  click('back');
  $('search').value='Hello';
  $('search').dispatchEvent(new w.Event('input'));
  assert.equal($('records').querySelectorAll('.record').length,1);
  click('accountButton');
  q('#dialogContent .sheet button:last-child').click();
  const [account,pass,confirm] = $('dialogContent').querySelectorAll('input');
  account.value='someone@example.net';
  pass.value=confirm.value='passwordX';
  await submit();
  assert.equal($('profileName').textContent,account.value);
  assert.ok(q('#recent .empty'));
  click('accountButton');
  await submit();
  assert.equal($('profileName').textContent,'登录 / 注册');
  q('#recent .record').click();
  assert.equal($('roomTitle').textContent,'安全测试');
  click('delete');
  await submit();
  assert.equal((await guest.list()).length,0);
});

test('磁盘满时保留当前内容，导出 TXT 备份后可重试保存', async t => {
  const {w,$,click,submit,launch,line,downloads} = await boot(t);
  await launch();
  line('test','Data is safe','数据已保留');
  w.indexedDB.quota();
  click('end');
  await submit();
  assert.ok($('dialog').open);
  assert.match($('dialogError').textContent,/保存失败/);
  click('backup');
  assert.match(downloads[0].name,/\.txt$/);
  await submit();
  assert.ok(!$('dialog').open);
  assert.equal((await new w.LiveStore().list())[0].lines[0].translation,'数据已保留');
});

test('真实页面、引擎、加密存储串联，模拟电脑和麦克风各自中英文自动互译及暂停恢复', async t => {
  const devices = mockDevices();
  const {seen} = devices;
  const {w,$,q,click,submit,clickPip,pip} = await boot(t,devices);
  q('.scene[data-source=both]').click();
  $('from').value='zh-CN';
  $('from').dispatchEvent(new w.Event('change'));
  assert.equal($('to').value,'en-US');
  assert.match($('directionHint').textContent,/自动识别，双向互译/);
  click('launch');
  await waitFor(() => $('launch').textContent === '开始同传','models not ready');
  assert.equal(seen.events.length,0,'preparing language requested microphone access');
  assert.equal(seen.models.length,2);
  const translated = [];
  for (const model of seen.models) {
    model.translate = async text => {
      translated.push([model.options.sourceLanguage,model.options.targetLanguage,text]);
      return ({'你好':'Hello','Good morning':'早上好','Meeting':'会议','谢谢':'Thanks'})[text];
    };
  }
  click('launch');
  await waitFor(() => !$('room').hidden,'meeting did not start');
  assert.deepEqual(seen.starts.map(s => s.lang),['zh-CN','en-US','zh-CN','en-US']);
  assert.equal(seen.starts[0].track,seen.devices[0].getAudioTracks()[0]);
  assert.equal(seen.starts[1].track,seen.devices[0].getAudioTracks()[0]);
  assert.equal(seen.starts[2].track,seen.devices[1].getAudioTracks()[0]);
  assert.equal(seen.starts[3].track,seen.devices[1].getAudioTracks()[0]);
  assert.match($('roomMeta').textContent,/简体中文 ↔ 英语/);
  seen.starts[0].result('你好',true);
  seen.starts[3].result('Good morning',true);
  await waitFor(() => $('transcript').textContent.includes('早上好'),'reverse translation missing');
  assert.match($('transcript').textContent,/电脑声音简体中文 → 英语你好Hello/);
  assert.match($('transcript').textContent,/麦克风英语 → 简体中文Good morning早上好/);
  assert.deepEqual(translated,[['zh','en','你好'],['en','zh','Good morning']]);
  click('openPip');
  await sleep(0);
  assert.equal(pip('tr').textContent,'早上好');
  assert.doesNotMatch(pip('tools').textContent,/麦克风|电脑声音/);
  assert.equal(pip('swap'),null);
  assert.deepEqual(seen.events,['system','mic']);
  seen.starts[1].onspeechstart?.();
  seen.starts[1].result('Meeting',true);
  await waitFor(() => pip('tr').textContent === '会议','floating did not update');
  click('pause');
  await waitFor(() => $('roomTitle').textContent === '同传已暂停','did not pause');
  assert.ok(seen.devices.every(d=>d.getAudioTracks()[0].readyState === 'ended'));
  click('pause');
  await waitFor(() => $('roomTitle').textContent === '正在同传','did not resume');
  assert.deepEqual(seen.starts.slice(4).map(r => r.lang),['zh-CN','en-US','zh-CN','en-US']);
  seen.starts[6].result('谢谢',true);
  click('end');
  await submit();
  const record = (await new w.LiveStore().list())[0];
  assert.equal(record.bidirectional,true);
  assert.equal(record.lines.length,4);
  const text = w.LiveStore.export(record);
  assert.match(text,/zh-CN ↔ en-US/);
  assert.match(text,/麦克风 · en-US → zh-CN\] Good morning\n早上好/);
  assert.match(text,/麦克风 · zh-CN → en-US\] 谢谢\nThanks/);
  assert.equal($('from').value,'zh-CN');
  assert.equal($('to').value,'en-US');
});

test('共享内容已选但麦克风授权未完成时可以取消，迟到许可马上释放', async t => {
  const devices = mockDevices();
  const {seen,media} = devices;
  const pending = Promise.withResolvers();
  const original = media.getUserMedia;
  let requested = false;
  media.getUserMedia = () => { requested = true; return pending.promise; };
  const {$,q,click} = await boot(t,devices);
  q('.scene[data-source=both]').click();
  click('launch');
  await waitFor(() => $('launch').textContent === '开始同传','models not ready');
  click('launch');
  await waitFor(() => requested,'microphone was not requested');
  assert.equal($('launch').textContent,'取消启动');
  click('launch');
  await waitFor(() => $('launch').textContent === '开始同传','cancel did not reset home');
  assert.match($('prepareStatus').textContent,/已取消/);
  assert.equal(seen.devices[0].getAudioTracks()[0].readyState,'ended');
  const late = await original();
  pending.resolve(late);
  await sleep(0);
  assert.equal(late.getAudioTracks()[0].readyState,'ended');
  assert.equal(seen.starts.length,0);
  media.getUserMedia = original;
  click('launch');
  await waitFor(() => !$('room').hidden,'retry did not start');
  assert.equal(seen.starts.length,4);
});

test('画中画暂停后返回主窗口重新授权，等待共享和重新准备语言均可取消', async t => {
  const devices = mockDevices();
  const {seen,media,Speech} = devices;
  const {w,doc,$,click,clickPip,pip} = await boot(t,devices);
  let focus = 0;
  w.focus = () => focus++;
  click('launch');
  await waitFor(() => $('launch').textContent === '开始同传','models not ready');
  click('launch');
  await waitFor(() => !$('room').hidden,'meeting did not start');
  seen.starts[0].result('Testing.',true);
  click('openPip');
  await sleep(0);
  clickPip('pause');
  await waitFor(() => $('roomTitle').textContent === '同传已暂停','did not pause');
  assert.match(pip('pause').title,/返回主窗口/);
  clickPip('pause');
  assert.equal(focus,1);
  assert.equal(doc.activeElement,$('pause'));
  assert.equal($('openPip').textContent,'悬浮字幕');
  assert.match($('roomStatus').textContent,/勾选共享音频/);
  assert.deepEqual(seen.events,['system'],'PiP must not request display sharing for a background window');
  const pending = Promise.withResolvers();
  const original = media.getDisplayMedia;
  media.getDisplayMedia = () => pending.promise;
  click('pause');
  assert.equal($('pause').textContent,'取消启动');
  click('pause');
  await waitFor(() => $('pause').textContent === '继续','resume cancellation failed');
  assert.equal($('roomTitle').textContent,'同传已暂停');
  const late = await original();
  pending.resolve(late);
  await sleep(0);
  assert.ok(late.getTracks().every(track=>track.readyState === 'ended'));
  media.getDisplayMedia = original;
  click('pause');
  await waitFor(() => $('roomTitle').textContent === '正在同传','retry did not resume');
  seen.starts.at(-1).onerror({error:'language-not-supported'});
  await waitFor(() => $('pause').textContent === '准备语言','invalid ASR model did not trigger preparation');
  const pack = Promise.withResolvers();
  Speech.available = () => pack.promise;
  click('pause');
  assert.equal($('pause').textContent,'取消准备');
  click('pause');
  await waitFor(() => $('pause').textContent === '准备语言','preparation cancellation failed');
  assert.match($('roomStatus').textContent,/已取消准备/);
  assert.equal($('end').disabled,false);
  assert.match($('transcript').textContent,/Testing/);
  pack.resolve('available');
  await sleep(0);
  assert.equal($('pause').textContent,'准备语言');
});

test('实际样式和七种界面语言下，字幕与用户标题始终保留原文', async t => {
  const {w,doc,$,q,click,submit,launch,line,pip} = await boot(t);
  const locale = $('ui-language');
  assert.equal(locale.options.length,7);
  const setLocale = async code => {
    locale.value = code;
    locale.dispatchEvent(new w.Event('change'));
    await sleep(0);
    assert.equal(w.LingoLocale.lang,code);
    assert.equal(doc.documentElement.lang,w.LingoLocale.locale);
  };
  assert.equal(w.getComputedStyle(q('.scenes')).display,'grid');
  assert.equal(w.getComputedStyle($('room')).display,'none');
  for (const code of ['en','ja','de','fr','es','it','zh']) {
    await setLocale(code);
    assert.equal($('launch').textContent,w.LingoLocale.t('准备语言'));
    assert.equal($('directionHint').textContent,w.LingoLocale.t('自动识别，双向互译'));
    assert.equal(q('[data-source="mic"] strong').textContent,w.LingoLocale.t('麦克风'));
    if (code !== 'zh') assert.doesNotMatch($('sourceHint').textContent,/翻译电脑/);
  }
  await launch();
  line('test','电脑声音','设置');
  await setLocale('en');
  assert.equal(q('#transcript .original').textContent,'电脑声音');
  assert.equal(q('#transcript .translation').textContent,'设置');
  assert.equal(q('#transcript .mark').title,w.LingoLocale.t('标记字幕'));
  q('#transcript .mark').click();
  click('openPip');
  await sleep(0);
  assert.equal(pip('org').textContent,'电脑声音');
  assert.equal(pip('tr').textContent,'设置');
  assert.equal(pip('mode').textContent,w.LingoLocale.t('双语'));
  click('end');
  await submit();
  click('rename');
  q('#dialogContent textarea').value='同传记录';
  await submit();
  await setLocale('de');
  assert.equal($('roomTitle').textContent,'同传记录');
  assert.equal(q('#recent .title').textContent,'同传记录');
  assert.equal(q('#records .record').title,'同传记录');
  assert.equal(q('#records .record').getAttribute('aria-label'),'同传记录');
  click('rename');
  const manual = '首行\n' + '多行内容'.repeat(130) + '\n末行';
  const editor = q('#dialogContent textarea');
  assert.equal(editor.hasAttribute('maxlength'),false);
  editor.value = manual;
  await submit();
  const [record] = await new w.LiveStore().list();
  assert.equal(record.title,manual);
  assert.equal(record.lines[0].marked,true);
  assert.equal(record.customTitle,true);
  assert.equal(w.getComputedStyle($('roomTitle')).whiteSpace,'pre-wrap');
  assert.equal(w.getComputedStyle(q('#records .title')).whiteSpace,'pre-wrap');
  assert.equal($('roomTitle').textContent,manual);
  assert.equal(q('#recent .title').textContent,manual);
  assert.match(w.LiveStore.export(record),/★/);
});

for (const source of ['system','mic']) {
  test(source + ' 单个来源自动修正首次识别并连续互译，悬浮窗和持久化的方向一致', async t => {
    const devices = mockDevices();
    const {seen} = devices;
    const {w,doc,$,q,click,submit,pip} = await boot(t,devices);
    q('.scene[data-source=' + source + ']').click();
    click('launch');
    await waitFor(() => $('launch').textContent === '开始同传','did not prepare');
    for (const model of seen.models) model.translate = async text =>
      ({'新产品周五发布。':'The new product launches Friday.', 'Which region?':'哪个地区？'})[text] || '...';
    click('launch');
    await waitFor(() => !$('room').hidden,'did not start');
    click('openPip');
    await sleep(0);
    const [en,zh] = seen.starts;
    assert.deepEqual(seen.events,[source]);
    assert.equal(en.track,zh.track);
    en.result('We',false,0,.12);
    assert.equal(q('.utterance .original').lang,'en-US');
    q('.utterance .mark').click();
    zh.result('新产品周五发布。',true,0,.97);
    en.result('Week',true,0,.14);
    await waitFor(() => pip('tr').textContent === 'The new product launches Friday.','candidate correction missing');
    assert.equal(pip('tr').lang,'en-US');
    assert.equal(q('.utterance .original').lang,'zh-CN');
    assert.equal(q('.utterance .direction').textContent,'简体中文 → 英语');
    assert.equal(q('.utterance .mark').getAttribute('aria-pressed'),'true');
    en.onspeechstart?.();
    en.result('Which region?',true,1,.98);
    zh.result('威',true,1,.14);
    await waitFor(() => pip('tr').textContent === '哪个地区？','reverse direction missing');
    assert.equal(pip('tr').lang,'zh-CN');
    assert.equal(doc.querySelectorAll('.utterance').length,2);
    click('end');
    await submit();
    const [record] = await new w.LiveStore().list();
    assert.equal(record.lines.length,2);
    assert.equal(record.lines[0].marked,true);
    assert.equal(record.lines[0].translation,'The new product launches Friday.');
    assert.equal(record.lines[1].translation,'哪个地区？');
    assert.equal(record.lines[0].from,'zh-CN');
    assert.equal(record.lines[1].from,'en-US');
    assert.deepEqual(seen.events,[source]);
  });
}

test('等待两路语言识别就绪，保留首句，撤回后悬浮窗和记录只显示有效内容', async t => {
  const devices = mockDevices();
  const {seen,Speech} = devices;
  Speech.prototype.start = function() { seen.starts.push(this); };
  const {w,$,q,click,pip,submit} = await boot(t,devices);
  q('.scene[data-source=mic]').click();
  click('launch');
  await waitFor(()=>$('launch').textContent === '开始同传','models not ready');
  click('launch');
  await waitFor(()=>seen.starts.length === 2,'listeners not started');
  const [en,zh] = seen.starts;
  en.result('Hello',false);
  await sleep(5);
  assert.ok($('room').hidden);
  zh.onstart();
  await waitFor(()=>!!q('.utterance .original'),'first result lost while starting');
  assert.equal(q('.utterance .original').textContent,'Hello');
  en.result('Hello everyone.',true,0,.94);
  zh.result('噪音',true,0,.15);
  await waitFor(() => q('.utterance .translation').textContent === '译Hello everyone.','missing final text');
  click('openPip');
  await sleep(0);
  en.result('draft',false,1);
  await waitFor(()=>pip('tr').textContent === '译draft','draft not displayed');
  en.onresult({resultIndex:1,results:[{isFinal:true}]});
  assert.equal(pip('tr').textContent,'译Hello everyone.');
  assert.doesNotMatch($('transcript').textContent,/draft/);
  click('end');
  await submit();
  const [record] = await new w.LiveStore().list();
  assert.equal(record.lines.length,1);
  assert.equal(record.lines[0].original,'Hello everyone.');
  assert.doesNotMatch(w.LiveStore.export(record),/draft/);
});

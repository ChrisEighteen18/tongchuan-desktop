'use strict';
// Offline interaction smoke tests. Execute the actual scripts and index.html
// in a fresh vm for each test. No window, device, network or IndexedDB access.
const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { createContext, runInContext } = require('node:vm');
const { webcrypto } = require('node:crypto');
const source = name => readFileSync(join(__dirname, '../src', name), 'utf8');
const html = source('index.html');
const script = source('app.js');
const turn = () => new Promise(resolve => setImmediate(resolve));

// Small subset of the DOM used by this page. Unknown selectors fail loudly,
// so UI changes cannot cause a passing test by silently selecting nothing.
const camel = key => key.replace(/-([a-z])/g, (_, c) => c.toUpperCase());
class Node {
  constructor(tag) {
    this.tag = tag;
    this.children = [];
    this.dataset = {};
    this.attrs = {};
    this.style = {setProperty(k, v) { this[k] = v; }};
    this.listeners = {};
    this.id = this.className = this.value = this.text = '';
    this.hidden = this.disabled = this.open = false;
    this.scrollHeight = this.scrollTop = this.clientHeight = 0;
  }
  get firstChild() { return this.children[0]; }
  get lastChild() { return this.children.at(-1); }
  get lastElementChild() { return this.lastChild; }
  get textContent() { return this.text + this.children.map(x => x.textContent).join(''); }
  set textContent(text) { this.replaceChildren(); this.text = String(text ?? ''); }
  get classList() {
    const set = new Set(this.className.split(/\s+/).filter(Boolean));
    const toggle = (key, value = !set.has(key)) => {
      if (value) set.add(key); else set.delete(key);
      this.className = [...set].join(' ');
      return value;
    };
    return {contains: key => set.has(key), toggle, add: k => toggle(k,true), remove: k => toggle(k,false)};
  }
  setAttribute(key, value) {
    if (key.startsWith('data-')) this.dataset[camel(key.slice(5))] = String(value);
    else if (key === 'class') this.className = String(value);
    else if (['id','type','value'].includes(key)) this[key] = String(value);
    else if (['hidden','disabled'].includes(key)) this[key] = true;
    this.attrs[key] = String(value);
  }
  getAttribute(k) { return k.startsWith('data-') ? this.dataset[camel(k.slice(5))] : this.attrs[k]; }
  removeAttribute(k) { delete this.attrs[k]; }
  matches(selector) {
    if (selector.startsWith('.')) return this.classList.contains(selector.slice(1));
    if (selector.startsWith('#')) return this.id === selector.slice(1);
    const m = /^([\w-]+)?(?:\[([\w-]+)(?:="([^"]+)")?\])?$/.exec(selector);
    assert(m, 'Unsupported DOM test selector ' + selector);
    return (!m[1] || m[1] === this.tag) && (!m[2] || (m[3] === undefined
      ? this.getAttribute(m[2]) !== undefined : this.getAttribute(m[2]) === m[3]));
  }
  querySelectorAll(selector) {
    const find = (root, s) => root.children.flatMap(el =>
      [...(el.matches(s) ? [el] : []), ...find(el, s)]);
    return selector.split(',').flatMap(part => part.trim().split(/\s+/).reduce(
      (nodes, s) => nodes.flatMap(el => find(el, s)), [this]));
  }
  querySelector(s) { return this.querySelectorAll(s)[0] ?? null; }
  append(...nodes) { for (const el of nodes) { el.parent = this; this.children.push(el); } }
  add(option) { this.append(option); }
  replaceChildren(...nodes) { this.children = []; this.text = ''; this.append(...nodes); }
  replaceWith(...nodes) {
    nodes.forEach(el => el.parent = this.parent);
    this.parent.children.splice(this.parent.children.indexOf(this), 1, ...nodes);
  }
  remove() { this.replaceWith(); }
  click() { this.onclick?.(); }
  focus() {}
  select() {}
  showModal() { this.open = true; }
  close() { this.open = false; this.onclose?.(); }
  addEventListener(key, fn) { this.listeners[key] = fn; }
}
function documentFrom(text) {
  const doc = new Node('document'), stack = [doc];
  // Treat self-contained hardware illustrations as decorative (not interactive).
  text = text.replace(/<svg\b[^>]*>[\s\S]*?<\/svg>/g, '<svg/>');
  for (const [token, tag, attrs] of text.matchAll(/<\/?([\w-]+)([^>]*)>|[^<]+/g)) {
    if (!tag) { if (token.trim()) stack.at(-1).text += token.trim(); continue; }
    if (token.startsWith('</')) { assert.equal(stack.pop().tag, tag); continue; }
    const n = new Node(tag);
    for (const [, key, val] of attrs.matchAll(/([\w-]+)(?:="([^"]*)")?/g)) n.setAttribute(key, val ?? '');
    stack.at(-1).append(n);
    if (!token.endsWith('/>') && !['meta','link','input','img','br','hr'].includes(tag)) stack.push(n);
  }
  assert.equal(stack.length, 1, 'Unclosed element in index.html');
  doc.getElementById = id => doc.querySelector('#' + id);
  doc.createElement = tag => new Node(tag);
  doc.createElementNS = (_, tag) => new Node(tag);
  doc.body = doc.querySelector('body');
  doc.head = doc.querySelector('head');
  doc.documentElement = doc.querySelector('html');
  return doc;
}
async function fire(node, type = 'click', value) {
  assert(node, 'Missing event target');
  assert(!node.disabled, 'Disabled ' + (node.id || node.tag));
  if (value !== undefined) node.value = value;
  const handler = node['on' + type] || node.listeners[type];
  assert.equal(typeof handler, 'function', 'Missing ' + type + ' handler on ' + (node.id || node.tag));
  await handler.call(node, {target:node, currentTarget:node, preventDefault() {}});
  await turn();
}

async function boot({real = false, missing = false, preferences = null} = {}) {
  const document = documentFrom(html);
  const state = {starts:[], saves:new Map(), downloads:[], prepared:null, now:0};
  const by = id => document.getElementById(id);
  const query = s => document.querySelector(s);
  const click = id => fire(by(id));
  const submit = () => fire(by('dialogForm'), 'submit');
  const timers = new Map();
  function schedule(fn, delay) { const id = Symbol(); timers.set(id, {fn, delay}); return id; }
  const win = new Node('window');
  const context = createContext(Object.assign(win, {
    window:win, document, navigator:{}, crypto:webcrypto, TextEncoder, TextDecoder,
    DOMException, AbortController, Blob, structuredClone, performance:{now: () => state.now},
    URL:{createObjectURL: blob => { state.downloads.push(blob); return 'blob:test'; }, revokeObjectURL() {}},
    localStorage:{getItem: () => preferences, setItem: (_, v) => { state.preferences = JSON.parse(v); }},
    setTimeout:schedule, setInterval:schedule, clearInterval:id => timers.delete(id), clearTimeout:id => timers.delete(id),
    Option:function(text, value) { return Object.assign(new Node('option'), {textContent:text, value}); }
  }));
  if (!missing) {
    for (const name of ['engine.js','store.js']) runInContext(source(name), context, {filename:name});
    if (!real) {
      const Store = win.LiveStore;
      win.LiveStore = class {
        account = '';
        async list() { return Array.from(state.saves.values()); }
        async login(user, password, create) { state.login = [user,password,create]; this.account = user; }
        logout() { this.account = ''; }
        async save(item) {
          if (state.full) throw Error('测试配额不足');
          state.saves.set(item.id, structuredClone(item));
        }
        async remove(id) { state.saves.delete(id); }
        static suggestTitle(item) { return item.lines[0]?.original || ''; }
        static refineTitle(item) { return state.refine?.(item); }
        static export(...args) { return Store.export(...args); }
      };
      win.LiveEngine = class {
        constructor(callbacks) { state.emit = callbacks; }
        async prepare(pair) { state.prepared = this.prepared = pair; }
        async start(source, testing = false) {
          state.starts.push([source,testing]);
          if (state.denied) throw Error('未获得分享许可。');
          if (state.evicted) { this.prepared = null; throw Error('请重新准备语言。'); }
          this.run = true;
        }
        async stop() { state.stops = (state.stops || 0) + 1; this.run = false; }
        dispose() { state.disposed = true; }
      };
    }
  }
  runInContext(script, context, {filename:'app.js', timeout:3000});
  await turn();
  return {document, win, by, query, click, submit, timers, state};
}

test('HTML IDs, local script order, form controls and all buttons are connected', async () => {
  const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map(m => m[1]);
  assert.equal(ids.length, new Set(ids).size, 'Duplicate HTML ID');
  assert.deepEqual([...html.matchAll(/<script src="([^"]+)" defer>/g)].map(m => m[1]), ['engine.js','store.js','locale.js','app.js']);
  for (const [, id] of script.matchAll(/(?:\$|setLabel|say|setupMeters)\(['"]([\w-]+)['"]/g))
    assert(ids.includes(id) || id === 'backup', 'Missing static ID: ' + id);
  assert.doesNotMatch(html + script, /再次同传|切换方向|建议.{0,3}耳机|音诺|aimeeting|双路|充值|积分|套餐|共享时长|专业同传/);
  assert.equal((html.match(/<a\s/g) || []).length,0);
  const {document, by} = await boot();
  for (const b of document.querySelectorAll('button')) {
    const handler = b.type === 'submit' ? by('dialogForm').onsubmit : b.onclick;
    assert.equal(typeof handler, 'function', 'Unbound button ' + (b.id || b.textContent));
  }
  // locale.js owns this select and is exercised in a browser DOM in flow.cjs.
  for (const el of document.querySelectorAll('input,select').filter(el => el.id !== 'ui-language'))
    assert.equal(typeof (el.oninput || el.onchange), 'function', 'Unbound field ' + el.id);
  assert.equal(document.querySelectorAll('i[data-icon]').length, 0);
});

test('Home initializes without permissions, bogus preferences, demo records or captions', async () => {
  const {document, state, by, click, query} = await boot({preferences:'{"from":"oops","source":"__proto__","size":87}'});
  assert.deepEqual(document.querySelectorAll('.page').filter(p => !p.hidden).map(p => p.id), ['home']);
  assert.equal(by('from').value, 'en-US');
  assert.equal(by('to').value, 'zh-CN');
  assert.equal(by('from').children.length, 8);
  assert.equal(by('defaultSource').value, 'system');
  assert.equal(query('[data-source="system"]').getAttribute('aria-pressed'), 'true');
  assert.match(by('sourceHint').textContent, /不开启麦克风/);
  assert.equal(by('launch').textContent, '准备语言');
  assert.equal(by('transcript').textContent, '');
  assert.match(by('recent').textContent, /结束同传后/);
  assert.equal(query('.record'), null);
  assert.equal(state.prepared, null);
  await fire(by('from'), 'change', 'zh-CN');
  assert.equal(by('from').value, 'zh-CN');
  assert.equal(by('to').value, 'en-US');
  await fire(by('to'), 'change', 'zh-CN');
  assert.equal(by('from').value, 'en-US');
  assert.match(by('directionHint').textContent, /自动识别，双向互译/);
  await fire(query('[data-page="settings"]'));
  assert(!by('settings').hidden);
  await fire(by('defaultSource'), 'change', 'mic');
  assert.equal(state.preferences.source, 'mic');
  await fire(query('#settings [data-mode="translated"]'));
  assert(query('.sample .original').hidden);
  await fire(query('#settings [data-size-options]').lastChild);
  assert.equal(state.preferences.size, 24);
  await fire(query('[data-page="history"]'));
  assert(!by('history').hidden);
  assert.match(by('records').textContent, /结束同传后/);
  await fire(query('[data-page="help"]'));
  assert(!by('help').hidden);
  assert.deepEqual(state.starts, []);
});

test('Real engine and store surface missing APIs; incomplete files cannot start', async () => {
  const real = await boot({real:true});
  assert.match(real.by('toast').textContent, /安全存储/);
  await real.click('launch');
  assert.match(real.by('prepareStatus').textContent, /Chrome|支持/);
  assert.equal(real.by('launch').disabled, false);
  await real.click('test');
  assert.match(real.by('testText').textContent, /音频设备接口/);
  assert(real.by('testLevels').hidden);
  const missing = await boot({missing:true});
  assert(missing.by('launch').disabled && missing.by('test').disabled);
  assert.match(missing.by('prepareStatus').textContent, /不完整/);
});

test('Login requires a password, registration validates confirmation and logout resets profile', async () => {
  const {by, state, click, submit} = await boot();
  await click('accountButton');
  assert(by('dialog').open);
  const fields = () => by('dialogContent').querySelectorAll('input');
  assert(fields()[1].required && fields()[1].type === 'password');
  fields()[0].value = 'user@example.com';
  await fire(by('dialogContent').querySelector('.sheet').lastChild);
  const [name, pass, confirm] = fields();
  assert.equal(name.value, 'user@example.com');
  assert(pass.required && confirm.required && confirm.type === 'password');
  pass.value = 'test-fixture';
  confirm.value = 'test';
  await submit();
  assert.match(by('dialogError').textContent, /不一致/);
  assert.equal(state.login, undefined);
  confirm.value = pass.value;
  await submit();
  assert.deepEqual(state.login, ['user@example.com','test-fixture',true]);
  assert(!by('dialog').open && !pass.value && !confirm.value);
  assert.equal(by('profileName').textContent, 'user@example.com');
  await click('accountButton');
  await submit();
  assert.equal(by('accountName').textContent, '访客');
});

test('Audio check, permission denial and retry clear busy states without making recordings', async () => {
  const {state, query, click, by} = await boot();
  await fire(query('[data-source="both"]'));
  await click('test');
  assert.deepEqual(state.starts, [['both',true]]);
  assert.equal(by('testLevels').querySelectorAll('meter').length, 2);
  state.emit.level('mic',0.75);
  assert.equal(by('testLevels').querySelectorAll('meter')[1].value, 0.75);
  assert(by('launch').disabled && by('from').disabled);
  await click('test');
  assert.equal(state.stops, 1);
  assert(by('testLevels').hidden && !by('launch').disabled);
  assert.match(by('testText').textContent,/未检测到电脑声音/);
  assert.doesNotMatch(by('testText').textContent,/麦克风/);
  await click('launch');
  assert.equal(state.prepared.from, 'en-US');
  assert.equal(state.starts.length, 1, 'Preparing languages opened a device');
  state.denied = true;
  await click('launch');
  assert.match(by('prepareStatus').textContent, /未获得/);
  assert(!by('launch').disabled && !by('home').hidden && by('room').hidden);
  state.denied = false;
  await click('launch');
  assert.equal(by('roomTitle').textContent, '正在同传');
  await fire(query('[data-page="history"]'));
  assert(by('history').hidden);
  await click('end');
  await click('cancelDialog');
  assert(!by('room').hidden && !by('controls').hidden);
  await click('end');
  await fire(by('dialogForm'), 'submit');
  assert.equal(state.saves.size, 0);
  assert(!by('home').hidden);
  assert.match(by('toast').textContent, /没有识别到/);
});

test('No generated speech on timers; pause, resume, save, search, rename, export and delete', async () => {
  const {state, query, click, by, timers, submit, win} = await boot();
  await click('launch');
  await click('launch');
  assert.equal(query('.utterance'), null);
  state.now = 67000;
  for (const timer of [...timers.values()]) await timer.fn();
  assert.equal(query('.utterance'), null);
  assert.equal(by('clock').textContent, '00:01:07');
  assert.equal(state.saves.size, 0);
  const line = {id:'one', original:'<b>Agenda</b>', translation:'议程', final:true};
  state.emit.line({id:'one', original:'A', final:false});
  state.emit.line(line);
  assert.equal(by('transcript').children.length, 1);
  assert.equal(query('.utterance .original').textContent, line.original);
  assert.equal(query('.utterance b'), null);
  await click('pause');
  assert.equal(by('roomTitle').textContent, '同传已暂停');
  assert.equal(state.saves.size, 1);
  await click('pause');
  assert.equal(state.starts.length, 2);
  state.emit.line({id:'two', original:'Budget', translation:'预算', final:true});
  await click('end');
  await submit();
  assert(by('controls').hidden && !by('recordActions').hidden);
  assert.equal(state.saves.size, 1);
  assert.equal([...state.saves.values()][0].lines.length, 2);
  await fire(by('find'),'input','预算');
  assert.equal(by('transcript').children.length, 1);
  assert.equal(query('.utterance .original').textContent, 'Budget');
  await click('rename');
  by('dialogContent').querySelector('textarea').value = '  会议 / 内容  ';
  await submit();
  assert.equal(by('roomTitle').textContent, '会议 / 内容');
  await click('export');
  by('dialogContent').querySelector('select').value = 'srt';
  await submit();
  assert(!by('dialog').open, by('dialogError').textContent);
  const text = await state.downloads[0].text();
  assert.match(text, /00:01:07,000 -->/);
  assert.match(text, /议程/);
  assert.match(text, /预算/);
  await click('back');
  await fire(by('search'),'input','AGENDA');
  assert.match(by('records').textContent, /会议/);
  await fire(by('sourceFilter'),'change','mic');
  assert.match(by('records').textContent, /没有匹配/);
  await fire(by('sourceFilter'),'change','system');
  await fire(query('#records .record'));
  await click('delete');
  await submit();
  assert(!by('history').hidden && !query('.record'));
  assert.equal(state.saves.size, 0);
  win.listeners.pagehide();
  assert(state.disposed);
});

test('Failed save keeps captions available for backup and retry after interruption', async () => {
  const {state, click, by, submit} = await boot();
  await click('launch');
  await click('launch');
  state.full = true;
  state.emit.line({id:'fault',original:'unsaved caption',final:true});
  await state.emit.error('分享已结束');
  assert.equal(by('roomTitle').textContent, '同传已暂停');
  assert.match(by('saveError').textContent, /保存失败/);
  await click('end');
  await submit();
  assert(by('dialog').open);
  assert.match(by('dialogError').textContent, /保存失败/);
  await click('backup');
  assert.match(await state.downloads[0].text(), /unsaved caption/);
  state.full = false;
  await submit();
  assert(!by('dialog').open);
  assert.equal(state.saves.size, 1);
});

test('Floating captions have no source badges, can lock, hide tools, restore and return', async () => {
  const {state, click, by, win} = await boot();
  await click('launch');
  await click('launch');
  await click('openPip');
  assert.match(by('toast').textContent, /不支持悬浮窗/);
  const pip = new Node('window');
  pip.document = documentFrom('<html><head></head><body></body></html>');
  pip.scrollTo = () => {};
  pip.close = () => { pip.closed = true; pip.listeners.pagehide(); };
  win.documentPictureInPicture = {requestWindow:async () => pip};
  await click('openPip');
  const get = id => pip.document.getElementById(id);
  assert(!pip.closed);
  assert.doesNotMatch(pip.document.body.textContent, /麦克风|电脑声音|再次同传/);
  await fire(get('lock'));
  for (const id of ['pause','end','mode','minus','plus']) assert(get(id).disabled);
  assert.equal(get('lock').getAttribute('aria-pressed'), 'true');
  await fire(get('hide'));
  assert(get('tools').hidden);
  state.emit.line({id:'one', original:'Screen', translation:'屏幕', final:true});
  assert.equal(get('org').textContent, 'Screen');
  assert.equal(get('tr').textContent, '屏幕');
  await fire(get('captions'));
  assert(!get('tools').hidden && get('pause').disabled);
  await fire(get('lock'));
  assert.equal(get('swap'),null);
  assert.match(by('roomMeta').textContent,/英语 ↔ 简体中文/);
  assert.doesNotMatch(pip.document.body.textContent,/电脑声音|麦克风/);
  await fire(get('mode'));
  assert.equal(get('org').textContent, '');
  await fire(get('pause'));
  assert.match(get('tr').textContent, /已暂停/);
  await fire(get('return'));
  assert(pip.closed);
  assert.equal(by('openPip').textContent,'悬浮字幕');
});

test('同时收音时的每句方向、旧译文回填、历史与 TXT 导出一致', async () => {
  const {state,by,click,query,submit} = await boot();
  await fire(query('[data-source="both"]'));
  assert.equal(by('twoWay'),null);
  assert.match(by('directionHint').textContent,/自动识别，双向互译/);
  await click('launch');
  assert.deepEqual({...state.prepared},{from:'en-US',to:'zh-CN'});
  await click('launch');
  assert.match(by('roomMeta').textContent,/英语 ↔ 简体中文/);
  const a = {id:'a',channel:'system',from:'en-US',to:'zh-CN',original:'Thank you.',translation:'',final:true};
  const b = {id:'b',channel:'mic',from:'zh-CN',to:'en-US',original:'不客气。',translation:'You are welcome.',final:true};
  state.emit.line(a);
  state.emit.line(b);
  assert.match(by('transcript').children[0].textContent,/电脑声音英语 → 简体中文/);
  assert.match(by('transcript').children[1].textContent,/麦克风简体中文 → 英语/);
  state.emit.line({...a,translation:'谢谢。'});
  state.emit.line({...a,final:false,original:'Stale'});
  assert.equal(by('transcript').children.length,2);
  assert.match(by('transcript').children[0].textContent,/Thank you\.谢谢。/);
  await click('end');
  await submit();
  assert.equal(by('swapLive'),null);
  assert.equal(by('from').value,'en-US');
  assert.equal(by('transcript').children[1].querySelector('.original').lang,'zh-CN');
  assert.equal(by('transcript').children[1].querySelector('.translation').lang,'en-US');
  const [record] = state.saves.values();
  assert.equal(record.bidirectional,true);
  assert.equal(record.from,'en-US');
  assert.equal(record.lines[1].from,'zh-CN');
  await click('export');
  await submit();
  const text = await state.downloads[0].text();
  assert.match(text,/en-US ↔ zh-CN/);
  assert.match(text,/\[电脑声音 · en-US → zh-CN\] Thank you\.\n谢谢。/);
  assert.match(text,/\[麦克风 · zh-CN → en-US\] 不客气。\nYou are welcome\./);
  await click('back');
  assert.match(query('#records .pair').textContent,/英语 ↔ 简体中文/);
});

test('同一来源自动反向，允许同句修正语言，标记随原文保留并可筛选', async () => {
  for (const source of ['system','mic','both']) {
    const {state,by,click,query,submit} = await boot();
    await fire(query('[data-source="' + source + '"]'));
    await click('launch');
    await click('launch');
    const channel = source === 'both' ? 'system' : source;
    const event = {id:'a',channel,from:'en-US',to:'zh-CN',original:'cheap',translation:'',final:false};
    state.emit.line(event);
    assert.equal(query('.utterance .original').lang,'en-US');
    await fire(query('.utterance .mark'));
    state.emit.line({...event,from:'zh-CN',to:'en-US',original:'请进。',translation:'Come in.',final:true});
    assert.equal(query('.utterance .original').lang,'zh-CN');
    assert.equal(query('.utterance .translation').lang,'en-US');
    assert.equal(query('.utterance .direction').textContent,'简体中文 → 英语');
    state.emit.line({...event,id:'b',original:'Thank you.',translation:'谢谢。',final:true});
    assert.equal(by('transcript').children.length,2);
    assert.equal(state.starts.length,1);
    await click('end');
    await submit();
    const [record] = state.saves.values();
    assert.equal(record.lines[0].marked,true);
    assert.equal(record.lines[0].from,'zh-CN');
    assert.equal(record.lines[1].from,'en-US');
    await click('onlyMarked');
    assert.equal(by('transcript').children.length,1);
    assert.equal(query('.utterance .original').textContent,'请进。');
    await fire(query('.utterance .mark'));
    assert.equal(query('.utterance'),null);
    await click('back');
    await click('markedFilter');
    assert.equal(query('#records .record'),null);
    await click('markedFilter');
    assert.ok(query('#records .record'));
  }
});

test('忽略旧版单向选择，重复语种迁移为合法互译组合', async () => {
  const {by,click,state} = await boot({preferences:'{"from":"en-US","to":"en-US","bidirectional":false}'});
  assert.equal(by('from').value,'en-US');
  assert.equal(by('to').value,'zh-CN');
  await click('launch');
  assert.deepEqual({...state.prepared},{from:'en-US',to:'zh-CN'});
  await click('launch');
  assert.match(by('roomMeta').textContent,/英语 ↔ 简体中文/);
  assert.equal(by('swapLive'),null);
});

test('自动标题不覆盖用户多行标题，延迟生成不会恢复已删除的记录', async () => {
  for (const action of ['rename','delete','automatic']) {
    const {state,by,click,query,submit} = await boot();
    let resolve;
    const future = new Promise(done => { resolve = done; });
    state.refine = () => future;
    await click('launch');
    await click('launch');
    state.emit.line({id:'a',original:'Meeting',translation:'会议',final:true});
    await click('end');
    await submit();
    assert.equal(by('roomTitle').textContent,'Meeting');
    const custom = '第一行\n' + '新的标题'.repeat(120) + '\n最后一行';
    if (action === 'rename') {
      await click('rename');
      const input = by('dialogContent').querySelector('textarea');
      assert.equal(input.maxLength,undefined);
      input.value = custom;
      await submit();
    } else if (action === 'delete') {
      await click('delete');
      await submit();
    }
    resolve('自动总结');
    await turn();
    if (action === 'delete') {
      assert.equal(state.saves.size,0);
      assert.equal(query('.record'),null);
    } else {
      const title = action === 'rename' ? custom : '自动总结';
      assert.equal(by('roomTitle').textContent,title);
      assert.equal(query('#records .title').textContent,title);
      assert.equal([...state.saves.values()][0].title,title);
      assert.equal([...state.saves.values()][0].customTitle,action === 'rename');
    }
  }
});

test('模型失效后能重新准备，保存和回看时明确提示未翻译的字幕', async () => {
  const {state,by,click,submit,query} = await boot();
  await click('launch');
  state.evicted = true;
  await click('launch');
  assert.equal(by('launch').textContent,'准备语言');
  state.evicted = false;
  await click('launch');
  await click('launch');
  state.emit.line({id:'a',original:'Agenda',translation:'',final:true});
  await click('end');
  await submit();
  assert.equal(by('roomStatus').textContent,'部分字幕未能翻译，已保留原文。');
  await click('back');
  await fire(query('#records .record'));
  assert.equal(by('roomStatus').textContent,'部分字幕未能翻译，已保留原文。');
  assert.equal(query('.utterance .original').textContent,'Agenda');
});

test('撤回的临时字幕不进入自动保存或最终记录，正式字幕不受撤回影响', async () => {
  const {state,by,click,query,submit,timers} = await boot();
  await click('launch');
  await click('launch');
  const checkpoint = async () => {
    for (const timer of [...timers.values()]) if (timer.delay === 1000) await timer.fn();
  };
  state.emit.line({id:'noise',original:'draft',final:false});
  await checkpoint();
  assert.equal(state.saves.size,0);
  state.emit.line({id:'noise',withdrawn:true});
  assert.equal(query('.utterance'),null);
  assert.match(by('transcript').textContent,/正在聆听/);
  state.emit.line({id:'valid',original:'Here.',final:true});
  state.emit.line({id:'draft',original:'draft',final:false});
  await checkpoint();
  assert.equal([...state.saves.values()][0].lines.length,1);
  for (const id of ['valid','draft']) state.emit.line({id,withdrawn:true});
  assert.equal(by('transcript').children.length,1);
  assert.equal(query('.utterance .original').textContent,'Here.');
  await click('end');
  await submit();
  const [record] = state.saves.values();
  assert.deepEqual(record.lines.map(r=>r.original),['Here.']);
});

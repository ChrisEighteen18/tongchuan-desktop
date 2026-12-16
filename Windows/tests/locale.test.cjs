'use strict';

// The desktop build has no npm dependencies. Run these DOM tests alongside
// flow.cjs with jsdom 22.1.0 on NODE_PATH.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const source = name => readFileSync(join(__dirname, '../src', name), 'utf8');
const html = source('index.html');
const script = source('locale.js');
const turn = () => new Promise(resolve => setImmediate(resolve));
let JSDOM;
try {
  require.resolve('jsdom');
  ({ JSDOM } = require('jsdom'));
} catch (err) {
  if (err.code !== 'MODULE_NOT_FOUND' || !err.message.startsWith("Cannot find module 'jsdom'")) throw err;
}
const domTest = JSDOM ? test : test.skip;

function open(ctx, saved, url = 'https://localhost/') {
  const { window: w } = new JSDOM(html, { runScripts: 'outside-only', url });
  ctx.after(() => w.close());
  const doc = w.document;
  const picker = doc.getElementById('ui-language');
  if (saved) w.localStorage.setItem('lingowave.locale.v2', saved);
  w.eval(script);
  const select = lang => {
    picker.value = lang;
    picker.dispatchEvent(new w.Event('change'));
  };
  return { w, doc, picker, select, api: w.LingoLocale };
}

domTest('seven native language names, localized accessibility labels and reversible display settings', ctx => {
  const { w, doc, picker, select, api } = open(ctx, 'invalid');
  assert.equal(api.lang, 'zh');
  assert.equal(picker.value, 'zh');
  const options = () => [...picker.options].map(x => x.textContent);
  const names = ['简体中文','English','Deutsch','Français','日本語','Español','Italiano'];
  const original = doc.body.textContent;
  const changes = [];
  w.addEventListener('lingo:locale', e => changes.push(e.detail.locale));
  for (const lang of ['en','de','fr','ja','es','it','zh']) {
    select(lang);
    assert.equal(api.lang, lang);
    assert.equal(doc.documentElement.lang, api.locale);
    assert.equal(w.localStorage.getItem('lingowave.locale.v2'), lang);
    assert.deepEqual(options(), names);
    assert.equal(picker.getAttribute('aria-label'), api.t('界面语言'));
    assert.equal(doc.getElementById('search').placeholder, api.t('搜索标题、原文或译文'));
    if (lang === 'zh' || lang === 'ja') continue;
    const walker = doc.createTreeWalker(doc.documentElement, w.NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      const node = walker.currentNode;
      if (!node.parentElement.closest('[translate="no"], #ui-language, script, style')) {
        assert.doesNotMatch(node.data, /\p{Script=Han}/u);
      }
    }
    for (const el of doc.querySelectorAll('[title], [aria-label], [placeholder], [alt]')) {
      for (const name of ['title','aria-label','placeholder','alt']) {
        assert.doesNotMatch(el.getAttribute(name) || '', /\p{Script=Han}/u);
      }
    }
  }
  assert.deepEqual(changes, ['en-US','de-DE','fr-FR','ja-JP','es-ES','it-IT','zh-CN']);
  assert.equal(doc.body.textContent, original);
});

domTest('pack progress, device failures, recovery, history and language pairs preserve parameters', ctx => {
  const { doc, api, picker, select } = open(ctx, 'en');
  assert.equal(doc.documentElement.lang, 'en-US');
  assert.equal(picker.value, 'en');
  assert.equal(api.t('电脑声音'), 'Computer audio');
  assert.equal(api.t('英语 ↔ 简体中文 · 同时收音 · 10:00'), 'English ↔ Simplified Chinese · Both sources · 10:00');
  assert.equal(api.t('英语 · 仅转写'), 'English · Transcription only');
  assert.equal(api.t('有 123 条记录无法读取，原数据已保留。'), 'Unreadable sessions: 123. Original data retained.');
  const dynamic = [
    '翻译包下载进度 75%',
    '未检测到电脑声音、麦克风，请检查设备和共享音频选项。',
    '未找到可用的电脑声音设备。请检查连接后重试。',
    '无法读取麦克风。请检查设备、共享设置和应用权限后重试。',
    '自动保存失败。加密数据已损坏。 结束时可导出备份。',
    '保存失败，字幕仍保留在本窗口。记录格式有误，无法保存。 请重试或先导出备份。',
    'en-US → zh-CN 方向不可用。本机无法识别所选语言。请更新 Chrome 或更换语言。',
    '解锁同传控件，窗口位置由 Chrome 标题栏控制'
  ];
  for (const lang of ['en','de','fr','ja','es','it']) {
    select(lang);
    const output = dynamic.map(api.t);
    assert.match(output[0], /75%/);
    assert.match(output[6], /en-US → zh-CN/);
    for (const [i, value] of output.entries()) {
      assert.notEqual(value, dynamic[i]);
      assert.doesNotMatch(value, /\{0\}|undefined/);
      if (lang !== 'ja') assert.doesNotMatch(value, /\p{Script=Han}/u);
    }
  }
  assert.equal(api.t('constructor'), 'constructor');
  assert.equal(api.t('Unknown message'), 'Unknown message');
});

domTest('dynamic labels can change repeatedly without altering forms, profile text, or session data', async ctx => {
  const { doc, api, select } = open(ctx, 'en');
  const container = doc.createElement('section');
  container.innerHTML = [
    '<button class="record" title="设置" aria-label="麦克风"><b>英语</b><small>同时收音</small></button>',
    '<div class="original">英语 → 简体中文</div><div class="translation">设置</div>',
    '<textarea>设置</textarea><input type="password" placeholder="密码" value="开始同传">',
    '<p translate="no"><span title="设置">删除</span></p>',
    '<button id="action" title="暂停">暂停</button>'
  ].join('');
  doc.body.append(container);
  const q = css => container.querySelector(css);
  const account = doc.getElementById('accountName');
  account.setAttribute('translate', 'no');
  account.textContent = '访客';
  const action = q('#action');
  await turn();
  assert.equal(action.textContent, 'Pause');
  const text = action.firstChild;
  text.data = ' 保存 ';
  action.title = '保存';
  await turn();
  assert.equal(action.textContent, ' Save ');
  assert.equal(action.title, 'Save');
  for (const lang of ['de','fr','zh','ja','en']) {
    select(lang);
    assert.equal(action.textContent, ' ' + api.t('保存') + ' ');
    assert.equal(q('small').textContent, api.t('同时收音'));
    assert.equal(q('input').placeholder, api.t('密码'));
    assert.equal(q('input').value, '开始同传');
    assert.equal(q('textarea').value, '设置');
    assert.equal(q('p span').title, '设置');
    assert.equal(q('.record').title, '设置');
    assert.equal(q('.record').getAttribute('aria-label'), '麦克风');
    assert.equal(q('.record b').textContent, '英语');
    assert.equal(q('.original').textContent, '英语 → 简体中文');
    assert.equal(q('.translation').textContent, '设置');
    assert.equal(account.textContent, '访客');
  }
  account.setAttribute('translate', 'yes');
  await turn();
  assert.equal(account.textContent, api.t('访客'));
});

domTest('PiP labels follow the main window until pagehide, even if local storage is blocked', async ctx => {
  const { api, select } = open(ctx, null, 'file:///index.html');
  const { window: pip } = new JSDOM('<button>锁定</button><div id="org">麦克风</div><div id="tr">设置</div>');
  ctx.after(() => pip.close());
  const doc = pip.document;
  api.watch(doc);
  api.watch(doc);
  select('en');
  const lock = doc.querySelector('button');
  assert.equal(lock.textContent, 'Lock');
  lock.textContent = '解锁';
  await turn();
  assert.equal(lock.textContent, 'Unlock');
  assert.equal(doc.getElementById('org').textContent, '麦克风');
  assert.equal(doc.getElementById('tr').textContent, '设置');
  pip.dispatchEvent(new pip.Event('pagehide'));
  select('de');
  assert.equal(doc.documentElement.lang, 'en-US');
  assert.equal(lock.textContent, 'Unlock');
});

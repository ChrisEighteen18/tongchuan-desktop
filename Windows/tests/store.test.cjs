'use strict';
const assert = require('node:assert/strict');
const test = require('node:test');
const crypto = require('node:crypto').webcrypto;

const memoryDB = require('./memory-db.cjs');
const indexedDB = memoryDB();
globalThis.window = { crypto, indexedDB };
require('../src/store.js');
const { LiveStore } = window;
const base = {
  id: 'shared-id', title: '独立同传记录', date: '2026-07-05T00:00:00Z', duration: 7.55,
  source: 'both', from: 'en-US', to: 'zh-CN', lines: [
    { id: 1, original: 'Hello', translation: '你好', start: 0, end: 1.6, final: true },
    { id: 2, original: 'Goodbye', translation: '再见', start: 3.25, end: 6.73, final: true }
  ]
};

test('本地密码账户、访客隔离、认证加密及容量失败', async () => {
  const db = new LiveStore();
  assert.equal(db.account, '');
  assert.deepEqual(await db.list(), []);
  const email = 'local+windows@example.com';
  const password = '测试密钥 123\0中文';
  for (const invalid of ['', '01234567890', '1380013800', '+8611000138000', '@b.cn', 'a..b@c.cn', 'a@bc']) {
    await assert.rejects(db.login(invalid, password, true), /邮箱/);
  }
  for (const invalid of ['1234567', '      \t   ']) await assert.rejects(db.login(email, invalid, true), /密码/);
  await assert.rejects(db.login(email, password), /未找到/);
  await db.save(base);
  const guest = new LiveStore();
  assert.deepEqual(await guest.list(), [base]);
  assert.equal(await db.login(' Local+Windows@EXAMPLE.com ', password, true), email);
  assert.deepEqual(await db.list(), []);
  assert.equal(db.account, email);
  const first = { ...base, title: '机密会议 A' };
  await db.save(first);
  const rows = indexedDB.tables.get('records');
  const row = [...rows.values()].find(record => record.owner !== 'guest');
  const header = [...indexedDB.tables.get('accounts').values()].find(entry => entry.rounds);
  assert.equal(header.rounds, 600000);
  assert.equal(header.salt.length, 16);
  assert.equal(header.cipher.byteLength, 48);
  assert.equal(row.iv.length, 12);
  assert.equal(Buffer.from(row.cipher).includes(Buffer.from(first.title)), false);
  assert.equal(JSON.stringify([...indexedDB.tables.get('accounts')]).includes(email), false);
  assert.deepEqual(Object.keys(header).sort(), ['cipher', 'iv', 'rounds', 'salt', 'version']);
  const oldIV = row.iv;
  await db.save(first);
  assert.notDeepEqual([...rows.values()].find(r => r.owner !== 'guest').iv, oldIV);
  db.logout();
  assert.deepEqual(await db.list(), [base]);
  await assert.rejects(db.login(email, '测试密钥 123\0不同'), /密码错误/);
  await assert.rejects(db.login(email, 'another pass', true), /注册/);
  await db.login('+86 13800138000', password, true);
  assert.equal(db.account, '13800138000');
  const second = { ...base, title: '机密会议 B' };
  await db.save(second);
  db.logout();
  await db.login('13800138000', password);
  assert.deepEqual(await db.list(), [second]);
  await db.remove(second.id);
  assert.deepEqual(await db.list(), []);
  const reopened = new LiveStore();
  await reopened.login(email, password);
  assert.deepEqual(await reopened.list(), [first]);
  const recent = { ...base, id: 'newer', date: '2026-07-06T00:00:00Z' };
  const changed = { ...recent, title: '更新中' };
  const p1 = reopened.save(recent);
  const p2 = reopened.save(changed);
  changed.title = '不应保存的后续修改';
  await Promise.all([p1, p2]);
  assert.deepEqual(await reopened.list(), [{ ...changed, title: '更新中' }, first]);
  indexedDB.quota();
  await assert.rejects(reopened.save(changed), /空间不足/);
  assert.equal((await reopened.list())[0].title, '更新中');
  await assert.rejects(reopened.save({ ...base, duration: -10 }), /格式/);
  const mutated = [...rows.values()].find(r => r.id === 'newer');
  new Uint8Array(mutated.cipher)[0] ^= 1;
  assert.deepEqual(await reopened.list(), [first]);
  assert.equal(reopened.skipped, 1);
  await reopened.remove(mutated.id);
  assert.deepEqual(await reopened.list(), [first]);
  assert.equal(reopened.skipped, 0);
  assert.deepEqual(await guest.list(), [base]);
  const canceled = reopened.login(email, password);
  reopened.logout();
  await assert.rejects(canceled, /取消/);
  assert.equal(reopened.account, '');
  const contenders = await Promise.allSettled([new LiveStore(), new LiveStore()].map(
    (store, i) => store.login('race@example.com', 'password' + i, true)
  ));
  assert.equal(contenders.filter(result => result.status === 'fulfilled').length, 1);
  assert.match(contenders.find(result => result.status === 'rejected').reason.message, /注册/);
});

test('TXT 与 SRT 的三种字幕模式、跨小时及空字幕', () => {
  assert.match(LiveStore.export(base), /独立同传记录\nen-US → zh-CN\n\n\[00:00:00\] Hello\n你好/);
  assert.doesNotMatch(LiveStore.export(base, 'txt', 'original'), /再见/);
  assert.doesNotMatch(LiveStore.export(base, 'txt', 'translated'), /Hello/);
  assert.equal(LiveStore.export(base, 'srt', 'translated'),
    '1\n00:00:00,000 --> 00:00:02,200\n你好\n\n2\n00:00:03,250 --> 00:00:07,030\n再见\n');
  assert.match(LiveStore.export(base, 'srt'), /Hello\n你好/);
  assert.doesNotMatch(LiveStore.export(base, 'srt', 'original'), /你好/);
  const long = { ...base, duration: 3666, lines: [{ ...base.lines[0], start: 3661.009, end: 3662.3 }] };
  assert.match(LiveStore.export(long, 'srt'), /01:01:01,009/);
  assert.equal(LiveStore.export({ ...base, lines: [] }, 'srt'), '');
  assert.throws(() => LiveStore.export(base, 'doc'), /格式/);
});

test('双向记录可重开，TXT 保留逐句方向，SRT 合并同时发言且时间不重叠', async () => {
  const db = new LiveStore();
  const one = {...base.lines[0],channel:'system',from:'en-US',to:'zh-CN'};
  const two = {id:2,channel:'mic',from:'zh-CN',to:'en-US',start:0.12,end:1.8,final:true,original:'你好啊',translation:'Hi'};
  const three = {...one,id:3,start:0.45,end:1.8,original:'Yes',translation:'没错'};
  const dual = {...base,id:'dual',bidirectional:true,lines:[two,one,three]};
  await db.save(dual);
  const reopened = (await new LiveStore().list()).find(r => r.id === dual.id);
  assert.deepEqual(reopened,dual);
  assert.match(LiveStore.export(reopened),/en-US ↔ zh-CN\n\n\[00:00:00\] \[电脑声音 · en-US → zh-CN\] Hello\n你好/);
  assert.match(LiveStore.export(reopened),/麦克风 · zh-CN → en-US\] 你好啊\nHi/);
  assert.equal(LiveStore.export(reopened,'srt'),
    '1\n00:00:00,000 --> 00:00:00,450\nHello\n你好\n你好啊\nHi\n\n2\n00:00:00,450 --> 00:00:02,650\nYes\n没错\n');
  assert.match(LiveStore.export(reopened,'srt','translated'),/你好\nHi\n\n2/);
  assert.doesNotMatch(LiveStore.export(reopened,'srt','original'),/没错|Hi/);
  assert.equal(reopened.lines[0].id,2);
  assert.match(LiveStore.export({...base,to:'en-US'}),/en-US · 仅转写/);
  assert.doesNotMatch(LiveStore.export(base),/↔|电脑声音|麦克风/);
});

test('本机标题跟随语种，未安装模型时不下载，用户编辑的长标题和标记保留在 TXT',async t => {
  const record = structuredClone(base);
  record.lines = [record.lines[0],{...record.lines[1],original:'上海秋季新品发布会。',
    translation:'Autumn product launch in Shanghai', from:'zh-CN',to:'en-US',marked:true}];
  assert.equal(LiveStore.suggestTitle(record),'上海秋季新品发布会');
  record.titleLanguage = 'en';
  assert.equal(LiveStore.suggestTitle(record),'Autumn product launch in Shanghai');
  const manual = ('a'.repeat(140) + '\n\n').repeat(3).trim();
  let created = 0, destroyed = 0, available = false, response = 'Shanghai autumn launch';
  window.Summarizer = {availability: async () => available ? 'available' : 'downloadable',
    create: async options => {
      assert.equal(options.outputLanguage,'en');
      created++;
      return {summarize:async () => response, destroy:() => destroyed++};
    }};
  t.after(() => {delete window.Summarizer;});
  assert.equal(await LiveStore.refineTitle(record),'');
  assert.equal(created,0);
  available = true;
  assert.equal(await LiveStore.refineTitle(record),response);
  response = 'Shanghai launch 2037';
  assert.equal(await LiveStore.refineTitle(record),'');
  assert.equal(destroyed,2);
  record.customTitle = true;
  record.title = manual;
  assert.equal(LiveStore.suggestTitle(record),'');
  assert.equal(await LiveStore.refineTitle(record),'');
  assert.equal(created,2);
  assert.ok(LiveStore.export(record).startsWith(manual + '\n'));
  assert.match(LiveStore.export(record),/★ 上海/);
  assert.doesNotMatch(LiveStore.export(record,'srt'),/★/);
  const zh = {...record,customTitle:false,titleLanguage:'zh',lines:[{original:'壹'.repeat(200)}]};
  assert.equal([...LiveStore.suggestTitle(zh)].length,20);
});

(() => {
  'use strict';

  const rounds = 600000;
  const utf8 = new TextEncoder();
  const decode = new TextDecoder('utf-8', { fatal: true });
  const guest = Object.freeze({ account: '', owner: 'guest', key: null });
  const error = message => new StoreError(message);
  class StoreError extends Error {}

  function explain(cause) {
    if (cause instanceof StoreError) return cause;
    switch (cause?.name) {
      case 'QuotaExceededError':
        return error('本地存储空间不足。请先导出记录，清理空间后重试。');
      case 'SecurityError':
      case 'NotAllowedError':
        return error('本机已阻止数据存储，请允许此应用保存本地数据。');
      case 'ConstraintError':
        return error('此账号已在本机注册，请直接登录。');
      case 'AbortError':
        return error('本地存储操作中断，请检查可用空间后重试。');
      default:
        return error('无法读写本地数据，请检查磁盘空间和浏览器权限后重试。');
    }
  }

  let connection;
  function database() {
    if (!window.indexedDB || !window.crypto?.subtle) {
      throw error('当前窗口不支持安全存储，请从译澜启动器打开。');
    }
    if (!connection) {
      connection = new Promise((resolve, reject) => {
        const request = window.indexedDB.open('InnAIO-Live', 1);
        let blocked = false;
        request.onupgradeneeded = () => {
          const db = request.result;
          db.createObjectStore('accounts');
          db.createObjectStore('records').createIndex('byOwner', 'owner');
        };
        request.onerror = () => reject(request.error);
        request.onblocked = () => {
          blocked = true;
          reject(error('请关闭其他译澜窗口后重试。'));
        };
        request.onsuccess = () => {
          const db = request.result;
          if (blocked) { db.close(); return; }
          db.onversionchange = () => { db.close(); connection = null; };
          db.onclose = () => { connection = null; };
          resolve(db);
        };
      }).catch(cause => { connection = null; throw cause; });
    }
    return connection;
  }

  // Complete only on transaction commit. A successful put can still fail at quota checks.
  async function request(table, mode, action) {
    const db = await database();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(table, mode, mode === 'readwrite' ? { durability: 'strict' } : {});
      const result = action(tx.objectStore(table));
      tx.oncomplete = () => resolve(result.result);
      tx.onabort = () => reject(tx.error || result.error);
    });
  }

  const readAccount = owner => request('accounts', 'readonly', s => s.get(owner));
  const addAccount = (owner, entry) => request('accounts', 'readwrite', s => s.add(entry, owner));
  const random = size => window.crypto.getRandomValues(new Uint8Array(size));
  const aad = (...parts) => utf8.encode(JSON.stringify(['InnAIO', 1, ...parts]));
  const dataKey = raw => window.crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']);

  async function encrypt(key, bytes, context) {
    const iv = random(12);
    const cipher = await window.crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: context }, key, bytes);
    return { iv, cipher };
  }

  async function decrypt(key, box, context) {
    if (box.iv?.byteLength !== 12 || !(box.cipher?.byteLength >= 16)) throw error('加密数据已损坏。');
    const bytes = await window.crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: box.iv, additionalData: context }, key, box.cipher
    );
    return new Uint8Array(bytes);
  }

  // Guests need no password. Their non-extractable key belongs to this browser profile.
  async function guestKey() {
    const item = await readAccount(guest.owner);
    if (item) return item.key;
    const key = await window.crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
    try { await addAccount(guest.owner, { key }); return key; }
    catch (cause) {
      if (cause.name !== 'ConstraintError') throw cause;
      return (await readAccount(guest.owner)).key;
    }
  }

  function normalize(input) {
    const text = String(input ?? '').trim().toLowerCase();
    const phone = text.replace(/^\+86[ \t]*/, '');
    if (/^1[3-9][0-9]{9}$/.test(phone)) return phone;
    const [local] = text.split('@');
    const mailbox = /^[a-z0-9.!#$%&'*+/=?^_{\x60|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;
    if (text.length <= 254 && local.length <= 64 && !text.includes('..') &&
        !local.startsWith('.') && !local.endsWith('.') && mailbox.test(text)) return text;
    throw error('请输入有效邮箱或 11 位中国大陆手机号。');
  }

  async function authenticate(input, password, create) {
    const account = normalize(input);
    if (typeof password !== 'string' || !password.trim() || Array.from(password.normalize('NFC')).length < 8) {
      throw error('密码至少需要 8 个字符，不能全是空格。');
    }
    await database();
    const subtle = window.crypto.subtle;
    const hash = new Uint8Array(await subtle.digest('SHA-256', utf8.encode(account)));
    const owner = 'user:' + Array.from(hash, n => n.toString(16).padStart(2, '0')).join('');
    const entry = await readAccount(owner);
    if (create && entry) throw error('此账号已在本机注册，请直接登录。');
    if (!create && !entry) throw error('本机未找到此账号，请先注册本地账号。');
    if (entry && (entry.version !== 1 || entry.salt?.byteLength !== 16 ||
        entry.rounds !== rounds || entry.cipher?.byteLength !== 48)) throw error('本地账号数据已损坏。');

    const salt = entry ? entry.salt : random(16);
    const secret = utf8.encode(password.normalize('NFC'));
    let raw;
    try {
      const material = await subtle.importKey('raw', secret, 'PBKDF2', false, ['deriveKey']);
      const wrapping = await subtle.deriveKey(
        { name: 'PBKDF2', salt, iterations: rounds, hash: 'SHA-256' }, material,
        { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']
      );
      const context = aad('account', owner);
      if (create) {
        raw = random(32);
        const box = await encrypt(wrapping, raw, context);
        await addAccount(owner, { version: 1, rounds, salt, ...box });
      } else {
        try { raw = await decrypt(wrapping, entry, context); }
        catch { throw error('密码错误或本地账号文件已损坏。'); }
      }
      return { account, owner, key: await dataKey(raw) };
    } finally {
      secret.fill(0);
      raw?.fill(0);
    }
  }

  function valid(record) {
    const time = n => Number.isFinite(n) && n >= 0 && n < 1e9;
    return typeof record?.id === 'string' && !!record.id && typeof record.title === 'string' &&
      typeof record.date === 'string' && Number.isFinite(Date.parse(record.date)) && time(record.duration) &&
      Array.isArray(record.lines) && record.lines.every(line => typeof line?.original === 'string' &&
        (line.translation == null || typeof line.translation === 'string') && time(line.start) && time(line.end));
  }

  function stamp(seconds, precise) {
    const ms = Math.round(Math.max(0, seconds) * 1000);
    const pad = v => String(v).padStart(2, '0');
    const clock = [Math.floor(ms / 3600000), Math.floor(ms / 60000) % 60, Math.floor(ms / 1000) % 60].map(pad).join(':');
    return clock + (precise ? ',' + String(ms % 1000).padStart(3, '0') : '');
  }

  // Use only this record's own text. An installed summarizer may improve the
  // first title, but opening history must not start a large model download.
  const titleLanguage = record => record.titleLanguage || window.LingoLocale?.lang || 'zh';
  const titleLimit = lang => ['zh','ja','ko'].includes(lang) ? 20 : 54;
  const normalizeTitle = text => String(text ?? '').replace(/\s+/gu, ' ')
    .replace(/^[\s…。，,.;；:：!?！？、/“”「」『』"*#]+|[\s…。，,.;；:：!?！？、/“”「」『』"*#]+$/gu, '');
  const greetings = new Set(['你好','大家好','谢谢大家','听得到吗','hello','hello everyone',
    'thank you','good morning','こんにちは','ありがとう','bonjour','hallo','hola','ciao']);
  const significant = text => [...text].length >= 4 && /\p{L}/u.test(text) && !greetings.has(text.toLowerCase());
  function passages(record) {
    const lang = titleLanguage(record);
    const lines = [], seen = new Set();
    for (const line of record.lines) {
      const useTranslation = (line.to || record.to)?.split('-')[0] === lang && line.translation?.trim();
      const text = normalizeTitle([...(useTranslation ? line.translation : line.original)].slice(0,500).join(''));
      if (!significant(text) || seen.has(text.toLowerCase())) continue;
      seen.add(text.toLowerCase());
      lines.push(text);
      if (lines.length === 100) break;
    }
    return lines;
  }

  window.LiveStore = class LiveStore {
    static suggestTitle(record) {
      if (record.customTitle) return '';
      const limit = titleLimit(titleLanguage(record));
      let score = -Infinity, best = '';
      for (const chunk of passages(record).slice(0,24)) {
        for (const text of chunk.split(/[。！？；\n]/u).map(normalizeTitle)) {
          if (!significant(text)) continue;
          const n = [...text].length;
          const value = Math.min(n,limit) - Math.floor(Math.max(0,n-limit)/4);
          if (value > score) { best = text; score = value; }
        }
      }
      if ([...best].length <= limit) return best;
      let prefix = [...best].slice(0,limit-1).join('');
      if (limit === 54 && prefix.lastIndexOf(' ') >= limit/2) prefix = prefix.slice(0,prefix.lastIndexOf(' '));
      return normalizeTitle(prefix) + '…';
    }

    static async refineTitle(record) {
      if (record.customTitle || !window.Summarizer) return '';
      const text = [...passages(record).join('\n')].slice(0,1650).join('');
      if ([...text].length < 12) return '';
      const lang = titleLanguage(record);
      const options = { type:'headline', length:'short', format:'plain-text', outputLanguage:lang };
      let model;
      try {
        if (await window.Summarizer.availability(options) !== 'available') return '';
        model = await window.Summarizer.create(options);
        const title = normalizeTitle(await model.summarize(text));
        if (record.customTitle || [...title].length > titleLimit(lang) || [...title].length < 3 ||
            title.includes('://') || !/\p{L}/u.test(title) ||
            (title.match(/\p{N}+/gu) || []).some(n => !text.includes(n))) return '';
        return title;
      } catch { return ''; }
      finally { model?.destroy?.(); }
    }
    #session = guest;
    #epoch = 0;
    #tail = Promise.resolve();
    skipped = 0;

    get account() { return this.#session.account; }

    // Keep autosaves in submission order even when Web Crypto runs asynchronously.
    #enqueue(operation) {
      const task = this.#tail.then(operation).catch(cause => { throw explain(cause); });
      this.#tail = task.then(() => {}, () => {});
      return task;
    }

    login(account, password, create = false) {
      const epoch = ++this.#epoch;
      return this.#enqueue(async () => {
        if (epoch !== this.#epoch) throw error('登录已取消。');
        const session = await authenticate(account, password, create);
        if (epoch !== this.#epoch) throw error('登录已取消。');
        this.#session = session;
        this.skipped = 0;
        return session.account;
      });
    }

    logout() {
      this.#epoch++;
      this.#session = guest;
      this.skipped = 0;
    }

    list() {
      const session = this.#session;
      return this.#enqueue(async () => {
        const { owner } = session;
        const rows = await request('records', 'readonly', s => s.index('byOwner').getAll(owner));
        const key = rows.length ? (session.key || await guestKey()) : null;
        const records = [];
        for (const row of rows) {
          try {
            const payload = await decrypt(key, row, aad('record', owner, row.id));
            const record = JSON.parse(decode.decode(payload));
            if (valid(record) && record.id === row.id) records.push(record);
          } catch { /* Leave unreadable records intact for recovery. */ }
        }
        if (this.#session !== session) throw error('账号已切换，请刷新记录。');
        this.skipped = rows.length - records.length;
        return records.sort((a, b) => Date.parse(b.date) - Date.parse(a.date));
      });
    }

    async save(record) {
      if (!valid(record)) throw error('记录格式不完整，无法保存。');
      const { owner, key } = this.#session;
      const { id } = record;
      let snapshot;
      try { snapshot = utf8.encode(JSON.stringify(record)); }
      catch { throw error('记录格式有误，无法保存。'); }
      return this.#enqueue(async () => {
        const box = await encrypt(key || await guestKey(), snapshot, aad('record', owner, id));
        await request('records', 'readwrite', s => s.put({ owner, id, ...box }, [owner, id]));
      });
    }

    remove(id) {
      const { owner } = this.#session;
      return this.#enqueue(async () => {
        if (typeof id !== 'string' || !id) throw error('无法识别此记录。');
        await request('records', 'readwrite', s => s.delete([owner, id]));
      });
    }

    static export(record, format = 'txt', mode = 'bilingual') {
      if (!['txt', 'srt'].includes(format) || !['bilingual', 'original', 'translated'].includes(mode)) {
        throw error('请选择有效的导出格式。');
      }
      const clean = text => String(text ?? '').replace(/\r\n?/g, '\n').replace(/\n[ \t\n]*\n/g, '\n').trim();
      const lines = [];
      const dual = record.bidirectional && record.from !== record.to;
      for (const line of record.lines) {
        const original = clean(line.original);
        const translated = clean(line.translation);
        const text = mode === 'original' ? original : mode === 'translated' ? (translated || original)
          : [original, translated].filter(Boolean).join('\n');
        if (!text) continue;
        const route = (line.from || record.from) + ' → ' + (line.to || record.to);
        const key = { mic:'麦克风', system:'电脑声音', both:'同时收音' }[line.channel];
        const source = key && (window.LingoLocale?.t?.(key) || key);
        const label = (line.marked ? '★ ' : '') + (dual ? '[' + (source ? source + ' · ' : '') + route + '] ' : '');
        lines.push({ start: line.start, end: line.end, text, label });
      }
      lines.sort((a,b) => a.start - b.start);
      if (format === 'txt') {
        const pair = record.from === record.to ? record.from + ' · ' + (window.LingoLocale?.t?.('仅转写') || '仅转写')
          : record.from + (dual ? ' ↔ ' : ' → ') + record.to;
        const rows = lines.map(({start,label,text}) => '[' + stamp(start, false) + '] ' + label + text);
        return [record.title.replace(/\r\n?/g, '\n').trim() + '\n' + pair, ...rows].join('\n\n') + '\n';
      }
      // Merge near-simultaneous lines, preserving the original/translation order
      // without overlapping SRT cues or combining adjacent turns by language.
      const cues = [];
      for (const {start, end, text} of lines) {
        const prev = cues.at(-1);
        if (prev && start < prev.start + 0.45) {
          prev.text += '\n' + text;
          prev.end = Math.max(end,prev.end);
        } else cues.push({start,end,text});
      }
      const output = cues.map(({ start, end, text }, i) => {
        const next = cues[i + 1]?.start ?? record.duration;
        const stop = Math.max(start + 0.45, Math.min(Math.max(end + 0.3, start + 2.2), next));
        return (i + 1) + '\n' + stamp(start, true) + ' --> ' + stamp(stop, true) + '\n' + text;
      });
      return output.length ? output.join('\n\n') + '\n' : '';
    }
  };
})();

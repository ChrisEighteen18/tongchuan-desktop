(() => {
  'use strict';

  const $ = id => document.getElementById(id);
  const all = selector => [...document.querySelectorAll(selector)];
  function element(tag, name, text) {
    const node = document.createElement(tag);
    if (name) node.className = name;
    if (text != null) node.textContent = text;
    return node;
  }
  const paths = {
    wave:'M3 10v4m4-9v14m5-17v20m5-16v12m4-8v4',
    history:'M3 11a9 9 0 1 1 2 7M3 5v6h6m3-4v5l3 2',
    star:'m12 2 3 6.6 7.2 1-5.3 5.1 1.4 7.1-6.3-3.5-6.3 3.5 1.4-7.1-5.3-5.1 7.2-1Z',
    both:'M10 17H3V4h15v3M6 21h5m-1-4v4M16 11a2 2 0 0 1 4 0v3a2 2 0 0 1-4 0ZM14 14a4 4 0 0 0 8 0m-4 4v3',
    user:'M4 21v-2a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v2M8 7a4 4 0 1 0 8 0 4 4 0 1 0-8 0',
    help:'M2 12a10 10 0 1 0 20 0 10 10 0 0 0-20 0m7-3a3 3 0 1 1 4 3q-1 .5-1 2m0 3h.1',
    settings:'M10 2h4l.6 2.4 2.2 1.3 2.4-.7 2 3.5-1.8 1.8v3.3l1.8 1.8-2 3.5-2.4-.7-2.2 1.3L14 22h-4l-.6-2.5-2.2-1.3-2.4.7-2-3.5 1.8-1.8v-3.3L2.8 8.5l2-3.5 2.4.7 2.2-1.3ZM8.6 12a3.4 3.4 0 1 0 6.8 0 3.4 3.4 0 1 0-6.8 0',
    shield:'M12 2 3.5 5.4v6.3Q4 18 12 22q8-4 8.5-10.3V5.4ZM8 12l3 3 5-6',
    sliders:'M3 7h4m4 0h10M3 17h10m4 0h4M7 5h4v4H7Zm6 10h4v4h-4Z',
    chevron:'m9 6 6 6-6 6', down:'m6 9 6 6 6-6', check:'M5 12l5 5L19 7', close:'M5 5l14 14M5 19 19 5',
    info:'M2 12a10 10 0 1 0 20 0 10 10 0 0 0-20 0m10-4h.1M12 12v5',
    swap:'M3 8h17l-4-4M21 16H4l4 4', download:'M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5',
    plus:'M4 12h16M12 4v16', search:'M3 10a7 7 0 1 0 14 0 7 7 0 1 0-14 0m12 5 6 6',
    back:'M20 12H4l7-7m-7 7 7 7', edit:'m14 6 4 4M4 20l5-1L21 7l-4-4L5 15Z',
    trash:'M4 6h16M9 6V3h6v3M6 7l1 14h10l1-14M10 10v7m4-7v7',
    pip:'M3 4h18v16H3Zm8 8h7v5h-7Z', stop:'M6 6h12v12H6Z', pause:'M8 5v14m8-14v14', play:'M6 4v16l14-8Z',
    system:'M3 4h18v13H3Zm5 17h8m-4-4v4', mic:'M9 6a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0ZM5 11a7 7 0 1 0 14 0m-7 7v3',
    lock:'M5 10h14v11H5Zm3 0V7a4 4 0 1 1 8 0v3m-4 4v3', unlock:'M5 10h14v11H5Zm3 0V7a4 4 0 0 1 8 0m-4 7v3',
    hide:'M3 3l18 18M8 5q8-3 14 7l-3 4M5 8l-3 4q5 9 14 7M9 9a4 4 0 0 0 6 6'
  };
  function icon(key) {
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    const path = document.createElementNS(ns, 'path');
    for (const [k,v] of Object.entries({viewBox:'0 0 24 24', width:20, height:20, fill:'none', stroke:'currentColor',
      'stroke-width':1.8, 'stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':true, class:'icon','data-icon':key})) svg.setAttribute(k,v);
    path.setAttribute('d', paths[key] || paths.wave);
    svg.append(path);
    return svg;
  }
  for (const el of all('i[data-icon]')) el.replaceWith(icon(el.dataset.icon));
  function button(name, text, action, title = text) {
    const el = element('button', name, text);
    el.type = 'button';
    el.title = title;
    el.setAttribute('aria-label', title);
    el.onclick = action;
    return el;
  }
  function setLabel(id, key, label) {
    $(id).replaceChildren(icon(key), element('span', '', label));
  }
  function say(id, text, type = '') {
    const el = $(id);
    el.textContent = text;
    el.classList.toggle('error', type === 'error');
    el.classList.toggle('success', type === 'success');
    el.hidden = !text;
  }
  let toastTimer;
  function toast(text) {
    clearTimeout(toastTimer);
    say('toast', text);
    toastTimer = setTimeout(() => { $('toast').hidden = true; }, 4200);
  }
  if (!window.LiveEngine || !window.LiveStore) {
    say('prepareStatus', '应用文件不完整。请重新解压整个安装包后打开。', 'error');
    $('launch').disabled = $('test').disabled = true;
    return;
  }
  const db = new LiveStore();
  const LANG = {'zh-CN':'简体中文','en-US':'英语','de-DE':'德语','fr-FR':'法语','ja-JP':'日语','es-ES':'西班牙语','it-IT':'意大利语','ko-KR':'韩语'};
  const MODES = {bilingual:'双语', translated:'仅译文', original:'仅原文'};
  const SOURCES = {system:'电脑声音', mic:'麦克风', both:'同时收音'};
  const HINTS = {system:'仅翻译电脑播放的声音，不开启麦克风。', mic:'仅翻译身边的对话和现场发言。', both:'同时翻译电脑和麦克风的声音。'};
  const prefKey = 'lingowave.prefs.v2';
  const localized = text => window.LingoLocale?.t(text) || text;
  let stored;
  try { stored = JSON.parse(localStorage.getItem(prefKey) || localStorage.getItem('innaio.live.prefs.v1')); } catch {}
  const prefs = {from:'en-US', to:'zh-CN', source:'system', mode:'bilingual', size:22};
  for (const [k, values] of Object.entries({from:LANG,to:LANG,source:SOURCES,mode:MODES})) {
    if (typeof stored?.[k] === 'string' && Object.hasOwn(values, stored[k])) prefs[k] = stored[k];
  }
  if (Number.isInteger(stored?.size) && stored.size >= 16 && stored.size <= 32) prefs.size = stored.size;
  if (prefs.from === prefs.to) prefs.to = prefs.from === 'en-US' ? 'zh-CN' : 'en-US';
  function persist() {
    try { localStorage.setItem(prefKey, JSON.stringify(prefs)); } catch {}
  }
  const twoWay = r => !!r?.bidirectional && r.from !== r.to;
  const direction = (from,to) => LANG[from] + ' → ' + LANG[to];
  const pair = r => r.from === r.to ? LANG[r.from] + ' · 仅转写'
    : twoWay(r) ? LANG[r.from] + ' ↔ ' + LANG[r.to] : direction(r.from,r.to);
  const stamp = iso => new Date(iso).toLocaleString(window.LingoLocale?.locale || 'zh-CN',{year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hour12:false});
  function clock(seconds) {
    const n = Math.max(0, Math.floor(seconds));
    return [Math.floor(n / 3600), Math.floor(n / 60) % 60, n % 60].map(x => String(x).padStart(2,'0')).join(':');
  }
  let page = 'home', records = [], current = null, session = null, phase = 'idle', ready = false;
  let pip = null, locked = false, hiddenTools = false, follow = true, dirty = false;
  const lineMap = new Map();
  const changingTitle = new WeakSet();
  async function editTitle(record, action) {
    changingTitle.add(record);
    try { await action(); }
    finally { changingTitle.delete(record); }
  }
  const engine = new LiveEngine({status, level, error: interrupted, line: receive});
  const testPhase = () => ['testRequest','testing','testClosing'].includes(phase);
  const waiting = () => phase === 'preparing' || phase === 'starting';
  const cancelLabel = () => phase === 'preparing' ? '取消准备' : '取消启动';
  const mode = () => page === 'room' && current?.from === current?.to ? 'original' : prefs.mode;
  function show(id) {
    page = id;
    for (const section of all('.page')) section.hidden = section.id !== id;
    const nav = id === 'room' ? (session ? 'home' : 'history') : id;
    for (const b of all('.rail [data-page]')) {
      if (b.dataset.page === nav) b.setAttribute('aria-current', 'page');
      else b.removeAttribute('aria-current');
    }
    document.querySelector('main').scrollTop = 0;
    applyAppearance();
  }
  function navigate(id) {
    if (phase !== 'idle') {
      toast(session ? '请先结束本次同传。' : '请先完成或取消当前操作。');
      return;
    }
    if (id === 'history') renderLists();
    show(id);
  }
  for (const b of all('[data-page]')) b.onclick = () => navigate(b.dataset.page);
  for (const id of ['from','to']) {
    for (const [k,name] of Object.entries(LANG)) $(id).add(new Option(name, k));
    $(id).onchange = () => {
      const other = id === 'from' ? 'to' : 'from';
      if ($(id).value === prefs[other]) prefs[other] = prefs[id];
      prefs[id] = $(id).value;
      languageChanged();
    };
  }
  function languageChanged() {
    ready = false;
    updateHome();
    intro();
    persist();
  }
  function setSource(source) {
    prefs.source = source;
    $('testStatus').hidden = true;
    persist();
    updateHome();
    intro();
  }
  for (const b of all('.scene')) b.onclick = () => setSource(b.dataset.source);
  $('defaultSource').onchange = () => setSource($('defaultSource').value);
  function intro() {
    say('prepareStatus', ready ? (prefs.source === 'mic' ? '语言已就绪，开始后请允许访问麦克风。' : '语言已就绪，开始后请选择共享内容并勾选共享音频。')
      : '首次使用需联网下载语言包。准备好后，点击开始同传。', ready ? 'success' : '');
  }
  function updateHome() {
    const idle = phase === 'idle';
    for (const b of all('.scene')) {
      b.setAttribute('aria-pressed', b.dataset.source === prefs.source);
      b.disabled = !idle;
    }
    $('defaultSource').value = prefs.source;
    $('sourceHint').textContent = HINTS[prefs.source];
    for (const id of ['from','to']) {
      $(id).value = prefs[id];
      $(id + 'Code').textContent = prefs[id].slice(0,2).toUpperCase();
      $(id).disabled = !idle;
    }
    $('test').disabled = !idle && !['testing','testRequest'].includes(phase);
    setLabel('test', testPhase() ? 'stop' : 'sliders', testPhase() ? '停止测试' : '测试声音');
    $('launch').disabled = !idle && !waiting();
    if (waiting()) setLabel('launch','close',cancelLabel());
    else setLabel('launch', ready ? 'play' : 'download', ready ? '开始同传' : '准备语言');
  }

  // Modal content and every transcript value are DOM text, never interpreted as markup.
  let submitAction = null, submitting = false;
  const closeModal = () => { if (!submitting) $('dialog').close(); };
  $('closeDialog').onclick = $('cancelDialog').onclick = closeModal;
  $('dialog').oncancel = e => { if (submitting) e.preventDefault(); };
  $('dialog').onclose = () => {
    if ($('dialog').open) return;
    $('dialogContent').replaceChildren();
    submitAction = null;
  };
  function modal(title, nodes, commit, action, danger = false) {
    $('dialogTitle').textContent = title;
    $('dialogContent').replaceChildren(...nodes);
    $('confirmDialog').className = danger ? 'danger' : 'primary';
    $('confirmDialog').textContent = commit;
    submitAction = action;
    say('dialogError', '');
    if (!$('dialog').open) $('dialog').showModal();
    ($('dialogContent').querySelector('input,textarea,select') || $('cancelDialog')).focus();
  }
  $('dialogForm').onsubmit = async e => {
    e.preventDefault();
    if (submitting || !submitAction) return;
    submitting = true;
    const active = [...$('dialogForm').querySelectorAll('button,input,textarea,select')].filter(x => !x.disabled);
    active.forEach(x => x.disabled = true);
    try {
      await submitAction();
      $('dialog').close();
    } catch (e) {
      say('dialogError',e.message || '操作未完成，请重试。','error');
    } finally {
      submitting = false;
      active.forEach(x => x.disabled = false);
    }
  };
  const paragraph = text => element('p','muted',text);
  function field(label, control) {
    const el = element('label','field');
    el.append(element('span','',label),control);
    return el;
  }
  function input(type, hint) {
    const el = element('input');
    Object.assign(el, {type,placeholder:hint,required:true});
    return el;
  }
  function picker(options, selected) {
    const el = element('select');
    for (const [k, label] of Object.entries(options)) el.add(new Option(label,k));
    el.value = selected;
    return el;
  }
  function profile() {
    const name = db.account;
    for (const id of ['accountName','profileName']) $(id).setAttribute('translate',name ? 'no' : 'yes');
    $('accountName').textContent = name || '访客';
    $('accountNote').textContent = name ? '本地账号 · 记录只在本机可用' : '访客记录无需密码即可查看。登录后切换到该账号的记录。';
    $('accountButton').textContent = name ? '退出登录' : '登录 / 注册';
    $('profileName').textContent = name || '登录 / 注册';
    $('profileState').textContent = name ? '本地账号' : '当前为访客';
  }
  let loadId = 0;
  async function loadRecords() {
    const owner = db.account, request = ++loadId;
    try {
      const rows = await db.list();
      if (owner !== db.account || request !== loadId) return;
      const seen = new Set(records.map(record => record.id));
      records.push(...rows.filter(row => !seen.has(row.id) && row.id !== session?.id));
      if (db.skipped) toast('有 ' + db.skipped + ' 条记录无法读取，原数据已保留。');
    } catch (e) {
      if (owner === db.account) toast(e.message);
    }
    renderLists();
  }
  async function switchProfile() {
    current = null;
    records = [];
    $('markedFilter').setAttribute('aria-pressed',false);
    $('sourceFilter').value = $('search').value = $('find').value = '';
    $('transcript').replaceChildren();
    $('roomTitle').textContent = $('roomMeta').textContent = '';
    profile();
    renderLists();
    show('home');
    await loadRecords();
  }
  function account(create = false, user = '') {
    if (phase !== 'idle') return toast('请先结束同传、准备或测试，再切换账号。');
    if (db.account) {
      modal('退出登录？',[paragraph('退出后将切换到访客记录。使用本地账号和密码即可重新查看你的记录。')],'退出登录',async () => {
        db.logout();
        await switchProfile();
      });
      return;
    }
    const tabs = element('div','segments sheet');
    const contact = input('text','中国大陆手机号或邮箱');
    Object.assign(contact,{autocomplete:'username',maxLength:254,value:user});
    const password = input('password','至少 8 个字符');
    const confirm = input('password','请再次输入密码');
    password.autocomplete = create ? 'new-password' : 'current-password';
    confirm.autocomplete = 'new-password';
    for (const flag of [false,true]) {
      const tab = button('',flag ? '注册' : '登录',() => account(flag, contact.value));
      tab.setAttribute('aria-pressed',flag === create);
      tabs.append(tab);
    }
    const reveal = button('link','显示密码',() => {
      password.type = confirm.type = password.type === 'password' ? 'text' : 'password';
      reveal.textContent = password.type === 'text' ? '隐藏密码' : '显示密码';
      reveal.setAttribute('aria-label',reveal.textContent);
    });
    const fields = [tabs,field('手机号或邮箱',contact),field('密码',password)];
    if (create) fields.push(field('确认密码',confirm));
    fields.push(reveal,paragraph('账号仅用于区分本机记录，与线上账号独立。请妥善保管密码，遗忘后无法找回。'));
    modal('本地账号',fields,create ? '注册并登录' : '登录',async () => {
      if (create && password.value !== confirm.value) throw Error('两次输入的密码不一致。');
      await db.login(contact.value,password.value,create);
      password.value = confirm.value = '';
      await switchProfile();
      toast('已登录本地账号');
    });
  }
  for (const b of all('[data-action="account"]')) b.onclick = () => account();

  const matches = (line, key) => !key || [line.original,line.translation].some(s => s?.toLowerCase().includes(key));
  function recordButton(r) {
    const el = button('record','',() => {
      if (phase !== 'idle') return toast('请先完成当前操作。');
      room(r);
    },r.title);
    const summary = element('span','grow');
    const title = element('b',r.customTitle ? 'title custom' : 'title',r.title);
    title.setAttribute('translate','no');
    const sub = element('small','',SOURCES[r.source]);
    if (r.lines.some(line => line.marked)) sub.append(icon('star'));
    summary.append(title,sub);
    el.dataset.source = r.source;
    el.append(icon(r.source),summary,element('span','pair',pair(r)),element('time','duration',clock(r.duration)),element('time','date',stamp(r.date)),icon('chevron'));
    return el;
  }
  function renderLists() {
    const key = $('search').value.trim().toLowerCase(), source = $('sourceFilter').value;
    const marked = $('markedFilter').getAttribute('aria-pressed') === 'true';
    const visible = records.filter(r => (!source || source === r.source) && (!marked || r.lines.some(line => line.marked)) &&
      (r.title.toLowerCase().includes(key) || r.lines.some(line => matches(line,key))));
    for (const [container,items] of [['recent',records.slice(0,2)],['records',visible]]) {
      $(container).replaceChildren(...items.map(recordButton));
      if (!items.length) {
        const empty = element('div','empty');
        empty.append(icon(records.length ? 'search' : 'history'),element('span','', records.length ? '没有匹配的记录，请调整筛选条件。' : '结束同传后，就能在这里回看字幕。'));
        $(container).append(empty);
      }
    }
  }
  $('search').oninput = $('sourceFilter').onchange = renderLists;
  for (const id of ['markedFilter','onlyMarked']) {
    $(id).onclick = () => {
      $(id).setAttribute('aria-pressed',$(id).getAttribute('aria-pressed') !== 'true');
      if (id === 'markedFilter') renderLists();
      else drawRecord();
    };
  }
  function setRoomTitle(record) {
    $('roomTitle').classList.toggle('custom',!!record.customTitle);
    $('roomTitle').setAttribute('translate',session ? 'yes' : 'no');
    $('roomTitle').textContent = session ? '正在同传' : record.title;
    $('roomTitle').title = session ? '' : record.title;
  }
  $('rename').onclick = () => {
    const title = element('textarea');
    title.placeholder = localized('输入记录名称');
    title.rows = 4;
    title.required = true;
    title.value = current.title;
    modal('重命名',[field('记录名称',title)],'保存',async () => {
      if (!title.value.trim()) throw Error('请输入记录名称。');
      const updated = {...current,title:title.value.trim(),customTitle:true};
      await editTitle(current,async () => {
        await db.save(updated);
        Object.assign(current,updated);
      });
      setRoomTitle(current);
      renderLists();
    });
    title.select();
  };
  $('delete').onclick = () => modal('删除记录？',[paragraph('这条记录及其全部字幕将被永久删除，无法恢复。')], '删除', async () => {
    await editTitle(current,async () => {
      await db.remove(current.id);
      records = records.filter(r => r.id !== current.id);
    });
    current = null;
    $('transcript').replaceChildren();
    navigate('history');
  },true);
  function download(record, format, display) {
    const text = LiveStore.export(record,format,display);
    if (!text) throw Error('没有可导出的字幕。');
    const a = element('a');
    // Only file names are shortened. Preserve the complete title in storage and exports.
    const safe = record.title.replace(/[\\/:*?"<>|\u0000-\u001f]/g,'_');
    const fileName = Array.from(safe).slice(0,60).join('').replace(/[. ]+$/,'');
    a.download = (fileName || 'LingoWave') + '.' + format;
    a.href = URL.createObjectURL(new Blob(['\uFEFF',text],{type:'text/plain;charset=utf-8'}));
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href),30000);
  }
  $('export').onclick = () => {
    const format = picker({txt:'TXT 文本',srt:'SRT 字幕'},'txt');
    const display = picker(current.from === current.to ? {original:'仅原文'} : MODES,mode());
    modal('导出字幕',[field('文件格式',format),field('字幕内容',display),paragraph('导出文件包含完整记录，不受搜索条件影响。请妥善保存。')],'导出',
      () => download(current,format.value,display.value));
  };

  function changeSize(by) {
    prefs.size = Math.max(16,Math.min(32,prefs.size + by));
    persist();
    applyAppearance();
  }
  function changeMode(value) {
    prefs.mode = value;
    persist();
    applyAppearance();
  }
  for (const group of all('[data-mode-options]')) {
    for (const [key,label] of Object.entries(MODES)) {
      const b = button('',label,() => changeMode(key));
      b.dataset.mode = key;
      group.append(b);
    }
  }
  for (const group of all('[data-size-options]')) {
    group.append(button('','A−',() => changeSize(-2),'减小字号'),element('span'),button('','A+',() => changeSize(2),'增大字号'));
  }
  function applyAppearance() {
    document.body.dataset.mode = mode();
    document.body.style.setProperty('--fontSize',prefs.size + 'px');
    for (const b of all('button[data-mode]')) {
      b.setAttribute('aria-pressed',b.dataset.mode === mode());
      b.disabled = page === 'room' && current?.from === current?.to && b.dataset.mode !== 'original';
    }
    for (const group of all('[data-size-options]')) {
      group.firstChild.disabled = prefs.size <= 16;
      group.lastChild.disabled = prefs.size >= 32;
      group.children[1].textContent = prefs.size;
    }
    for (const line of all('.sample, .utterance')) styleLine(line);
    if (follow && session) latest();
    updatePip();
  }
  function styleLine(el) {
    const org = el.querySelector('.original'), tr = el.querySelector('.translation');
    org.hidden = mode() === 'translated' && !!tr.textContent;
    tr.hidden = mode() === 'original' || !tr.textContent;
  }
  function markButton(record,line) {
    const star = button('btnIcon mark','',async () => {
      const before = !!line.marked;
      line.marked = !before;
      sync();
      if (record === session) {
        dirty = true;
        if (!saveTimer) saveTimer = setTimeout(checkpoint,1000);
        return;
      }
      star.disabled = true;
      try {
        await db.save(record);
        if (record === current && $('onlyMarked').getAttribute('aria-pressed') === 'true') drawRecord();
        renderLists();
      } catch (e) {
        line.marked = before;
        sync();
        toast(e.message || '操作未完成，请重试。');
      } finally {
        star.disabled = false;
      }
    });
    function sync() {
      star.setAttribute('aria-pressed',!!line.marked);
      star.title = line.marked ? '取消标记' : '标记字幕';
      star.setAttribute('aria-label',star.title);
    }
    star.append(icon('star'));
    sync();
    return star;
  }
  function utterance(line) {
    const el = element('article','utterance');
    const byline = element('div','byline');
    byline.append(element('time','',clock(line.start)));
    // Legacy records only know the session direction. Never invent a channel for them.
    if (current.source === 'both' && ['system','mic'].includes(line.channel)) {
      byline.append(element('span','tag ' + line.channel,SOURCES[line.channel]));
    }
    if (line.from && line.to && line.from !== line.to) byline.append(element('span','direction',direction(line.from,line.to)));
    const org = element('div','original',line.original), tr = element('div','translation',line.translation);
    byline.append(markButton(current,line));
    for (const node of [org,tr]) node.setAttribute('translate','no');
    org.lang = line.from || current.from;
    tr.lang = line.to || current.to;
    el.append(byline,org,tr);
    styleLine(el);
    return el;
  }
  function latest() {
    follow = true;
    $('transcript').scrollTop = $('transcript').scrollHeight;
    $('follow').hidden = true;
  }
  $('transcript').onscroll = () => {
    if (!session) return;
    const t = $('transcript');
    follow = t.scrollHeight - t.scrollTop - t.clientHeight < 40;
    $('follow').hidden = follow;
  };
  $('follow').onclick = latest;
  function drawRecord() {
    const key = $('find').value.toLowerCase().trim();
    const marked = $('onlyMarked').getAttribute('aria-pressed') === 'true';
    const lines = current.lines.filter(line => (!marked || line.marked) && matches(line,key));
    $('transcript').replaceChildren(...lines.map(utterance));
    if (!lines.length) $('transcript').append(element('div','empty',marked && !key ? '没有标记的字幕。' : '没有匹配的字幕。'));
    $('transcript').scrollTop = 0;
  }
  $('find').oninput = drawRecord;
  function showDirection() {
    $('roomMeta').textContent = [pair(current),SOURCES[current.source],session ? '自动识别，双向互译' : stamp(current.date)].join(' · ');
  }
  function room(record) {
    current = record;
    $('find').value = '';
    $('findBar').hidden = $('back').hidden = $('recordActions').hidden = !!session;
    $('openPip').hidden = $('controls').hidden = !session;
    $('onlyMarked').hidden = !!session;
    $('onlyMarked').setAttribute('aria-pressed',false);
    setRoomTitle(record);
    showDirection();
    $('clock').textContent = clock(record.duration);
    $('follow').hidden = true;
    say('roomStatus','');
    say('saveError','');
    follow = true;
    $('transcript').replaceChildren();
    show('room');
    if (session) {
      setupMeters('levels');
      $('transcript').append(element('div','empty','正在聆听，识别到语音后会在这里显示字幕。'));
      refreshLive();
    } else {
      if (record.from !== record.to && record.lines.some(line => line.original && !line.translation?.trim())) {
        say('roomStatus','部分字幕未能翻译，已保留原文。','error');
      }
      drawRecord();
    }
  }

  // Browser capture and downloads each need the initiating user gesture.
  let testTimer, startedAt = 0, savedDuration = 0, saveTimer;
  const audible = new Set();
  const meters = new Map();
  function setupMeters(target) {
    $(target).replaceChildren();
    meters.clear();
    for (const kind of prefs.source === 'both' ? ['system','mic'] : [prefs.source]) {
      const label = element('label','level'), meter = element('meter');
      meter.max = 1;
      meter.value = 0;
      meter.setAttribute('aria-label',SOURCES[kind]);
      label.append(element('span','',SOURCES[kind]),meter);
      $(target).append(label);
      meters.set(kind,meter);
    }
  }
  function level(kind,value) {
    const meter = meters.get(kind);
    if (meter) meter.value = value;
    if (testPhase() && value > 0.01) audible.add(kind);
  }
  function status(message) {
    if (testPhase()) say('testText',message);
    else if (session) say('roomStatus',message);
    else say('prepareStatus',message);
  }
  async function stopTest(message = '') {
    clearTimeout(testTimer);
    phase = 'testClosing';
    updateHome();
    await engine.stop();
    phase = 'idle';
    $('testLevels').hidden = true;
    const missing = [...meters.keys()].filter(kind => !audible.has(kind));
    const result = missing.length ? '未检测到' + missing.map(kind => SOURCES[kind]).join('、') + '，请检查设备和共享音频选项。'
      : '检测到声音，测试已结束。';
    say('testText',message || result,message || missing.length ? 'error' : 'success');
    updateHome();
  }
  $('test').onclick = async () => {
    if (testPhase()) return stopTest();
    if (phase !== 'idle') return;
    phase = 'testRequest';
    audible.clear();
    $('testStatus').hidden = $('testLevels').hidden = false;
    setupMeters('testLevels');
    updateHome();
    try {
      await engine.start(prefs.source,true);
      if (phase !== 'testRequest') return;
      phase = 'testing';
      say('testText','请说话或播放声音，10 秒后自动停止。');
      testTimer = setTimeout(() => stopTest(),10000);
    } catch (e) {
      if (phase === 'testRequest') await stopTest(e.name === 'AbortError' ? '测试已取消。' : e.message);
    }
  };
  async function prepare() {
    phase = 'preparing';
    $('testStatus').hidden = true;
    updateHome();
    if (session) refreshLive();
    try {
      await engine.prepare({from:prefs.from,to:prefs.to});
      ready = true;
    } catch (e) {
      ready = false;
      if (e.name === 'AbortError') say(session ? 'roomStatus' : 'prepareStatus','已取消准备，可重新准备语言。');
      else say(session ? 'roomStatus' : 'prepareStatus',e.message,'error');
    } finally {
      phase = session ? 'paused' : 'idle';
      updateHome();
      if (session) refreshLive();
      if (ready) {
        intro();
        if (session) say('roomStatus','语言已就绪，点「继续」重新授权。','success');
      }
    }
  }
  $('launch').onclick = () => {
    if (waiting()) return engine.stop();
    if (phase !== 'idle') return;
    return ready ? start() : prepare();
  };
  async function start() {
    const resuming = !!session;
    phase = 'starting';
    $('testStatus').hidden = true;
    updateHome();
    if (session) refreshLive();
    try {
      await engine.start(prefs.source);
    } catch (e) {
      phase = resuming ? 'paused' : 'idle';
      ready = !!engine.prepared;
      if (e.name !== 'AbortError') say(session ? 'roomStatus' : 'prepareStatus',e.message,'error');
      else say(session ? 'roomStatus' : 'prepareStatus','已取消启动。若仍有权限提示，请关闭提示后重试。');
      updateHome();
      if (session) refreshLive();
      return;
    }
    phase = 'live';
    startedAt = performance.now();
    if (!resuming) {
      const date = new Date().toISOString();
      savedDuration = 0;
      dirty = false;
      lineMap.clear();
      const title = [localized(LANG[prefs.from]),localized(LANG[prefs.to])].join(' ↔ ');
      session = {id:crypto.randomUUID(), title:title + ' · ' + stamp(date),date,duration:0,
        customTitle:false,titleLanguage:window.LingoLocale?.lang || 'zh',
        source:prefs.source,from:prefs.from,to:prefs.to,bidirectional:true,lines:[]};
      room(session);
    }
    say('roomStatus','');
    refreshLive();
  }
  function elapsed() {
    if (!session) return 0;
    session.duration = savedDuration + (phase === 'live' ? (performance.now() - startedAt)/1000 : 0);
    return session.duration;
  }
  function receive(data) {
    if (!session) return;
    let entry = lineMap.get(data.id);
    if (data.withdrawn) {
      if (!entry || entry.line.final) return;
      entry.node.remove();
      session.lines.splice(session.lines.indexOf(entry.line),1);
      lineMap.delete(data.id);
      if (session.lines.length) $('transcript').lastElementChild.classList.add('new');
      else $('transcript').append(element('div','empty','正在聆听，识别到语音后会在这里显示字幕。'));
      updatePip();
      return;
    }
    if (!data.original) return;
    const t = elapsed();
    if (!entry) {
      const line = {id:data.id,start:t,end:t,original:'',translation:'',final:false,
        channel:data.channel || session.source,from:data.from || prefs.from,to:data.to || prefs.to};
      const node = utterance(line);
      if (!session.lines.length) $('transcript').replaceChildren();
      $('transcript').lastElementChild?.classList.remove('new');
      node.classList.add('new');
      session.lines.push(line);
      $('transcript').append(node);
      entry = {node,line};
      lineMap.set(data.id,entry);
    }
    const {line,node} = entry;
    if (line.final && !data.final) return;
    if (!line.final && (data.original !== line.original || data.final)) line.end = t;
    // A stronger result may correct an interim guess for the same utterance.
    if (data.from && data.to && (data.from !== line.from || data.to !== line.to)) {
      node.children[1].lang = line.from = data.from;
      node.children[2].lang = line.to = data.to;
      node.querySelector('.direction').textContent = direction(line.from,line.to);
    }
    line.original = data.original;
    line.translation = data.translation || '';
    line.final = data.final;
    node.children[1].textContent = line.original;
    node.children[2].textContent = line.translation;
    styleLine(node);
    if (follow) latest();
    updatePip();
    dirty = true;
    if (!saveTimer) saveTimer = setTimeout(checkpoint,1000);
  }
  async function checkpoint() {
    clearTimeout(saveTimer);
    saveTimer = null;
    if (!session || !dirty || !session.lines.length) return;
    const record = session;
    dirty = false;
    // Chrome may withdraw interim results entirely. Never persist a draft.
    const lines = record.lines.filter(line => line.final);
    if (!lines.length) return;
    elapsed();
    try {
      await db.save({...record, lines});
      if (session === record) say('saveError','');
    } catch (e) {
      if (session !== record) return;
      dirty = true;
      say('saveError','自动保存失败。' + e.message + ' 结束时可导出备份。','error');
    }
  }
  async function pause(message = '') {
    if (phase !== 'live') return;
    savedDuration = elapsed();
    phase = 'pausing';
    refreshLive();
    await engine.stop();
    phase = 'paused';
    for (const meter of meters.values()) meter.value = 0;
    ready = !!engine.prepared;
    say('roomStatus',message || '已暂停收音。继续时需重新授权声音来源。',message ? 'error' : '');
    refreshLive();
    await checkpoint();
  }
  function interrupted(message) {
    if (testPhase()) return stopTest(message);
    if (session && phase === 'live') {
      toast('声音采集中断，已暂停同传。');
      return pause(message);
    }
    say('prepareStatus',message,'error');
  }
  function togglePause() {
    if (waiting()) return engine.stop();
    if (phase === 'live') return pause();
    if (phase === 'paused') return ready ? start() : prepare();
  }
  function pauseFromPip() {
    if (phase !== 'paused') return togglePause();
    // Display sharing and model installation need a fresh gesture in the
    // focused main document. A PiP click belongs to a different window.
    closePip();
    window.focus();
    $('pause').focus({preventScroll:true});
    say('roomStatus', !ready ? '请点击「准备语言」，再继续同传。'
      : session.source === 'mic' ? '请点击「继续」，重新开启麦克风。'
      : '请点击「继续」，重新选择共享内容并勾选共享音频。');
  }
  function refreshLive() {
    const paused = phase === 'paused';
    const busy = !['live','paused'].includes(phase);
    $('roomTitle').dataset.phase = phase;
    showDirection();
    $('roomTitle').textContent = ({live:'正在同传',paused:'同传已暂停',pausing:'正在暂停…',starting:'正在连接…',preparing:'正在准备…',ending:'正在保存…'})[phase] || '个人同传';
    $('end').disabled = $('openPip').disabled = busy;
    $('pause').disabled = busy && !waiting();
    if (waiting()) setLabel('pause','close',cancelLabel());
    else setLabel('pause',paused ? 'play' : 'pause',paused ? (ready ? '继续' : '准备语言') : '暂停');
    updatePip();
  }
  function requestEnd() {
    if (!session || !['live','paused'].includes(phase)) return;
    closePip();
    window.focus();
    modal('结束本次同传？',[paragraph('结束后可在「同传记录」中回看已生成的字幕。')],'结束并保存',finish,true);
  }
  async function finish() {
    if (!session || !['live','paused'].includes(phase)) throw Error('请稍候再试。');
    savedDuration = elapsed();
    phase = 'ending';
    refreshLive();
    await engine.stop();
    ready = !!engine.prepared;
    clearTimeout(saveTimer);
    saveTimer = null;
    const ended = session;
    if (ended.lines.length) {
      ended.title = LiveStore.suggestTitle(ended) || ended.title;
      try {
        await db.save(ended);
      } catch (e) {
        phase = 'paused';
        dirty = true;
        refreshLive();
        if (!$('backup')) {
          const b = button('secondary','先导出 TXT 备份', () => download(ended,'txt','bilingual'));
          b.id = 'backup';
          $('dialogContent').append(b);
        }
        throw Error('保存失败，字幕仍保留在本窗口。' + e.message + ' 请重试或先导出备份。');
      }
      records.unshift(ended);
    }
    session = null;
    phase = 'idle';
    lineMap.clear();
    dirty = false;
    updateHome();
    intro();
    renderLists();
    if (ended.lines.length) {
      room(ended);
      toast('已保存至同传记录');
      refineTitle(ended);
    } else {
      current = null;
      show('home');
      toast('本次没有识别到语音，未生成记录。');
    }
  }
  // Keep the immediately available title if on-device summarization is unavailable.
  async function refineTitle(record) {
    const owner = db.account;
    const valid = () => owner === db.account && records.includes(record) && !record.customTitle && !changingTitle.has(record);
    try {
      const title = await LiveStore.refineTitle(record);
      if (!title || title === record.title || !valid()) return;
      const previous = record.title;
      record.title = title;
      try { await db.save(record); }
      catch {
        if (!record.customTitle) record.title = previous;
        return;
      }
      if (!valid()) return;
      if (current === record) setRoomTitle(record);
      renderLists();
    } catch { /* The original record has already been saved. */ }
  }
  $('pause').onclick = togglePause;
  $('end').onclick = requestEnd;
  setInterval(() => {
    if (!session) return;
    $('clock').textContent = clock(elapsed());
    if (pip && !pip.closed && phase === 'live') pip.document.getElementById('time').textContent = $('clock').textContent;
  },500);
  document.addEventListener('visibilitychange',() => {
    if (document.hidden) checkpoint();
    else if (follow && session) latest();
  });
  window.addEventListener('beforeunload',e => {
    if (!session) return;
    checkpoint();
    e.preventDefault();
    e.returnValue = true;
  });
  window.addEventListener('pagehide',() => {
    closePip();
    checkpoint();
    engine.dispose();
  });

  // Document PiP has its own Chrome title bar. Lock only the controls we own.
  const pipStyle = `
    :root{color-scheme:dark;--size:22px}
    *{box-sizing:border-box}
    [hidden]{display:none!important}
    body{display:flex;flex-direction:column;margin:0;min-height:100vh;background:#201F38;color:#FBFBFF;font:13px 'Microsoft YaHei UI',sans-serif}
    header{display:flex;align-items:center;gap:6px;flex-wrap:wrap;padding:8px 12px;border-bottom:1px solid #ffffff1c;background:#29283f;position:sticky;top:0}
    #time{font-size:12px;color:#D8D7FC;font-variant-numeric:tabular-nums;margin-right:auto}
    button{display:inline-flex;gap:5px;align-items:center;justify-content:center;border:0;background:#ffffff10;border-radius:8px;padding:7px 10px;color:#f0f5ff;font:inherit;cursor:pointer}
    button:hover{background:#ffffff26}
    button:disabled{opacity:.38;cursor:default}
    button:focus-visible{outline:2px solid #BFB6FF;outline-offset:-2px}
    svg{width:16px;height:16px}
    #lock[aria-pressed=true]{background:#756BE64D;color:#DEDCFF}
    #end{color:#FFAE97}
    #captions{width:100%;flex:1;display:flex;flex-direction:column;justify-content:center;align-items:stretch;text-align:center;padding:12px 20px;overflow-wrap:anywhere;text-wrap:pretty}
    #captions[role=button]{cursor:pointer}
    #org{font-size:calc(var(--size)*.78);color:#D6D4F8;line-height:1.5}
    #tr{font-size:var(--size);font-weight:600;line-height:1.45}
    #org:not(:empty){margin-bottom:4px}
    @media(max-width:570px){button{padding:7px}button:has(svg) span{display:none}header{gap:4px;padding:6px 8px}}
    @media(max-height:150px){#captions{padding:6px 10px}header{padding-block:4px}}
  `;
  function closePip() {
    if (pip && !pip.closed) pip.close();
    pip = null;
    setLabel('openPip','pip','悬浮字幕');
  }
  function updatePip() {
    if (!pip || pip.closed || !session) return;
    const get = id => pip.document.getElementById(id);
    const paused = phase === 'paused', busy = !['live','paused'].includes(phase);
    pip.document.documentElement.style.setProperty('--size',prefs.size + 'px');
    get('tools').hidden = hiddenTools;
    get('time').textContent = phase === 'live' ? clock(session.duration) : $('roomTitle').textContent;
    get('mode').textContent = MODES[mode()];
    get('mode').disabled = locked || session.from === session.to;
    get('minus').disabled = locked || prefs.size <= 16;
    get('plus').disabled = locked || prefs.size >= 32;
    get('pause').disabled = locked || (busy && !waiting());
    get('end').disabled = locked || busy;
    get('pause').title = waiting() ? cancelLabel() : paused ? '返回主窗口继续同传' : '暂停同传';
    get('pause').setAttribute('aria-label',get('pause').title);
    const pauseIcon = waiting() ? 'close' : paused ? 'play' : 'pause';
    if (get('pause').dataset.state !== pauseIcon) {
      get('pause').dataset.state = pauseIcon;
      get('pause').replaceChildren(icon(pauseIcon));
    }
    const lock = get('lock'), name = locked ? '解锁' : '锁定';
    if (lock.getAttribute('aria-pressed') !== String(locked)) {
      lock.setAttribute('aria-pressed',locked);
      lock.setAttribute('aria-label',name + '同传控件');
      lock.title = name + '同传控件，窗口位置由 Chrome 标题栏控制';
      lock.replaceChildren(icon(locked ? 'lock' : 'unlock'),element('span','',name));
    }
    const cap = get('captions');
    cap.tabIndex = hiddenTools ? 0 : -1;
    if (hiddenTools) cap.setAttribute('role','button');
    else cap.removeAttribute('role');
    cap.title = hiddenTools ? '点击字幕显示工具栏' : '';
    const last = session.lines.at(-1);
    const org = last?.original || '', tr = last?.translation || '';
    const secondary = mode() === 'bilingual' && tr ? org : '';
    const primary = paused ? localized('已暂停 · 请在主窗口继续同传') : ((mode() === 'original' ? org : tr || org) || localized('正在聆听…'));
    get('org').lang = last?.from || prefs.from;
    get('tr').lang = !last || paused ? document.documentElement.lang : (mode() === 'original' || !tr ? last.from : last.to);
    if (get('org').textContent !== secondary || get('tr').textContent !== primary) {
      get('org').textContent = paused ? '' : secondary;
      get('tr').textContent = primary;
      pip.scrollTo(0,pip.document.body.scrollHeight);
    }
  }
  $('openPip').onclick = async () => {
    if (pip && !pip.closed) return closePip();
    if (!window.documentPictureInPicture) return toast('当前环境不支持悬浮窗，请使用最新版桌面 Chrome。');
    try {
      const w = await window.documentPictureInPicture.requestWindow({width:740,height:184});
      if (!session) { w.close(); return; }
      pip = w;
      locked = hiddenTools = false;
      const doc = w.document;
      doc.title = '译澜 · LingoWave';
      doc.documentElement.lang = document.documentElement.lang;
      doc.head.append(element('style','',pipStyle));
      const tools = element('header');
      tools.id = 'tools';
      const time = element('span');
      time.id = 'time';
      tools.append(time);
      function action(id,title,text,run,key) {
        const b = button('',text,run,title);
        b.id = id;
        if (key) b.replaceChildren(icon(key),element('span','',text));
        tools.append(b);
      }
      action('mode','切换字幕模式','双语',() => changeMode(({bilingual:'translated',translated:'original',original:'bilingual'})[mode()]));
      action('minus','减小字号','A−',() => changeSize(-2));
      action('plus','增大字号','A+',() => changeSize(2));
      action('lock','锁定控件','锁定',() => { locked = !locked; updatePip(); });
      action('hide','隐藏工具栏，点击字幕恢复','隐藏工具栏',() => { hiddenTools = true; updatePip(); captions.focus({preventScroll:true}); },'hide');
      action('pause','暂停同传','',pauseFromPip);
      action('end','结束同传','',requestEnd,'stop');
      action('return','返回主窗口','',() => { closePip(); window.focus(); },'back');
      const captions = element('div');
      captions.id = 'captions';
      for (const key of ['org','tr']) {
        const line = element('div');
        line.id = key;
        line.setAttribute('translate','no');
        captions.append(line);
      }
      captions.onclick = () => {
        if (!hiddenTools) return;
        hiddenTools = false;
        updatePip();
        w.scrollTo(0,0);
        doc.getElementById('hide').focus({preventScroll:true});
      };
      captions.onkeydown = e => {
        if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); captions.click(); }
      };
      doc.body.replaceChildren(tools,captions);
      window.LingoLocale?.watch(doc);
      w.addEventListener('pagehide',() => { if (pip === w) { pip = null; setLabel('openPip','pip','悬浮字幕'); } },{once:true});
      setLabel('openPip','pip','收起悬浮窗');
      updatePip();
    } catch {
      closePip();
      toast('无法打开悬浮窗，请在主窗口点击重试，并确认 Chrome 支持画中画。');
    }
  };

  window.addEventListener('lingo:locale',() => {
    renderLists();
    if (current) showDirection();
    updatePip();
  });
  updateHome();
  intro();
  profile();
  applyAppearance();
  loadRecords();
})();

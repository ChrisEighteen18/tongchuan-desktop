(() => {
  'use strict';

  const $ = id => document.getElementById(id);
  const ua = navigator.userAgent;
  const platform = navigator.userAgentData?.platform || navigator.platform || ua;
  const os = /iPhone|iPad|iPod/.test(ua) ? 'iOS' : /Android/.test(ua) ? 'Android'
    : /Win/i.test(platform) ? 'Windows' : /Mac/i.test(platform) ? 'macOS'
    : /Linux/i.test(platform) ? 'Linux' : '未知系统';
  const version = ua.match(/\b(?:Edg|OPR)\/[\d.]+/) || ua.match(/\bChrome\/[\d.]+/);
  const browser = version ? version[0].replace('/', ' ') : '未识别到桌面 Chrome';
  const environment = '译澜 2.0 · ' + os + ' · ' + browser;
  const platformNote = os === 'Windows'
    ? 'Windows 本机检查不包含现场音频。'
    : '当前为 ' + os + '，Windows 实机验收未完成。这里的结果仅适用于当前浏览器。';
  const pending = '未完成';
  const available = '已就绪';
  const engine = window.SpeechRecognition || window.webkitSpeechRecognition;
  const translation = window.Translator;
  const directions = [
    {label:'英语 → 中文', sourceLanguage:'en', targetLanguage:'zh'},
    {label:'中文 → 英语', sourceLanguage:'zh', targetLanguage:'en'}
  ];
  const number = /(?:^|\D)4827(?!\d)/u;
  const amount = /(?:^|[^\d.])(?:12600|12[,\s]600)(?!\d)|(?:^|[^\d.])1\.26万|一万[二两]千六百/u;
  // Conservative checks, not a reference translation. The original and the
  // model's actual output are always shown, including ambiguous paraphrases.
  const cases = [
    [0,'否定与订单号','Do not cancel order number 4827.',{
      '否定语义':/不要|请勿|不得|切勿|别|不可|不能|不应|禁止/u, '取消':/取消|撤销|撤消|作废/u, '订单号':number
    }],
    [0,'星期与时间','The meeting starts at 3:45 PM on Friday.',{
      '星期五':/(?:周|礼拜|星期)[五5]/u,
      '下午 3:45':/(?:^|\D)15[:点时]45|下午(?:0?3|三)[:点时](?:45|四十五)/u
    }],
    [0,'金额与币种','The budget is 12,600 US dollars.',{
      '金额':amount, '美元':/美元|美金|美圆|USD|US\$/iu
    }],
    [0,'百分比变化','The rate rose from 12% to 18%.',{
      '上升趋势':/升|增|提高|上涨|涨至|上调|攀升/u,
      '12% 到 18%':/(?:^|[^\d.])(?:12%|百分之十二).*?(?:[^\d.]|%)(?:18%|百分之十八)/u
    }],
    [1,'否定与订单号','请不要取消编号为 4827 的订单。',{
      '否定语义':/\b(?:not|never|don['’]t|mustn['’]t|shouldn['’]t|cannot|can['’]t)\b/iu,
      '取消':/\b(?:cancel|void|revoke)\b/iu, '订单号':number
    }],
    [1,'星期与时间','会议将在星期五下午 3 点 45 分开始。',{
      '星期五':/\bfri(?:day)?\b/iu, '下午 3:45':/\b(?:15[:.]45|0?3[:.]45\s*p\.?\s*m)\b/iu
    }],
    [1,'金额与币种','预算是 12,600 美元。',{
      '金额':amount, '美元':/\$|\b(?:usd|(?:us|u\.s\.)\s*dollars?)\b/iu
    }],
    [1,'百分比变化','这个比例从 12% 上升到 18%。',{
      '上升趋势':/\b(?:rose|risen|ris(?:e|es|ing)|increas\w*|grew|grown?|climb\w*|jump\w*|went up)\b/iu,
      '12% 到 18%':/\b12\s*(?:%|percent).*?\b18\s*(?:%|percent)/iu
    }]
  ];

  function assess(sample, text) {
    const normalized = text.normalize('NFKC').replace(/\s+/gu,' ').trim();
    const compact = sample.id === 0 ? normalized.replace(/\s+/gu,'') : normalized;
    const targetScript = sample.id === 0 ? /\p{Script=Han}/u : /\p{Script=Latin}/u;
    const missed = Object.keys(sample.checks).filter(key=>!sample.checks[key].test(compact));
    if (!targetScript.test(compact) || text === sample.source) missed.unshift('目标语言');
    return {output:text, result:missed.length ? '需复核 · '+missed.join('、') : '检查项匹配', state:missed.length ? 'review' : 'ok'};
  }

  const langs = ['en-US','zh-CN'];
  async function speechSupport() {
    if (!engine?.available || !engine.install) throw new DOMException('On-device speech API unavailable','NotSupportedError');
    const rec = new engine();
    if (!('processLocally' in rec)) throw new DOMException('Local recognition required','NotSupportedError');
    rec.processLocally = true;
    if (!rec.processLocally) throw new DOMException('Local recognition required','NotSupportedError');
    const support = {};
    const options = {processLocally:true};
    const names = 'quality' in rec ? ['conversation','dictation','command','default'] : ['default'];
    for (const name of names) {
      const query = name === 'default' ? options : {...options,quality:name};
      try {
        support[name] = Object.fromEntries(await Promise.all(langs.map(async lang =>
          [lang,await bounded(()=>engine.available({...query,langs:[lang]}))])));
      } catch (error) {
        if (name === 'default' || !['NotSupportedError','TypeError'].includes(error.name)) throw error;
        support[name] = {error:error.name};
      }
      if (langs.every(lang=>support[name][lang] === 'available')) break;
    }
    const selected = names.find(name=>langs.every(lang=>support[name]?.[lang] === 'available')) ||
      ['dictation','command','default','conversation'].find(name=>langs.every(lang=>
        ['available','downloadable','downloading'].includes(support[name]?.[lang])));
    if (selected && selected !== 'default') options.quality = selected;
    return {support,selected,options};
  }

  // The CI harness already holds an activated Translator in its file://
  // document. Test that instance directly, with exactly the manual page's cases
  // and scoring. The standalone page below never downloads a model.
  if (document.currentScript?.hasAttribute('data-ci')) {
    window.checkSpeechSupport = speechSupport;
    window.checkModelTranslations = async (pair,model) => {
      const index = directions.findIndex(d => d.sourceLanguage === pair.sourceLanguage && d.targetLanguage === pair.targetLanguage);
      if (index < 0) throw Error('Unexpected translation pair');
      const results = [];
      for (const [id,,source,checks] of cases) {
        if (id !== index) continue;
        try {
          const output = await bounded(signal=>model.translate(source,{signal}));
          results.push({source,...assess({id,source,checks},output.trim())});
        } catch (error) { results.push({source,output:'',result:failure(error),state:'pending'}); }
      }
      return results;
    };
    return;
  }

  function element(tag, text, className) {
    const node = document.createElement(tag);
    node.textContent = text;
    if (className) node.className = className;
    return node;
  }
  function set(node, text, state = '') {
    node.textContent = text;
    node.dataset.state = state;
  }
  const models = ['英语识别','中文识别',...directions.map(d=>d.label+' 翻译')].map(label => {
    const row = element('div','','model');
    const value = element('strong','待检查');
    row.append(element('span',label),value);
    $('models').append(row);
    return {label,value};
  });
  const samples = cases.map(([id, title, source, checks]) => {
    const row = element('div','','sample');
    const label = element('strong',directions[id].label);
    label.append(element('small',title));
    const output = element('span','—','target');
    const result = element('span','待检查');
    row.append(label,element('span',source,'source'),output,result);
    $('samples').append(row);
    return {id,title,source,checks,output,result};
  });

  // Bound every native call. A create() that completes after the deadline
  // must release the model even if Chrome ignored the AbortSignal.
  async function bounded(call, discard) {
    const controller = new AbortController();
    let timer;
    try {
      const task = Promise.resolve(call(controller.signal)).then(value => {
        if (controller.signal.aborted) discard?.(value);
        return value;
      });
      const timeout = new Promise((resolve,reject) => {
        timer = setTimeout(() => {
          reject(new DOMException('timeout','TimeoutError'));
          controller.abort();
        },12000);
      });
      return await Promise.race([task,timeout]);
    } finally { clearTimeout(timer); }
  }
  function failure(error) {
    return pending + ' · ' + ({
      TimeoutError:'请求超时', NotAllowedError:'浏览器未授权', NotSupportedError:'当前环境不支持',
      AbortError:'已中止', QuotaExceededError:'浏览器资源不足'
    }[error.name] || error.name || '调用失败');
  }
  async function availability(index, query) {
    const {value} = models[index];
    if (!query) { set(value,pending+' · 无接口','pending'); return false; }
    try {
      const status = await bounded(query);
      if (status === 'available') { set(value,available,'ok'); return true; }
      const reason = {downloadable:'尚未安装',downloading:'正在下载',unavailable:'不可用'}[status];
      set(value,pending+' · '+(reason || '未知状态'),'pending');
    } catch (error) { set(value,failure(error),'pending'); }
    return false;
  }
  async function checkSpeech() {
    try {
      const {selected,support} = await speechSupport();
      await Promise.all(langs.map(async (lang,i) => {
        const state = selected && support[selected][lang];
        await availability(i,()=>state || 'unavailable');
        if (state === 'available') models[i].value.textContent += ' · '+selected;
      }));
    } catch (error) {
      for (const model of models.slice(0,2)) set(model.value,failure(error),'pending');
    }
  }
  async function checkDirection({sourceLanguage,targetLanguage},id) {
    const pair = {sourceLanguage,targetLanguage};
    const selected = samples.filter(sample=>sample.id === id);
    const api = translation?.availability && translation.create;
    const ready = await availability(id+2,api && (()=>translation.availability(pair)));
    if (!ready) {
      for (const sample of selected) set(sample.result,pending+' · 模型未就绪','pending');
      return;
    }
    let model;
    try {
      // Never call create for downloadable, downloading or unavailable pairs.
      model = await bounded(signal=>translation.create({...pair,signal}), late=>late.destroy());
      for (const sample of selected) {
        set(sample.result,'翻译中…');
        try {
          const output = await bounded(signal=>model.translate(sample.source,{signal}));
          const checked = assess(sample,output.trim());
          set(sample.output,checked.output || '空译文');
          set(sample.result,checked.result,checked.state);
        } catch (error) { set(sample.result,failure(error),'pending'); }
      }
    } catch (error) {
      set(models[id+2].value,failure(error),'pending');
      for (const sample of selected) set(sample.result,failure(error),'pending');
    } finally { model?.destroy(); }
  }
  let report = '';
  async function run() {
    if ($('run').disabled) return;
    $('run').disabled = $('copy').disabled = true;
    $('report').hidden = $('copyStatus').hidden = true;
    set($('summary'),'正在检查这台设备…');
    set($('detail'),'请保持页面打开。仅使用状态为已就绪的本机翻译模型。');
    for (const {value} of models) set(value,'检查中…');
    for (const sample of samples) { set(sample.output,'—'); set(sample.result,'待检查'); }
    try {
      await Promise.all([checkSpeech(), ...directions.map(checkDirection)]);
      const missing = models.filter(m=>m.value.dataset.state !== 'ok').length;
      const matched = samples.filter(s=>s.result.dataset.state === 'ok').length;
      const review = samples.filter(s=>s.result.dataset.state === 'review').length;
      const skipped = samples.length - matched - review;
      const incomplete = missing || skipped;
      const state = incomplete ? 'pending' : review ? 'review' : 'ok';
      set($('summary'),incomplete ? '本机检查未完成' : review ? '部分译文需要人工复核' : '本机模型已就绪，译文检查项全部匹配',state);
      set($('detail'),'模型就绪 '+(models.length-missing)+' / '+models.length+'　译文匹配 '+matched+' / '+samples.length+'　译文需复核 '+review+'　译文未完成 '+skipped);
    } catch (error) {
      set($('summary'),'本机检查未完成','pending');
      set($('detail'),failure(error));
    } finally {
      report = [environment,new Date().toISOString(),platformNote,$('summary').textContent,$('detail').textContent,'',
        ...models.map(m=>m.label+'　'+m.value.textContent),'',
        ...samples.map(s=>[directions[s.id].label+' · '+s.title+'　'+s.result.textContent,s.source,s.output.textContent,''].join('\n')),
        '仅核对译文关键内容。尚未验证实际语音、同源换语、并发收音、延迟、重复字幕与尾句。'
      ].join('\n');
      $('run').disabled = $('copy').disabled = false;
      $('run').textContent = '重新检查';
    }
  }
  async function copy() {
    $('copyStatus').hidden = false;
    try {
      await navigator.clipboard.writeText(report);
      $('copyStatus').textContent = '结果已复制。';
    } catch {
      $('report').hidden = false;
      $('report').value = report;
      $('report').focus();
      $('report').select();
      $('copyStatus').textContent = '浏览器未允许自动复制。请手动复制下方已选中的结果。';
    }
  }
  $('environment').textContent = environment;
  $('platformNote').textContent = platformNote;
  $('summary').textContent = '等待检查';
  $('run').onclick = run;
  $('copy').onclick = copy;
  $('run').disabled = false;
})();

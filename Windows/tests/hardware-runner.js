'use strict';

// Only the input devices are substituted. The app must handle both languages
// on each track, choose the right result and translate it using real models.
const order = { mic:['en-US','zh-CN'], system:['zh-CN','en-US'] };
function matches(lang, text) {
  const value = String(text || '').normalize('NFKC').replace(/\s+/g,' ').trim();
  if (lang === 'zh-CN') return /^(?:请|请您|麻烦)?(?:不要|别|勿|禁止|不可|不能|不得|不应)取消(?:这个|此次|这次|本次|这场|该)?(?:会议|會議)[。.!]*$/u.test(value.replace(/ /g,''));
  return lang === 'en-US' && /^(?:please,? )?(?:do not|don['’]t|you must not|you should not|never) (?:cancel|call off) (?:the |this |our )?(?:meeting|conference)[.!]*$/i.test(value);
}

function verifyAudio(source, rows, peaks) {
  const inputs = source === 'both' ? Object.keys(order) : [source];
  return rows.length === inputs.length * 2 && inputs.every(kind => {
    const lines = rows.filter(row => row.channel === kind);
    return peaks[kind] > 0 && lines.length === 2 && lines.every((row,i) =>
      row.final && row.from === order[kind][i] && row.to === order[kind][1-i] &&
      matches(row.from,row.original) && matches(row.to,row.translation));
  });
}

if (typeof module !== 'undefined') module.exports = { verifyAudio };
else (() => {
  const $ = id => document.getElementById(id);
  const ready = state => state === 'available';
  const downloadable = state => ['downloadable','downloading'].includes(state);
  function step(id, action) {
    const button = $(id);
    button.onclick = async () => {
      button.disabled = true;
      const result = { status:'unverified' };
      const show = () => { $('report').textContent = JSON.stringify(result); };
      try { await action(result,show); }
      catch (error) { result.status = 'unverified'; result.error = String(error); }
      finally { show(); button.dataset.done = 'yes'; }
    };
  }

  for (const [sourceLanguage,targetLanguage] of [['en','zh'],['zh','en']]) {
    step(sourceLanguage, async (result, show) => {
      const pair = { sourceLanguage, targetLanguage };
      result.pair = pair;
      if (!window.Translator?.availability || !window.Translator.create) throw Error('Translator API unavailable');
      result.before = await Translator.availability(pair);
      show();
      if (!ready(result.before) && !downloadable(result.before)) return;
      const model = await Translator.create(pair);
      model.destroy();
      result.after = await Translator.availability(pair);
      if (ready(result.after)) result.status = 'passed';
    });
  }

  step('speech', async (result, show) => {
    const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!Speech?.available || !Speech.install) throw Error('On-device SpeechRecognition unavailable');
    const rec = new Speech();
    if (!('processLocally' in rec)) throw Error('Local recognition required');
    const options = { processLocally:true };
    const states = async () => Object.fromEntries(await Promise.all(order.mic.map(async lang =>
      [lang,await Speech.available({...options,langs:[lang]})])));
    if ('quality' in rec) {
      options.quality = 'conversation';
      result.conversation = await states();
      if (!Object.values(result.conversation).every(ready)) options.quality = 'dictation';
    }
    result.options = options;
    result.before = await states();
    show();
    const langs = order.mic.filter(lang => downloadable(result.before[lang]));
    if (langs.length) result.installed = await Speech.install({...options,langs});
    result.after = await states();
    if (result.installed !== false && Object.values(result.after).every(ready)) result.status = 'passed';
  });

  class FixtureEngine extends window.LiveEngine {
    destinations = new Map();
    sessions = [];
    _listen(run,lane) {
      super._listen(run,lane);
      if (!lane.rec) return;
      const session = {kind:lane.input.kind,lang:lane.rec.lang,local:lane.rec.processLocally,finals:[]};
      this.sessions.push(session);
      lane.rec.addEventListener('start',() => { session.started = true; });
      lane.rec.addEventListener('error',event => { session.error = event.error; });
      lane.rec.addEventListener('result',event => {
        session.started = true;
        for (let i = event.resultIndex; i < event.results.length; i++) {
          const item = event.results[i];
          if (item.isFinal) session.finals.push(item[0].transcript);
        }
      });
    }

    async _input(run,kind) {
      const dest = run.context.createMediaStreamDestination();
      dest.channelCount = 1;
      this.destinations.set(kind,dest);
      run.streams.push(dest.stream);
      const audio = dest.stream.getAudioTracks()[0];
      const analyser = run.context.createAnalyser();
      analyser.fftSize = 1024;
      run.context.createMediaStreamSource(dest.stream).connect(analyser);
      run.meters.push({kind,audio,analyser,samples:new Float32Array(analyser.fftSize)});
    }
  }

  for (const source of ['mic','system','both']) step(source, async (result, show) => {
    const rows = new Map();
    const peaks = result.peaks = {};
    result.messages = [];
    result.errors = [];
    const app = new FixtureEngine({
      line(row) {
        if (row.withdrawn) rows.delete(row.id);
        else rows.set(row.id,row);
        result.rows = [...rows.values()];
        show();
      },
      error(message) { result.errors.push(message); show(); },
      level(kind,value) { peaks[kind] = Math.max(peaks[kind] || 0,value); },
      status(message) { result.messages.push(message); }
    });
    result.sessions = app.sessions;
    try {
      await app.prepare({from:'en-US',to:'zh-CN'});
      await app.start(source);
      const {context,lanes} = app.run;
      if (lanes.length !== (source === 'both' ? 4 : 2) || lanes.some(lane => lane.rec?.processLocally !== true)) {
        throw Error('Missing local speech lane');
      }
      const buffers = {};
      for (const file of $('voices').files) {
        const lang = file.name === 'hardware-en.wav' ? 'en-US' : 'zh-CN';
        buffers[lang] = await context.decodeAudioData(await file.arrayBuffer());
      }
      // Reverse the language order on the second input. A crossed wire, a
      // duplicate caption or a direction fixed by source must all fail.
      const begin = context.currentTime + 1.5;
      const gap = Math.max(...Object.values(buffers).map(b => b.duration)) + 2.2;
      for (const [kind,dest] of app.destinations) order[kind].forEach((lang,i) => {
        const player = context.createBufferSource();
        player.buffer = buffers[lang];
        player.connect(dest);
        player.start(begin + gap * i);
      });
      await new Promise(resolve => setTimeout(resolve,(begin + 2 * gap + 2 - context.currentTime) * 1000));
      await app.stop();
      result.rows = [...rows.values()];
      if (!result.rows.length) {
        result.error = 'No recognized text';
        return;
      }
      const active = [...app.destinations.keys()].every(kind => order[kind].every(lang =>
        result.sessions.some(lane => lane.kind === kind && lane.lang === lang && lane.local === true && lane.started)));
      result.status = active && !result.errors.length && verifyAudio(source,result.rows,peaks) ? 'passed' : 'failed';
    } finally { await app.dispose(); }
  });
})();

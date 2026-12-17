(() => {
  'use strict';

  const cancelled = () => new DOMException('操作已取消。', 'AbortError');
  const unsupported = '当前浏览器不支持本机语音识别。请使用最新版桌面 Google Chrome，应用不会切换到云端识别。';
  const noSpeechPack = '本机无法识别所选语言。请更新 Chrome 或更换语言。';
  const noTranslator = '当前 Chrome 不支持这组本机翻译语言。请更换语言。';
  const concurrentError = '当前设备无法同时运行两种语言的本机识别。请关闭其他语音识别任务，更新 Chrome 后重试。';
  const dualInputError = '当前设备无法同时识别两个声音来源，请尝试只用电脑声音或麦克风。';
  const untranslated = '部分字幕未能翻译，已保留原文。';
  const candidateWait = 420;
  const recognitionFailed = '无法从所选音轨启动本机识别，请更新 Chrome 并重新准备语言。';
  const language = tag => {
    const locale = new Intl.Locale(tag);
    return locale.language === 'zh' && locale.maximize().script === 'Hant' ? 'zh-Hant' : locale.language;
  };
  const release = stream => stream.getTracks().forEach(track => track.stop());
  const quiet = () => {};
  const flip = model => ({
    ...model, from: model.to, to: model.from,
    translator: model.reverseTranslator, reverseTranslator: model.translator
  });
  function releaseModels(model) {
    model?.translator?.destroy();
    model?.reverseTranslator?.destroy();
    model?.detector?.destroy();
  }

  // Native permission dialogs and model installs aren't always cancellable. A late
  // permission grant must close its tracks even if the caller has stopped waiting.
  function watch(promise, signal, discard = quiet) {
    return new Promise((resolve, reject) => {
      const abort = () => reject(cancelled());
      if (signal.aborted) abort();
      else signal.addEventListener('abort', abort, { once: true });
      Promise.resolve(promise).then(value => {
        signal.removeEventListener('abort', abort);
        if (signal.aborted) discard(value);
        else resolve(value);
      }, error => {
        signal.removeEventListener('abort', abort);
        reject(error);
      });
    });
  }

  async function bounded(promise, milliseconds) {
    let timer;
    try {
      await Promise.race([promise, new Promise(resolve => { timer = setTimeout(resolve, milliseconds); })]);
    } finally { clearTimeout(timer); }
  }

  function localRecognition(Speech, from, quality) {
    if (!Speech?.available || !Speech.install) throw new Error(unsupported);
    const recognition = new Speech();
    if (!('processLocally' in recognition)) throw new Error(unsupported);
    recognition.processLocally = true;
    if (recognition.processLocally !== true) throw new Error(unsupported);
    recognition.lang = from;
    if (quality) recognition.quality = quality;
    if ('unspokenPunctuation' in recognition) recognition.unspokenPunctuation = true;
    recognition.continuous = true;
    recognition.interimResults = true;
    recognition.maxAlternatives = 1;
    return recognition;
  }

  async function planSpeech(Speech, langs, signal) {
    // Chrome can expose the quality property while the conversation and
    // dictation backends are disabled. The standard SODA backend (command)
    // also supports continuous listening. Keep both languages on one backend.
    const probe = localRecognition(Speech, langs[0]);
    const choices = 'quality' in probe ? ['conversation','dictation','command',undefined] : [undefined];
    const downloads = new Map();
    let unsupportedIndex = 0;
    for (const quality of choices) {
      if (signal.aborted) throw cancelled();
      const plans = langs.map(lang => ({langs:[lang], processLocally:true, ...(quality && {quality})}));
      let states;
      try {
        states = await Promise.all(plans.map(plan => watch(Speech.available(plan), signal)));
      } catch (error) {
        if (quality && !signal.aborted && ['NotSupportedError','TypeError'].includes(error.name)) continue;
        throw error;
      }
      const bad = states.findIndex(state => !['available','downloadable','downloading'].includes(state));
      if (bad !== -1) { unsupportedIndex = bad; continue; }
      const missing = plans.filter((_, i) => states[i] !== 'available');
      if (!missing.length) return {quality, missing};
      downloads.set(quality, {quality, missing});
    }
    // Avoid implicitly downloading a large meeting model if a smaller
    // continuous backend can install both languages.
    for (const quality of ['dictation','command',undefined,'conversation']) {
      if (downloads.has(quality)) return downloads.get(quality);
    }
    throw new Error(langs[unsupportedIndex] + ' → ' + langs[1-unsupportedIndex] + ' 方向不可用。' + noSpeechPack);
  }

  async function prepareSpeech(Speech, missing, signal, status) {
    if (!missing.length) return;
    status('正在安装本机语音包，首次准备可能需要几分钟…');
    const options = { ...missing[0], langs: missing.flatMap(plan => plan.langs) };
    const installed = await watch(Speech.install(options), signal);
    const states = await Promise.all(missing.map(plan => watch(Speech.available(plan), signal)));
    if (!installed || states.some(state => state !== 'available')) {
      throw new Error('语音包未安装完成。请检查网络、磁盘空间和下载许可后重试。');
    }
  }

  async function checkTranslator(from, to, signal) {
    const sourceLanguage = language(from), targetLanguage = language(to);
    const api = window.Translator;
    if (!api?.availability || !api.create) throw new Error(noTranslator);
    const pair = { sourceLanguage, targetLanguage };
    const state = await watch(api.availability(pair), signal);
    if (!['available', 'downloadable', 'downloading'].includes(state)) throw new Error(noTranslator);
    return { api, pair, state };
  }

  async function prepareTranslator(plan, signal, status) {
    const { api, pair, state } = plan;
    if (state !== 'available') status('正在准备本机翻译包…');
    return watch(api.create({
      ...pair, signal,
      monitor(monitor) {
        monitor.addEventListener('downloadprogress', e => {
          if (!signal.aborted && Number.isFinite(e.loaded)) {
            status('翻译包下载进度 ' + Math.round(e.loaded * 100) + '%');
          }
        });
      }
    }), signal, model => model.destroy());
  }

  // The optional text detector helps disambiguate languages that share a
  // script. Only use an already installed model, never require a third download.
  async function installedDetector(signal) {
    const api = window.LanguageDetector;
    if (!api?.availability || !api.create) return null;
    const request = new AbortController();
    const stop = () => request.abort();
    signal.addEventListener('abort', stop, { once:true });
    const timer = setTimeout(stop, 800);
    try {
      if (await watch(api.availability(), request.signal) !== 'available') return null;
      return await watch(api.create({signal:request.signal}), request.signal, model => model.destroy());
    } catch { return null; }
    finally {
      clearTimeout(timer);
      signal.removeEventListener('abort', stop);
    }
  }

  // Han characters also occur in Japanese. Keep the recognizer's direction
  // when scripts overlap. Short acronyms or numbers alone are inconclusive.
  function writtenRoute(routes, text) {
    let possible;
    if (/[\p{Script=Hiragana}\p{Script=Katakana}]/u.test(text)) possible = ['ja'];
    else if (/\p{Script=Hangul}/u.test(text)) possible = ['ko'];
    else {
      const han = text.match(/\p{Script=Han}/gu)?.length || 0;
      const words = text.match(/\p{Script=Latin}{2,}/gu)?.length || 0;
      if (han && words <= han + 2) possible = ['zh','zh-Hant','ja'];
      else if (words && !/^[A-Z\d. -]{1,6}$/.test(text)) possible = ['en','fr','de','es','it'];
      else return null;
    }
    const matches = routes.filter(route => possible.includes(route.lang));
    return matches.length === 1 ? matches[0] : null;
  }

  // Don't ask a language detector to infer the language of a name or number.
  async function detect(detector, routes, candidate, signal) {
    const {text} = candidate;
    if (!detector || !candidate.final || text.length < 8 ||
        (!/\p{Script=Han}/u.test(text) && text.split(/\s+/).length < 3)) return;
    try {
      const [first] = await detector.detect(text, {signal});
      if (first?.confidence >= 0.85) {
        candidate.detected = routes.find(route => route.lang === language(first.detectedLanguage));
      }
    } catch { /* Script, ASR confidence and stability are still available. */ }
  }

  // The Chromium SODA backend reports 1.0 for both languages. For a tie,
  // favor complete speech over fragments or repeated syllables. This is
  // only a tie-breaker, not acoustic identification.
  function completeness({text, revised, lane}) {
    const words = [...lane.route.segmenter.segment(text)].filter(t => t.isWordLike);
    const repeats = words.some((w, i) => i && w.segment.toLowerCase() === words[i-1].segment.toLowerCase());
    const end = /\p{Sentence_Terminal}[\p{Pe}\p{Pf}"']*$/u.test(text);
    return Math.min(words.length, 5) + (end ? 2 : 0) + (revised ? 0.5 : 0)
      - (repeats ? 2 : 0);
  }

  function bestMatch(phrase) {
    let best;
    for (const candidate of phrase.candidates.values()) {
      const {lane, text, confidence, final, detected} = candidate;
      const evidence = writtenRoute(lane.input.routes, text) || detected;
      const route = evidence || lane.route;
      // A transcript's language alone does not establish which acoustic model
      // heard the speaker correctly. Use agreement only to resolve close calls.
      const agreement = !evidence ? 0 : route === lane.route ? 0.06 : -0.08;
      const stability = !phrase.closed && phrase.row.from === route.from ? 0.05 : 0;
      const score = confidence + agreement + stability + (final ? 0.04 : 0);
      if (best && best.score === score) {
        const difference = completeness(candidate) - completeness(best.candidate);
        if (difference < 0 || (!difference && lane.route !== lane.input.routes[0])) continue;
      }
      if (!best || score >= best.score) best = {score, route, text, candidate};
    }
    return best;
  }

  function normalized(text) {
    return text.normalize('NFKC').toLowerCase().replace(/[\p{P}\s]/gu,'');
  }

  // SODA can tokenize a Chinese utterance with spaces between every Han
  // character. Preserve boundaries around names, Latin words and numbers.
  function transcript(text) {
    return text.trim().replace(/(\p{Script=Han})\s+(?=\p{Script=Han}|[，。！？；：、])/gu,'$1');
  }

  // A continuous recognizer can keep its result index across a long pause.
  // Match its old prefix ignoring token spacing, case and punctuation but
  // slice the original string so the new speaker's words stay intact.
  function afterPrefix(text, prefix) {
    if (!prefix) return text;
    let offset = 0;
    for (const char of text) {
      const unit = normalized(char);
      if (!prefix.startsWith(unit)) return text;
      offset += char.length;
      prefix = prefix.slice(unit.length);
      if (!prefix) {
        const rest = text.slice(offset);
        if (/\p{Script=Latin}/u.test(char) && /^\p{Script=Latin}/u.test(rest)) return text;
        return rest.replace(/^[\s，。、；：！？,.;:?!]+/u,'');
      }
    }
    return text;
  }

  function displayOptions() {
    const options = {
      video: true, audio: { suppressLocalAudioPlayback: false },
      systemAudio: 'include', selfBrowserSurface: 'exclude'
    };
    // Keep the app foregrounded for the next microphone prompt. This controller
    // is single-use and must be configured before any awaited permission call.
    if (window.CaptureController?.prototype?.setFocusBehavior) {
      try {
        const controller = new window.CaptureController();
        controller.setFocusBehavior('no-focus-change');
        options.controller = controller;
      } catch { /* Older Chrome builds may not support this focus mode. */ }
    }
    return options;
  }

  function captureError(error, kind) {
    const system = kind === 'system';
    const label = system ? '电脑声音' : '麦克风';
    switch (error.name) {
      case 'NotAllowedError':
      case 'AbortError':
      case 'SecurityError': return new Error(system
        ? '未获得分享许可。请重新选择标签页或整个屏幕，并勾选共享音频。'
        : '未获得麦克风许可。请在 Windows 和 Chrome 中允许麦克风访问后重试。');
      case 'InvalidStateError': return new Error('请在应用窗口内点击按钮，重新选择声音来源。');
      case 'NotFoundError': return new Error('未找到可用的' + label + '设备。请检查连接后重试。');
      default: return new Error('无法读取' + label + '。请检查设备、共享设置和应用权限后重试。');
    }
  }

  class LiveEngine {
    constructor({ status = quiet, level = quiet, error = quiet, line = quiet } = {}) {
      this.emit = { status, level, error, line };
      this.prepared = null;
      this.preparing = null;
      this.run = null;
      this.disposed = false;
    }

    async prepare({ from, to }) {
      if (this.disposed) throw cancelled();
      if (this.run) throw new Error('请先停止当前的声音采集。');
      this.preparing?.abort();
      this.preparing = null;
      if (!from || !to || language(from) === language(to)) throw new Error('请选择两种语言。');
      if (this.prepared?.from === from && this.prepared.to === to) return;
      if (this.prepared?.from === to && this.prepared.to === from) {
        this.prepared = flip(this.prepared);
        return;
      }
      releaseModels(this.prepared);
      this.prepared = null;
      const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
      const request = this.preparing = new AbortController();
      const { signal } = request;
      const directions = [[from,to],[to,from]];
      const models = [];
      const status = text => { if (this.preparing === request && !signal.aborted) this.emit.status(text); };
      try {
        status('正在检查本机语言支持…');
        // No capture or downloads until every requested direction is supported.
        const {quality, missing} = await planSpeech(Speech, [from,to], signal);
        const plans = await Promise.all(directions.map(async ([source,target]) => {
          try {
            return await checkTranslator(source, target, signal);
          } catch (error) {
            if (error.name === 'Error') {
              throw new Error(source + ' → ' + target + ' 方向不可用。' + error.message);
            }
            throw error;
          }
        }));
        if (signal.aborted) throw cancelled();
        await Promise.all([
          prepareSpeech(Speech, missing, signal, status),
          ...plans.map((translation, index) => prepareTranslator(translation, signal, status).then(model => {
            if (signal.aborted) model?.destroy();
            else models[index] = model;
          }))
        ]);
        if (signal.aborted) throw cancelled();
        const detector = await installedDetector(signal);
        if (signal.aborted) { detector?.destroy(); throw cancelled(); }
        this.prepared = { Speech, quality, from, to, bidirectional:true, translator:models[0], reverseTranslator:models[1], detector };
        status('两种语音及双向翻译已就绪。');
      } catch (error) {
        const aborted = signal.aborted;
        request.abort();
        for (const model of models) model?.destroy();
        if (aborted) throw cancelled();
        if (error.name === 'NotAllowedError' || error.name === 'AbortError') {
          throw new Error('请再次点击准备语言，并允许 Chrome 下载所需的语言包。');
        }
        if (error.name === 'NotSupportedError') throw new Error('Chrome 无法安装所选的本机语言包。请检查可用空间、网络限制或更换语言。');
        if (error.name === 'Error') throw error;
        throw new Error('无法准备本机语言包。请检查网络、磁盘空间及 Chrome 版本后重试。');
      } finally {
        if (this.preparing === request) this.preparing = null;
      }
    }

    // Keep the display chooser in the click task. In particular, never await model
    // preparation or microphone permission before invoking getDisplayMedia().
    async start(source, testOnly = false) {
      if (this.disposed) throw cancelled();
      if (this.run) throw new Error('已经在采集声音，请先停止。');
      if (this.preparing || (!testOnly && !this.prepared)) throw new Error('请先准备语言。');
      if (!['mic', 'system', 'both'].includes(source)) throw new Error('请选择声音来源。');
      if (!window.AudioContext || !navigator.mediaDevices) throw new Error('没有可用的音频设备接口，请在桌面 Chrome 中打开应用。');
      const run = this.run = {
        capture: new AbortController(), output: new AbortController(), streams: [],
        meters: [], lanes: [], queues: [], ready: false, closing: false,
        model: this.prepared, source
      };
      try {
        run.context = new AudioContext({ latencyHint: 'interactive' });
        const awake = run.context.resume();
        awake.catch(quiet);
        if (source !== 'mic') await this._input(run, 'system');
        if (source !== 'system') await this._input(run, 'mic');
        await bounded(watch(awake, run.capture.signal), 5000);
        if (run.closing) throw cancelled();
        if (run.context.state !== 'running') throw new Error('声音处理已暂停，请重新点击开始。');
        run.meterTimer = setInterval(() => {
          for (const meter of run.meters) {
            const {kind, analyser, samples} = meter;
            analyser.getFloatTimeDomainData(samples);
            let power = 0;
            for (const v of samples) power += v * v;
            const rms = Math.sqrt(power / samples.length);
            // Continuous recognition may provide one speechstart for the
            // entire session. Keep an independent silence boundary per input.
            if (rms > 0.006) {
              const now = performance.now();
              if (now - meter.lastVoice > 950) meter.turn++;
              meter.lastVoice = now;
            }
            this.emit.level(kind, Math.min(1, rms * 4));
          }
        }, 100);
        if (!testOnly) {
          this.emit.status('正在连接…');
          run.early = new Map();
          await watch(this._openLanes(run, run.model), run.capture.signal);
          if (run.closing) throw cancelled();
          // The UI creates its session after start() resolves. A fast recognizer
          // can deliver text while its peers are still connecting.
          if (run.early.size) setTimeout(() => this._flushEarly(run), 0);
        }
        run.ready = true;
        this.emit.status(testOnly ? '正在检测声音…' : '正在本机识别…');
      } catch (error) {
        if (this.run === run) await this.stop();
        if (run.startError) throw run.startError;
        if (error.name === 'AbortError' || error.name === 'Error') throw error;
        throw new Error('无法启动本机音频处理，请检查权限和设备后重试。');
      }
    }

    _flushEarly(run) {
      if (this.run !== run || !run.ready || run.output.signal.aborted || !run.early?.size) return;
      for (const row of run.early.values()) this.emit.line(row);
      run.early.clear();
    }

    _line(run, row) {
      if (!run.ready) {
        if (row.withdrawn) run.early.delete(row.id);
        else run.early.set(row.id, {...row});
        return;
      }
      this._flushEarly(run);
      this.emit.line({...row});
    }

    async _input(run, kind) {
      const { signal } = run.capture;
      if (signal.aborted) throw cancelled();
      const system = kind === 'system';
      this.emit.status(system ? '请选择标签页或整个屏幕，并勾选共享音频。' : '请允许访问麦克风。');
      let stream;
      try {
        const prompt = system
          ? navigator.mediaDevices.getDisplayMedia(displayOptions())
          : navigator.mediaDevices.getUserMedia({
              video: false, audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }
            });
        stream = await watch(prompt, signal, release);
      } catch (error) {
        if (signal.aborted) throw cancelled();
        throw captureError(error, kind);
      }
      if (signal.aborted) { release(stream); throw cancelled(); }
      // Chrome requires video in the chooser. Never read, render or record it.
      stream.getVideoTracks().forEach(track => track.stop());
      run.streams.push(stream);
      const audio = stream.getAudioTracks().find(track => track.readyState === 'live');
      if (!audio) throw new Error(system
        ? '未收到共享音频。请重新选择整个屏幕或 Chrome 标签页，并勾选共享音频。'
        : '未收到麦克风声音。请检查设备和访问权限。');
      audio.addEventListener('ended', () => this._fail(run, system
        ? '电脑声音共享已结束。请重新点击开始，并勾选共享音频。'
        : '麦克风已断开。请检查设备后重新开始。'), { once: true, signal });
      const node = run.context.createMediaStreamSource(stream);
      const analyser = run.context.createAnalyser();
      analyser.fftSize = 1024;
      node.connect(analyser);
      run.meters.push({ kind, audio, analyser, samples: new Float32Array(analyser.fftSize) });
    }

    _openLanes(run, model) {
      // Chrome accepts one language per recognizer. Both listen to the exact
      // same track. A source owns its own timing and never decides direction.
      const routes = [model, flip(model)].map(({from, to, translator}) => {
        const queue = { translator, jobs:new Map() };
        run.queues.push(queue);
        const segmenter = new Intl.Segmenter(from, {granularity:'word'});
        return { from, to, lang:language(from), segmenter, queue };
      });
      const starting = [];
      for (const input of run.meters) {
        input.routes = routes;
        input.turn = 0;
        input.pending = new Set();
        input.recent = [];
        for (const route of routes) {
          const lane = {input, track:input.audio, route, retries:0};
          run.lanes.push(lane);
          starting.push(this._listen(run, lane));
          if (run.closing) throw cancelled();
        }
      }
      return Promise.all(starting);
    }

    _listen(run, lane) {
      if (run.closing || this.run !== run) return;
      if (lane.track.readyState !== 'live') throw new Error('音频轨道已停止，请重新开始。');
      const rec = localRecognition(run.model.Speech, lane.route.from, run.model.quality);
      const limitation = run.source === 'both' ? dualInputError : concurrentError;
      const partials = new Map();
      let committed = 0;
      const active = () => this.run === run && lane.rec === rec && !run.output.signal.aborted;
      lane.rec = rec;
      lane.ended = new Promise(resolve => { lane.resolveEnd = resolve; });
      let started;
      const listening = new Promise(resolve => { started = resolve; });
      const connected = () => {
        if (!started || !active() || run.closing) return;
        clearTimeout(lane.startTimer);
        started();
        started = null;
      };
      lane.startTimer = setTimeout(() => {
        if (active() && started) this._fail(run, recognitionFailed);
      }, 10000);
      rec.onstart = connected;
      let onset;
      rec.onspeechstart = () => { onset = performance.now(); };
      lane.finalize = () => {
        for (const candidate of partials.values()) {
          if (!candidate.phrase.closed) this._update(run, candidate, candidate.text, true, candidate.confidence);
        }
        partials.clear();
      };
      rec.onresult = event => {
        if (!active()) return;
        connected();
        // The Web Speech result list can shrink when interim hypotheses
        // disappear. Do not turn withdrawn text into a final on stop().
        for (const [i, partial] of partials) {
          if (i < event.results.length) continue;
          partials.delete(i);
          this._withdraw(run, partial);
        }
        for (let i = Math.max(event.resultIndex, committed); i < event.results.length; i++) {
          const result = event.results[i];
          if (!result) continue;
          let partial = partials.get(i);
          const raw = transcript(result[0]?.transcript || '');
          let prefix = partial?.prefix || '';
          let text = afterPrefix(raw, prefix) || (result.isFinal && partial?.text);
          if (!text) {
            if (partial) {
              partials.delete(i);
              this._withdraw(run, partial);
            }
            continue;
          }
          lane.retries = 0;
          // Chrome exposes audio timestamps only on some builds. They use a
          // recognizer-relative clock, so avoid comparing them after a restart.
          const {audioStartTime:start, audioEndTime:end} = result;
          const span = !lane.input.restarted && Number.isFinite(start) && Number.isFinite(end) && end > start
            ? {start, end} : null;
          // A delayed confirmation may arrive during the next speaker's
          // turn. Keep it on the same row. If the engine appends new words,
          // move only the suffix to the new turn and let its two models vote.
          if (partial && !partial.phrase.closed && partial.phrase.turn !== lane.input.turn) {
            const old = normalized(partial.text), next = normalized(text);
            const suffix = afterPrefix(text, old);
            const appended = suffix && suffix !== text;
            if (appended || (!next.startsWith(old) && !old.startsWith(next))) {
              if (appended) {
                prefix += old;
                text = suffix;
              } else prefix = '';
              if (partial.phrase.candidates.size > 1 && bestMatch(partial.phrase).candidate !== partial) this._withdraw(run, partial);
              else this._update(run, partial, partial.text, true, partial.confidence);
              partials.delete(i);
              partial = null;
            }
          }
          const candidate = partial && !partial.phrase.closed ? partial : this._candidate(lane, text, onset, span, result.isFinal);
          candidate.prefix = prefix;
          if (span) candidate.span = span;
          if (result.isFinal) {
            partials.delete(i);
            committed = i + 1;
          } else partials.set(i, candidate);
          if (!candidate.phrase.closed) this._update(run, candidate, text, result.isFinal, result[0]?.confidence);
        }
      };
      rec.onerror = event => {
        if (!active() || run.closing || event.error === 'no-speech') return;
        const message = {
          'audio-capture': '音频输入已中断，请检查声音设备后重试。',
          'not-allowed': '没有本机识别权限，请检查 Chrome 设置。',
          'service-not-allowed': '本机语音识别受到限制，请检查 Chrome 设置或联系管理员。',
          'language-not-supported': noSpeechPack,
          network: '本机语音服务不可用，请检查已安装的语音包。本次不会切换到云端。'
        }[event.error];
        if (event.error === 'language-not-supported') run.invalid = true;
        // A permission or model error is specific to the affected input.
        // Don't imply unsupported concurrency for those recoverable errors.
        const detail = message || limitation;
        const source = lane.input.kind === 'mic' ? '麦克风' : '电脑声音';
        this._fail(run, run.source === 'both' ? source + ' · ' + detail : detail);
      };
      const began = performance.now();
      rec.onend = () => {
        if (!active()) return;
        clearTimeout(lane.startTimer);
        lane.finalize();
        lane.rec = null;
        lane.resolveEnd();
        if (run.closing) return;
        if (started || !run.ready) return this._fail(run, recognitionFailed);
        lane.input.restarted = true;
        lane.retries = performance.now() - began > 8000 ? 0 : lane.retries + 1;
        if (lane.retries > 4) return this._fail(run, limitation);
        lane.retryTimer = setTimeout(() => {
          try { this._listen(run, lane); }
          catch (error) { this._fail(run, error.message); }
        }, 150 * (lane.retries + 1));
      };
      try { rec.start(lane.track); }
      catch {
        clearTimeout(lane.startTimer);
        lane.rec = null;
        lane.resolveEnd();
        const failedAt = run.lanes.indexOf(lane);
        if (failedAt > 0) throw new Error(failedAt > 1 ? dualInputError : concurrentError);
        throw new Error(recognitionFailed);
      }
      return listening;
    }

    // Indices belong to one recognizer and reset on restart. Match the oldest
    // compatible utterance on this track. A recognizer can return a burst of
    // multiple sentences before its peer delivers even the first one.
    _candidate(lane, text, onset, span, final) {
      const {input} = lane;
      const overlaps = other => !span || !other || (span.start < other.end && other.start < span.end);
      let phrase;
      for (const pending of input.pending) {
        if (pending.candidates.has(lane) || onset > pending.finalAt) continue;
        const peer = pending.candidates.values().next().value;
        if (pending.turn !== input.turn && !(span && peer.span)) continue;
        if (!overlaps(peer.span)) continue;
        phrase = pending;
        break;
      }
      if (!phrase) {
        const duplicate = input.recent.findIndex(p => p.missing === lane && !(onset > p.ended) &&
          overlaps(p.span) && performance.now() - p.ended < 1000 && normalized(text) === p.key);
        if (duplicate >= 0) {
          if (final) input.recent.splice(duplicate, 1);
          return {phrase:{closed:true}};
        }
        phrase = {
          turn:input.turn,
          candidates:new Map(),
          row:{id:crypto.randomUUID(), channel:input.kind, original:'', translation:'', final:false}
        };
        input.pending.add(phrase);
      }
      const candidate = {lane, phrase};
      phrase.candidates.set(lane, candidate);
      return candidate;
    }

    _withdraw(run, {lane, phrase}) {
      if (phrase.closed) return;
      const {input} = lane;
      const {row, candidates} = phrase;
      candidates.delete(lane);
      if (candidates.size) {
        if (phrase.finalAt !== undefined) this._settle(run, input, phrase);
        else this._publish(run, row, bestMatch(phrase), false);
        return;
      }
      input.pending.delete(phrase);
      clearTimeout(phrase.timer);
      phrase.closed = true;
      for (const queue of run.queues) {
        queue.jobs.delete(row.id);
        if (queue.translating?.row === row) queue.translating.request.abort();
      }
      Object.assign(row, {withdrawn:true, original:'', translation:''});
      this._line(run, row);
    }

    _update(run, candidate, text, final, confidence) {
      const {lane, phrase} = candidate;
      const {input} = lane;
      candidate.revised ||= Boolean(candidate.text);
      candidate.text = text;
      candidate.final = final;
      candidate.confidence = Number.isFinite(confidence) && confidence >= 0 && confidence <= 1 ? confidence : candidate.confidence ?? 0.5;
      if (final) {
        phrase.finalAt ??= performance.now();
        if (phrase.candidates.size === 2) {
          this._settle(run, input, phrase);
          return;
        }
      } else {
        this._publish(run, phrase.row, bestMatch(phrase), false);
      }
      if (phrase.finalAt !== undefined && !run.closing && !phrase.timer) {
        // Chrome can deliver the same utterance a little later on the other
        // language. Give it time to finish without delaying live interim text.
        phrase.timer = setTimeout(() => this._settle(run, input, phrase), candidateWait);
      }
    }

    _settle(run, input, phrase) {
      if (phrase.closed) return;
      clearTimeout(phrase.timer);
      const candidates = [...phrase.candidates.values()];
      // A peer's final is never permission to commit a provisional transcript.
      if (candidates.some(c => !c.final) && !run.output.signal.aborted) {
        this._publish(run, phrase.row, bestMatch(phrase), false);
        return;
      }
      input.pending.delete(phrase);
      phrase.closed = true;
      if (run.output.signal.aborted) return;
      if (candidates.length === 1) {
        const missing = run.lanes.find(lane => lane.input === input && !phrase.candidates.has(lane));
        input.recent.push({missing, ended:performance.now(), key:normalized(candidates[0].text), span:candidates[0].span});
        if (input.recent.length > 8) input.recent.shift();
      }
      const finish = () => {
        if (run.output.signal.aborted) return;
        const winner = bestMatch(phrase);
        this._publish(run, phrase.row, winner, true);
      };
      if (!run.model.detector) return finish();
      const results = candidates.map(c => detect(run.model.detector, input.routes, c, run.output.signal));
      // Run detection in parallel but commit in the original speaking order.
      input.resolving = Promise.all([input.resolving, bounded(Promise.all(results), 120)]).then(finish);
    }

    _publish(run, row, {text, route}, final) {
      // A missing clock colon is safe to restore only with explicit time context.
      if (language(route.from) === 'en' && /\d/.test(text)) {
        text = text.replace(/\b((?:(?:starts?|begins?|ends?|meet|arrives?|leaves?|depart(?:s)?)\s+at|scheduled\s+for|moved\s+to)\s+)(1[0-2]|[1-9])([0-5][0-9])(?=\s+(?:(?:today|tomorrow|this|yesterday|in the)\s+(?:morning|afternoon|evening|night)|[ap]\.?m)\b)/gi, '$1$2:$3');
      }
      const changed = row.original !== text || row.from !== route.from;
      if (!changed && row.final === final) return;
      if (changed || final) {
        // A corrected direction must invalidate even an identical source text
        // and any outstanding work in the other translation queue.
        for (const queue of run.queues) {
          const active = queue.translating;
          if (changed) queue.jobs.delete(row.id);
          if (active?.row === row && (row.from !== route.from || (final && active.original !== text))) {
            active.request.abort();
          }
        }
        if (changed) row.translation = '';
      }
      Object.assign(row, {original:text, final, from:route.from, to:route.to});
      this._line(run, row);
      const {queue} = route;
      if (row.translation || run.output.signal.aborted) return;
      if (queue.translating?.row === row && queue.translating.original === text && !queue.translating.request.signal.aborted) return;
      queue.jobs.set(row.id, row);
      if (queue.jobs.size > 48) {
        queue.jobs.delete(queue.jobs.keys().next().value);
        this.emit.status('翻译暂时跟不上说话速度，部分字幕仅保留原文。');
      }
      if (!queue.worker) queue.worker = Promise.resolve().then(() => this._translate(run, queue));
    }

    async _translate(run, queue) {
      const { signal } = run.output;
      try {
        while (queue.jobs.size && !signal.aborted) {
          const row = queue.jobs.values().next().value;
          if (!row.final) await new Promise(resolve => setTimeout(resolve, 220));
          if (signal.aborted) return;
          if (!queue.jobs.delete(row.id) || row.translation) continue;
          const {original, from} = row;
          const request = new AbortController();
          queue.translating = { row, original, request };
          const abort = () => request.abort();
          signal.addEventListener('abort', abort, { once: true });
          const timer = setTimeout(abort, 6000);
          try {
            const text = await watch(queue.translator.translate(original, { signal: request.signal }), request.signal);
            if (signal.aborted || request.signal.aborted || row.original !== original || row.from !== from) continue;
            if (!text.trim()) throw new Error('空译文');
            row.translation = text.trim();
            this._line(run, row);
          } catch {
            if (!signal.aborted && row.final && row.original === original && row.from === from) this.emit.status(untranslated);
          } finally {
            queue.translating = null;
            clearTimeout(timer);
            signal.removeEventListener('abort', abort);
          }
        }
      } finally { queue.worker = null; }
    }

    _fail(run, message) {
      if (this.run !== run || run.closing) return;
      if (!run.ready) run.startError = new Error(message);
      const stopped = this.stop();
      if (run.ready) stopped.then(() => { if (!this.disposed && !this.run) this.emit.error(message); });
    }

    stop() {
      this.preparing?.abort();
      this.preparing = null;
      const run = this.run;
      if (!run) return Promise.resolve();
      if (run.closing) return run.closed;
      run.closing = true;
      run.closed = this._stop(run);
      return run.closed;
    }

    async _retire(lane) {
      clearTimeout(lane.retryTimer);
      clearTimeout(lane.startTimer);
      if (lane.rec && !this.disposed && this.run?.ready) {
        try { lane.rec.stop(); } catch { lane.resolveEnd(); }
        if (lane.rec) await bounded(lane.ended, 1000);
      }
      if (lane.rec) {
        const rec = lane.rec;
        lane.rec = null;
        try { rec.abort(); } catch {}
      }
      if (!this.disposed && this.run?.ready) lane.finalize?.();
    }

    async _stop(run) {
      this._flushEarly(run);
      if (!run.ready) run.output.abort();
      run.capture.abort();
      clearInterval(run.meterTimer);
      const draining = Promise.all(run.lanes.map(lane => this._retire(lane)));
      for (const stream of run.streams) release(stream);
      for (const { kind } of run.meters) this.emit.level(kind, 0);
      const closed = run.context?.close().catch(quiet);
      await draining;
      for (const input of run.meters) {
        if (input.pending) for (const phrase of input.pending) this._settle(run, input, phrase);
      }
      if (!this.disposed) {
        await Promise.all(run.meters.map(input => input.resolving));
        const workers = run.queues.map(queue => queue.worker).filter(Boolean);
        if (workers.length) await bounded(Promise.all(workers), 2200);
        if (!this.disposed && run.queues.some(q => q.translating || q.jobs.size)) {
          this.emit.status(untranslated);
        }
      }
      run.output.abort();
      for (const queue of run.queues) queue.jobs.clear();
      if (run.invalid) {
        releaseModels(this.prepared);
        this.prepared = null;
      }
      if (closed) await bounded(closed, 500);
      if (this.run === run) this.run = null;
    }

    dispose() {
      this.disposed = true;
      this.run?.output.abort();
      for (const lane of this.run?.lanes || []) lane.resolveEnd?.();
      const stopped = this.stop();
      releaseModels(this.prepared);
      this.prepared = null;
      return stopped;
    }
  }

  window.LiveEngine = LiveEngine;
})();

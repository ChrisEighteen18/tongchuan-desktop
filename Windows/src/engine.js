(() => {
  'use strict';

  const cancelled = () => new DOMException('操作已取消。', 'AbortError');
  const unsupported = '当前浏览器不支持本机语音识别。请使用最新版桌面 Google Chrome，应用不会切换到云端识别。';
  const noSpeechPack = '本机无法识别这种原文语言。请更新 Chrome 或更换原文语言。';
  const noTranslator = '当前 Chrome 不支持这组本机翻译语言。请更换语言，或选择相同语言仅转写。';
  const concurrentError = '此设备无法同时识别两路声音。请改用单个声音来源，在同传中手动切换翻译方向。';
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

  function localRecognition(Speech, from) {
    if (!Speech?.available || !Speech.install) throw new Error(unsupported);
    const recognition = new Speech();
    if (!('processLocally' in recognition)) throw new Error(unsupported);
    recognition.processLocally = true;
    if (recognition.processLocally !== true) throw new Error(unsupported);
    recognition.lang = from;
    recognition.continuous = true;
    recognition.interimResults = true;
    recognition.maxAlternatives = 1;
    return recognition;
  }

  async function checkSpeech(Speech, from, signal) {
    localRecognition(Speech, from);
    const options = { langs: [from], processLocally: true };
    const state = await watch(Speech.available(options), signal);
    if (state === 'available') return null;
    if (state !== 'downloadable' && state !== 'downloading') throw new Error(noSpeechPack);
    return options;
  }

  async function prepareSpeech(Speech, plans, signal, status) {
    const missing = plans.filter(Boolean);
    if (!missing.length) return;
    status('正在安装本机语音包，首次准备可能需要几分钟…');
    const options = { langs: missing.flatMap(plan => plan.langs), processLocally: true };
    const installed = await watch(Speech.install(options), signal);
    const states = await Promise.all(missing.map(plan => watch(Speech.available(plan), signal)));
    if (!installed || states.some(state => state !== 'available')) {
      throw new Error('语音包未安装完成。请检查网络、磁盘空间和下载许可后重试。');
    }
  }

  async function checkTranslator(from, to, signal) {
    const sourceLanguage = language(from), targetLanguage = language(to);
    if (sourceLanguage === targetLanguage) return null;
    const api = window.Translator;
    if (!api?.availability || !api.create) throw new Error(noTranslator);
    const pair = { sourceLanguage, targetLanguage };
    const state = await watch(api.availability(pair), signal);
    if (!['available', 'downloadable', 'downloading'].includes(state)) throw new Error(noTranslator);
    return { api, pair, state };
  }

  async function prepareTranslator(plan, signal, status) {
    if (!plan) return null;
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
      this.reversed = false;
    }

    async prepare({ from, to, bidirectional = false }) {
      if (this.disposed) throw cancelled();
      if (this.run) throw new Error('请先停止当前的声音采集。');
      this.preparing?.abort();
      this.preparing = null;
      if (!from || !to) throw new Error('请选择原文语言和译文语言。');
      this.reversed = false;
      bidirectional = Boolean(bidirectional && language(from) !== language(to));
      if (this.prepared?.bidirectional === bidirectional) {
        if (this.prepared.from === from && this.prepared.to === to) return;
        if (bidirectional && this.prepared.from === to && this.prepared.to === from) {
          this.prepared = flip(this.prepared);
          return;
        }
      }
      releaseModels(this.prepared);
      this.prepared = null;
      const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
      const request = this.preparing = new AbortController();
      const { signal } = request;
      const directions = bidirectional ? [[from,to],[to,from]] : [[from,to]];
      const models = [];
      const status = text => { if (this.preparing === request && !signal.aborted) this.emit.status(text); };
      try {
        status('正在检查本机语言支持…');
        // No capture or downloads until every requested direction is supported.
        const plans = await Promise.all(directions.map(async ([source,target]) => {
          try {
            return await Promise.all([
              checkSpeech(Speech, source, signal), checkTranslator(source, target, signal)
            ]);
          } catch (error) {
            if (bidirectional && error.name === 'Error') {
              throw new Error(source + ' → ' + target + ' 方向不可用。' + error.message + ' 也可切换到单向翻译。');
            }
            throw error;
          }
        }));
        if (signal.aborted) throw cancelled();
        await Promise.all([
          prepareSpeech(Speech, plans.map(plan => plan[0]), signal, status),
          ...plans.map(([,translation], index) => prepareTranslator(translation, signal, status).then(model => {
            if (signal.aborted) model?.destroy();
            else models[index] = model;
          }))
        ]);
        if (signal.aborted) throw cancelled();
        this.prepared = { Speech, from, to, bidirectional, translator: models[0], reverseTranslator: models[1] };
        status(bidirectional ? '两种语音及双向翻译已就绪。' : models[0] ? '本机语音与翻译已就绪。' : '本机语音已就绪，将仅显示原文。');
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
        meters: [], lanes: [], queues: new Map(), ready: false, closing: false, swapping: false,
        model: this.prepared, testOnly, source, split: !testOnly && source === 'both' && this.prepared.bidirectional
      };
      try {
        run.context = new AudioContext({ latencyHint: 'interactive' });
        const awake = run.context.resume();
        awake.catch(quiet);
        if (!testOnly && !run.split) {
          run.mix = run.context.createMediaStreamDestination();
          run.mix.channelCount = 1;
          run.track = run.mix.stream.getAudioTracks()[0];
          if (!run.track) throw new Error('无法创建可用的音频轨道。');
          run.track.addEventListener('ended', () => this._fail(run, '声音处理已中断，请重新开始。'),
            { once: true, signal: run.capture.signal });
        }
        if (source !== 'mic') await this._input(run, 'system', source === 'both');
        if (source !== 'system') await this._input(run, 'mic', source === 'both');
        await bounded(watch(awake, run.capture.signal), 5000);
        if (run.closing) throw cancelled();
        if (run.context.state !== 'running') throw new Error('声音处理已暂停，请重新点击开始。');
        run.meterTimer = setInterval(() => {
          for (const { kind, analyser, samples } of run.meters) {
            analyser.getFloatTimeDomainData(samples);
            let power = 0;
            for (const v of samples) power += v * v;
            this.emit.level(kind, Math.min(1, Math.sqrt(power / samples.length) * 4));
          }
        }, 100);
        if (!testOnly) this._openLanes(run, run.model);
        run.ready = true;
        this.emit.status(testOnly ? '正在检测声音…' : '正在本机识别…');
      } catch (error) {
        if (this.run === run) await this.stop();
        if (run.startError) throw run.startError;
        if (error.name === 'AbortError' || error.name === 'Error') throw error;
        throw new Error('无法启动本机音频处理，请检查权限和设备后重试。');
      }
    }

    async _input(run, kind, dual) {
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
      if (run.mix) {
        const volume = run.context.createGain();
        volume.gain.value = dual ? 0.5 : 1;
        analyser.connect(volume);
        volume.connect(run.mix);
      }
    }

    _openLanes(run, model) {
      // In conversation mode each input has its own recognizer, language and
      // translation queue. For one-way interpretation retain the shared mix.
      const sources = run.split ? run.meters : [{kind:run.source, audio:run.track}];
      run.lanes = sources.map(({kind, audio}) => {
        const direction = run.split && kind === 'mic' ? flip(model) : model;
        const {from, to, translator} = direction;
        if (translator && !run.queues.has(translator)) {
          run.queues.set(translator, { translator, jobs:new Map() });
        }
        return {channel:kind, track:audio, from, to, queue:run.queues.get(translator), retries:0};
      });
      for (const lane of run.lanes) {
        this._listen(run, lane);
        if (run.closing) throw cancelled();
      }
    }

    // Stop only recognition. Shared display and microphone audio tracks stay
    // open until the user pauses or ends, so there is no second screen chooser.
    async swapDirections() {
      if (this.disposed) throw cancelled();
      const run = this.run;
      const old = this.prepared;
      if (this.preparing || (run && (!run.ready || run.closing || run.swapping || run.testOnly))) {
        throw new Error('请等待当前操作完成后再切换方向。');
      }
      if (!old?.bidirectional) throw new Error('请先准备双向翻译语言。');
      const next = flip(old);
      if (run) {
        run.swapping = true;
        try {
          await this._drainLanes(run);
          if (run.closing) throw cancelled();
          try {
            this._openLanes(run, next);
            run.model = next;
          } catch (error) {
            if (run.closing) throw cancelled();
            await this._drainLanes(run);
            if (run.closing) throw cancelled();
            try { this._openLanes(run, old); }
            catch (failure) {
              this._fail(run, failure.message);
              await run.closed;
              throw failure;
            }
            throw new Error('切换失败，已恢复原方向。' + error.message);
          }
        } finally { run.swapping = false; }
      }
      this.prepared = next;
      this.reversed = !this.reversed;
      return {from:next.from, to:next.to};
    }

    _listen(run, lane) {
      if (run.closing || this.run !== run || lane.retiring) return;
      if (lane.track.readyState !== 'live') throw new Error('音频轨道已停止，请重新开始。');
      const rec = localRecognition(run.model.Speech, lane.from);
      const partials = new Map();
      let committed = 0;
      const active = () => this.run === run && lane.rec === rec && !run.output.signal.aborted;
      lane.rec = rec;
      lane.ended = new Promise(resolve => { lane.resolveEnd = resolve; });
      lane.finalize = () => {
        for (const row of partials.values()) this._publish(run, lane, row, row.original, true);
        partials.clear();
      };
      rec.onresult = event => {
        if (!active()) return;
        for (let i = Math.max(event.resultIndex, committed); i < event.results.length; i++) {
          const result = event.results[i];
          const text = result[0]?.transcript.trim();
          if (!text) continue;
          lane.retries = 0;
          const row = partials.get(i) || {
            id: crypto.randomUUID(), original: '', translation: '', final: false,
            channel: lane.channel, from: lane.from, to: lane.to
          };
          if (result.isFinal) {
            partials.delete(i);
            committed = i + 1;
          } else partials.set(i, row);
          this._publish(run, lane, row, text, result.isFinal);
        }
      };
      rec.onerror = event => {
        if (!active() || run.closing || lane.retiring || event.error === 'no-speech') return;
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
        const detail = message || (run.split ? concurrentError : '本机语音识别中断，请重新开始。');
        const source = lane.channel === 'mic' ? '麦克风' : '电脑声音';
        this._fail(run, run.split ? source + ' · ' + detail : detail);
      };
      const began = performance.now();
      rec.onend = () => {
        if (!active()) return;
        lane.finalize();
        lane.rec = null;
        lane.resolveEnd();
        if (run.closing || lane.retiring) return;
        lane.retries = performance.now() - began > 8000 ? 0 : lane.retries + 1;
        if (lane.retries > 4) return this._fail(run, run.split ? concurrentError : '语音服务反复中断，请检查声音来源和本机语言包。');
        lane.retryTimer = setTimeout(() => {
          try { this._listen(run, lane); }
          catch (error) { this._fail(run, error.message); }
        }, 150 * (lane.retries + 1));
      };
      try { rec.start(lane.track); }
      catch {
        lane.rec = null;
        lane.resolveEnd();
        throw new Error(run.split ? concurrentError : '无法从所选音轨启动本机识别，请更新 Chrome 并重新准备语言。');
      }
    }

    _publish(run, lane, row, text, final) {
      const changed = row.original !== text;
      if (!changed && row.final === final) return;
      row.original = text;
      row.final = final;
      if (changed) row.translation = '';
      this.emit.line({ ...row });
      const queue = lane.queue;
      if (!queue || row.translation || run.output.signal.aborted) return;
      if (changed && final && queue.translating?.row === row) queue.translating.request.abort();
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
          const original = row.original;
          const request = new AbortController();
          queue.translating = { row, request };
          const abort = () => request.abort();
          signal.addEventListener('abort', abort, { once: true });
          const timer = setTimeout(abort, 6000);
          try {
            const text = await watch(queue.translator.translate(original, { signal: request.signal }), request.signal);
            if (signal.aborted || row.original !== original) continue;
            if (!text.trim()) throw new Error('空译文');
            row.translation = text.trim();
            this.emit.line({ ...row });
          } catch {
            if (!signal.aborted && row.final && row.original === original) this.emit.status('部分字幕未能翻译，已保留原文。');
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

    _drainLanes(run) {
      return Promise.all(run.lanes.map(lane => {
        if (!lane.draining) lane.draining = this._retire(lane);
        return lane.draining;
      }));
    }

    async _retire(lane) {
      lane.retiring = true;
      clearTimeout(lane.retryTimer);
      if (lane.rec && !this.disposed) {
        try { lane.rec.stop(); } catch { lane.resolveEnd(); }
        if (lane.rec) await bounded(lane.ended, 1000);
      }
      if (lane.rec) {
        const rec = lane.rec;
        lane.rec = null;
        try { rec.abort(); } catch {}
      }
      if (!this.disposed) lane.finalize?.();
    }

    async _stop(run) {
      run.capture.abort();
      clearInterval(run.meterTimer);
      const draining = this._drainLanes(run);
      for (const stream of run.streams) release(stream);
      for (const { kind } of run.meters) this.emit.level(kind, 0);
      run.track?.stop();
      const closed = run.context?.close().catch(quiet);
      await draining;
      if (!this.disposed) {
        const workers = [...run.queues.values()].map(queue => queue.worker).filter(Boolean);
        if (workers.length) await bounded(Promise.all(workers), 2200);
      }
      run.output.abort();
      for (const queue of run.queues.values()) queue.jobs.clear();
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

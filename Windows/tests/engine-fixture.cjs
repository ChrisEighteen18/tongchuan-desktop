'use strict';
// Deterministic browser API substitutes shared by engine unit tests and
// the optional JSDOM integration suite. No data is captured or downloaded.
const assert = require('node:assert/strict');
class Track extends EventTarget {
  constructor(kind) { super(); this.kind = kind; this.readyState = 'live'; }
  stop() { this.readyState = 'ended'; }
  disconnect() { this.stop(); this.dispatchEvent(new Event('ended')); }
}
function stream(audio = true, video = false) {
  const tracks = [audio && new Track('audio'), video && new Track('video')].filter(Boolean);
  return {
    getTracks: () => tracks,
    getAudioTracks: () => tracks.filter(t => t.kind === 'audio'),
    getVideoTracks: () => tracks.filter(t => t.kind === 'video')
  };
}

function mockDevices() {
  const seen = {
    events:[], lines:[], levels:[], errors:[], states:[], models:[], devices:[],
    contexts:[], starts:[], checks:[], installs:[], translated:[], gains:[]
  };
  class Speech {
    static async available(options) { seen.checks.push(options); return 'available'; }
    static async install(options) { seen.installs.push(options); return true; }
    constructor() { this.processLocally = false; }
    start(track) {
      assert.equal(this.processLocally, true);
      assert.equal(track.kind, 'audio');
      assert.equal(track.readyState, 'live');
      this.track = track;
      seen.starts.push(this);
      this.onstart?.();
    }
    stop() { this.onend(); }
    abort() { this.aborted = true; this.onend(); }
    result(text, isFinal = false, index = 0, confidence) {
      const results = [];
      results[index] = Object.assign([{ transcript: text, confidence }], { isFinal });
      this.onresult({ resultIndex: index, results });
    }
  }
  const Translator = {
    async availability(options) { seen.languagePair = options; return 'available'; },
    async create(options) {
      const model = {
        options,
        destroy() { this.destroyed = true; },
        async translate(value) { seen.translated.push(value); return '译' + value; }
      };
      seen.models.push(model);
      return model;
    }
  };
  const media = {
    async getDisplayMedia(options) {
      seen.events.push('system');
      seen.display = options;
      const system = stream(true, true);
      seen.devices.push(system);
      return system;
    },
    async getUserMedia(options) {
      seen.events.push('mic');
      seen.microphone = options;
      const mic = stream();
      seen.devices.push(mic);
      return mic;
    }
  };
  class AudioContext {
    constructor() { seen.contexts.push(this); }
    async resume() { this.state = 'running'; }
    async close() { this.state = 'closed'; }
    createMediaStreamDestination() { return this.mix = { stream: stream() }; }
    createMediaStreamSource() { return { connect() {} }; }
    createAnalyser() { return { connect() {}, getFloatTimeDomainData(a) { a.fill(0.125); } }; }
    createGain() { const gain = { gain: {}, connect() {} }; seen.gains.push(gain); return gain; }
  }
  return { Speech, Translator, AudioContext, media, seen };
}

module.exports = {mockDevices,stream};

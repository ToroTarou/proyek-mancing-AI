/**
 * Procedural Web Audio API synthesizer (zero external audio files).
 * Activates automatically on the user's first interaction.
 */
export class AudioManager {
  constructor() {
    this.ctx = null;
    this.masterGain = null;
    this.muted = false;
    this.initialized = false;

    this.reelClickCooldown = 0;
    this.tensionOsc = null;
    this.tensionGain = null;
  }

  init() {
    if (this.initialized) {
      if (this.ctx && this.ctx.state === 'suspended') {
        this.ctx.resume();
      }
      return;
    }

    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return;

    this.ctx = new AudioCtx();
    this.masterGain = this.ctx.createGain();
    this.masterGain.gain.value = this.muted ? 0 : 0.7;
    this.masterGain.connect(this.ctx.destination);

    this._startLakeAmbience();
    this._setupTensionWarningNode();
    this.initialized = true;
  }

  setMuted(muted) {
    this.muted = muted;
    if (this.masterGain && this.ctx) {
      this.masterGain.gain.setTargetAtTime(muted ? 0 : 0.7, this.ctx.currentTime, 0.04);
    }
  }

  toggleMute() {
    this.setMuted(!this.muted);
    return this.muted;
  }

  _createNoiseBuffer(seconds = 2.0, brown = false) {
    const sampleRate = this.ctx.sampleRate;
    const length = Math.floor(sampleRate * seconds);
    const buffer = this.ctx.createBuffer(1, length, sampleRate);
    const data = buffer.getChannelData(0);

    let lastOut = 0;
    for (let i = 0; i < length; i++) {
      const white = Math.random() * 2 - 1;
      if (brown) {
        lastOut = (lastOut + 0.02 * white) / 1.02;
        data[i] = lastOut * 3.2;
      } else {
        data[i] = white;
      }
    }
    return buffer;
  }

  _startLakeAmbience() {
    const noise = this.ctx.createBufferSource();
    noise.buffer = this._createNoiseBuffer(3.0, true);
    noise.loop = true;

    const filter = this.ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.value = 340;

    const gain = this.ctx.createGain();
    gain.gain.value = 0.14;

    noise.connect(filter);
    filter.connect(gain);
    gain.connect(this.masterGain);
    noise.start();
  }

  _setupTensionWarningNode() {
    const osc = this.ctx.createOscillator();
    osc.type = 'triangle';
    osc.frequency.value = 620;

    const gain = this.ctx.createGain();
    gain.gain.value = 0;

    osc.connect(gain);
    gain.connect(this.masterGain);
    osc.start();

    this.tensionOsc = osc;
    this.tensionGain = gain;
  }

  playCastWhoosh() {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;

    const src = this.ctx.createBufferSource();
    src.buffer = this._createNoiseBuffer(0.45, false);

    const filter = this.ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.Q.value = 2.2;
    filter.frequency.setValueAtTime(280, now);
    filter.frequency.exponentialRampToValueAtTime(1600, now + 0.24);
    filter.frequency.exponentialRampToValueAtTime(500, now + 0.4);

    const gain = this.ctx.createGain();
    gain.gain.setValueAtTime(0.001, now);
    gain.gain.linearRampToValueAtTime(0.28, now + 0.12);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.42);

    src.connect(filter);
    filter.connect(gain);
    gain.connect(this.masterGain);
    src.start(now);
    src.stop(now + 0.44);
  }

  playSplash(intensity = 1.0) {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;

    // Falling sine plop
    const osc = this.ctx.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(340 / Math.sqrt(intensity), now);
    osc.frequency.exponentialRampToValueAtTime(85, now + 0.16);

    const oscGain = this.ctx.createGain();
    oscGain.gain.setValueAtTime(0.22 * Math.min(1.5, intensity), now);
    oscGain.gain.exponentialRampToValueAtTime(0.001, now + 0.18);

    osc.connect(oscGain);
    oscGain.connect(this.masterGain);
    osc.start(now);
    osc.stop(now + 0.2);

    // Filtered noise splash burst
    const src = this.ctx.createBufferSource();
    src.buffer = this._createNoiseBuffer(0.45, false);

    const filter = this.ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(900, now);
    filter.frequency.exponentialRampToValueAtTime(320, now + 0.35);

    const nGain = this.ctx.createGain();
    nGain.gain.setValueAtTime(0.24 * Math.min(1.8, intensity), now);
    nGain.gain.exponentialRampToValueAtTime(0.001, now + 0.38);

    src.connect(filter);
    filter.connect(nGain);
    nGain.connect(this.masterGain);
    src.start(now);
    src.stop(now + 0.4);
  }

  playReelClick() {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;

    const osc = this.ctx.createOscillator();
    osc.type = 'square';
    osc.frequency.setValueAtTime(980 + Math.random() * 140, now);

    const gain = this.ctx.createGain();
    gain.gain.setValueAtTime(0.06, now);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.024);

    osc.connect(gain);
    gain.connect(this.masterGain);
    osc.start(now);
    osc.stop(now + 0.028);
  }

  playStrikeAlert() {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;
    const notes = [660, 990];

    notes.forEach((freq, idx) => {
      const osc = this.ctx.createOscillator();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, now + idx * 0.075);

      const gain = this.ctx.createGain();
      gain.gain.setValueAtTime(0.24, now + idx * 0.075);
      gain.gain.exponentialRampToValueAtTime(0.001, now + idx * 0.075 + 0.22);

      osc.connect(gain);
      gain.connect(this.masterGain);
      osc.start(now + idx * 0.075);
      osc.stop(now + idx * 0.075 + 0.24);
    });
  }

  playCatchFanfare() {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;
    const notes = [523.25, 659.25, 783.99, 1046.5];

    notes.forEach((freq, idx) => {
      const t = now + idx * 0.095;
      const osc = this.ctx.createOscillator();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, t);

      const gain = this.ctx.createGain();
      gain.gain.setValueAtTime(0.22, t);
      gain.gain.exponentialRampToValueAtTime(0.001, t + 0.36);

      osc.connect(gain);
      gain.connect(this.masterGain);
      osc.start(t);
      osc.stop(t + 0.38);
    });
  }

  playFailCue() {
    if (!this.initialized || !this.ctx) return;
    const now = this.ctx.currentTime;

    const osc = this.ctx.createOscillator();
    osc.type = 'sawtooth';
    osc.frequency.setValueAtTime(260, now);
    osc.frequency.exponentialRampToValueAtTime(110, now + 0.32);

    const gain = this.ctx.createGain();
    gain.gain.setValueAtTime(0.16, now);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.35);

    osc.connect(gain);
    gain.connect(this.masterGain);
    osc.start(now);
    osc.stop(now + 0.36);
  }

  updateContinuous(dt, isReeling, tension = 0) {
    if (!this.initialized || !this.ctx) return;

    // Periodic reel click while reeling
    if (isReeling) {
      this.reelClickCooldown -= dt;
      if (this.reelClickCooldown <= 0) {
        this.playReelClick();
        this.reelClickCooldown = 0.085;
      }
    } else {
      this.reelClickCooldown = 0;
    }

    // High-pitched line tension warning above 75%
    const now = this.ctx.currentTime;
    if (tension > 75) {
      const over = (tension - 75) / 25;
      this.tensionOsc.frequency.setTargetAtTime(640 + over * 480, now, 0.05);
      this.tensionGain.gain.setTargetAtTime(0.04 + over * 0.09, now, 0.05);
    } else {
      this.tensionGain.gain.setTargetAtTime(0, now, 0.06);
    }
  }
}

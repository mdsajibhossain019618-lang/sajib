/**
 * Studio-grade procedural Web Audio engine for Prism Pop.
 * Features:
 * - Soft stereo impulse-response Reverb bus for warm, lush crystal depth
 * - Master Dynamics Compressor + gentle lowpass warmth (zero harshness)
 * - Relaxing 92 BPM chill Rhodes/Kalimba soundtrack (Fmaj7 - Em7 - Dm7 - Cmaj9)
 *   with natural breathing rests, subtle soft shaker, and warm upright bass
 * - Glossy tactile SFX (no buzzy sawtooth beeps!)
 */

class SoundEngine {
  private ctx: AudioContext | null = null;
  private masterGain: GainNode | null = null;
  private musicBus: GainNode | null = null;
  private sfxBus: GainNode | null = null;
  private reverbNode: ConvolverNode | null = null;
  private noiseBuffer: AudioBuffer | null = null;
  private musicTimer: number | null = null;
  private step = 0;
  private listenersBound = false;

  public soundOn = true;
  public musicOn = true;
  public vibrationOn = true;

  private ensureContext(): AudioContext | null {
    if (typeof window === 'undefined') return null;
    if (!this.ctx) {
      const AC =
        window.AudioContext ||
        (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      if (!AC) return null;

      const ctx = new AC();
      this.ctx = ctx;

      // Master compressor for silky, balanced loudness on phone & laptop speakers
      const comp = ctx.createDynamicsCompressor();
      comp.threshold.setValueAtTime(-16, ctx.currentTime);
      comp.knee.setValueAtTime(18, ctx.currentTime);
      comp.ratio.setValueAtTime(4, ctx.currentTime);
      comp.attack.setValueAtTime(0.008, ctx.currentTime);
      comp.release.setValueAtTime(0.18, ctx.currentTime);

      const master = ctx.createGain();
      master.gain.setValueAtTime(0.82, ctx.currentTime);
      comp.connect(master);
      master.connect(ctx.destination);
      this.masterGain = master;

      // Warm lush stereo reverb (procedural glass/room impulse response)
      const reverb = ctx.createConvolver();
      const length = Math.floor(ctx.sampleRate * 1.9);
      const ir = ctx.createBuffer(2, length, ctx.sampleRate);
      for (let ch = 0; ch < 2; ch++) {
        const data = ir.getChannelData(ch);
        for (let i = 0; i < length; i++) {
          const decay = Math.pow(1 - i / length, 2.7);
          // Smooth filtered noise tail
          data[i] = (Math.random() * 2 - 1) * decay * 0.42;
        }
      }
      reverb.buffer = ir;
      const reverbFilter = ctx.createBiquadFilter();
      reverbFilter.type = 'lowpass';
      reverbFilter.frequency.setValueAtTime(2400, ctx.currentTime);
      const reverbGain = ctx.createGain();
      reverbGain.gain.setValueAtTime(0.38, ctx.currentTime);
      reverb.connect(reverbFilter);
      reverbFilter.connect(reverbGain);
      reverbGain.connect(comp);
      this.reverbNode = reverb;

      // Soft white noise buffer for tactile shaker/pop/whoosh textures
      const nLen = Math.floor(ctx.sampleRate * 0.5);
      const nBuf = ctx.createBuffer(1, nLen, ctx.sampleRate);
      const nData = nBuf.getChannelData(0);
      for (let i = 0; i < nLen; i++) nData[i] = Math.random() * 2 - 1;
      this.noiseBuffer = nBuf;

      // Separate music & SFX buses
      const mBus = ctx.createGain();
      mBus.gain.setValueAtTime(this.musicOn ? 0.42 : 0.0001, ctx.currentTime);
      mBus.connect(comp);
      mBus.connect(reverb);
      this.musicBus = mBus;

      const sBus = ctx.createGain();
      sBus.gain.setValueAtTime(this.soundOn ? 0.72 : 0.0001, ctx.currentTime);
      sBus.connect(comp);
      const sReverbSend = ctx.createGain();
      sReverbSend.gain.setValueAtTime(0.22, ctx.currentTime);
      sBus.connect(sReverbSend);
      sReverbSend.connect(reverb);
      this.sfxBus = sBus;
    }
    return this.ctx;
  }

  public bindAutoUnlock() {
    if (this.listenersBound || typeof window === 'undefined') return;
    this.listenersBound = true;
    const handler = () => this.unlock();
    window.addEventListener('pointerdown', handler, { passive: true });
    window.addEventListener('touchstart', handler, { passive: true });
    window.addEventListener('click', handler, { passive: true });
    window.addEventListener('keydown', handler, { passive: true });
  }

  public unlock() {
    const ctx = this.ensureContext();
    if (!ctx) return;
    if (ctx.state === 'suspended') {
      ctx
        .resume()
        .then(() => {
          if (this.musicOn) {
            this.fadeMusicBus(true);
            this.startMusic(true);
          }
        })
        .catch(() => {});
    } else if (this.musicOn) {
      this.fadeMusicBus(true);
      this.startMusic(false);
    }
  }

  private fadeMusicBus(on: boolean) {
    if (!this.ctx || !this.musicBus) return;
    this.musicBus.gain.cancelScheduledValues(this.ctx.currentTime);
    this.musicBus.gain.setTargetAtTime(on ? 0.42 : 0.0001, this.ctx.currentTime, 0.12);
  }

  public vibrate(pattern: number | number[]) {
    if (!this.vibrationOn || typeof navigator === 'undefined' || !navigator.vibrate) return;
    try {
      navigator.vibrate(pattern);
    } catch {
      // Ignore unsupported devices
    }
  }

  /** Warm Rhodes-like / soft kalimba voice with filter envelope and subtle detune */
  private playPluck(
    freq: number,
    duration: number,
    volume: number,
    bus: AudioNode,
    delay = 0,
    brightness = 1800,
    warm = true
  ) {
    const ctx = this.ctx;
    if (!ctx || ctx.state !== 'running') return;
    const now = ctx.currentTime + delay;

    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.Q.setValueAtTime(1.1, now);
    filter.frequency.setValueAtTime(brightness * 1.4, now);
    filter.frequency.exponentialRampToValueAtTime(Math.max(320, brightness * 0.38), now + duration * 0.85);

    const env = ctx.createGain();
    env.gain.setValueAtTime(0.0001, now);
    env.gain.linearRampToValueAtTime(volume, now + 0.016);
    env.gain.exponentialRampToValueAtTime(volume * 0.42, now + duration * 0.25);
    env.gain.exponentialRampToValueAtTime(0.0001, now + duration);

    // Pure sine body
    const o1 = ctx.createOscillator();
    o1.type = 'sine';
    o1.frequency.setValueAtTime(freq, now);
    o1.connect(filter);

    // Subtle warm harmonic shimmer (slightly detuned for analog lushness)
    const o2 = ctx.createOscillator();
    o2.type = 'triangle';
    o2.frequency.setValueAtTime(freq * (warm ? 2 : 1.003), now);
    const o2Gain = ctx.createGain();
    o2Gain.gain.setValueAtTime(warm ? 0.14 : 0.24, now);
    o2.connect(o2Gain);
    o2Gain.connect(filter);

    filter.connect(env);
    env.connect(bus);

    o1.start(now);
    o2.start(now);
    o1.stop(now + duration + 0.04);
    o2.stop(now + duration + 0.04);
  }

  /** Soft cushioned electric piano pad voice */
  private playPad(freq: number, duration: number, volume: number, bus: AudioNode, delay = 0) {
    const ctx = this.ctx;
    if (!ctx || ctx.state !== 'running') return;
    const now = ctx.currentTime + delay;

    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.setValueAtTime(760, now);

    const env = ctx.createGain();
    env.gain.setValueAtTime(0.0001, now);
    env.gain.linearRampToValueAtTime(volume, now + 0.35);
    env.gain.setValueAtTime(volume * 0.85, now + duration * 0.6);
    env.gain.exponentialRampToValueAtTime(0.0001, now + duration);

    const o1 = ctx.createOscillator();
    o1.type = 'sine';
    o1.frequency.setValueAtTime(freq, now);
    const o2 = ctx.createOscillator();
    o2.type = 'sine';
    o2.frequency.setValueAtTime(freq * 1.0035, now); // gentle stereo warmth

    o1.connect(filter);
    o2.connect(filter);
    filter.connect(env);
    env.connect(bus);

    o1.start(now);
    o2.start(now);
    o1.stop(now + duration + 0.05);
    o2.stop(now + duration + 0.05);
  }

  /** Soft brushed shaker / tactile air tick */
  private playNoiseBurst(duration: number, freq: number, q: number, volume: number, bus: AudioNode, delay = 0) {
    const ctx = this.ctx;
    if (!ctx || !this.noiseBuffer || ctx.state !== 'running') return;
    const now = ctx.currentTime + delay;

    const src = ctx.createBufferSource();
    src.buffer = this.noiseBuffer;

    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(freq, now);
    filter.Q.setValueAtTime(q, now);

    const env = ctx.createGain();
    env.gain.setValueAtTime(0.0001, now);
    env.gain.linearRampToValueAtTime(volume, now + 0.008);
    env.gain.exponentialRampToValueAtTime(0.0001, now + duration);

    src.connect(filter);
    filter.connect(env);
    env.connect(bus);
    src.start(now);
    src.stop(now + duration + 0.02);
  }

  /** Chill 92 BPM cozy puzzle soundtrack — Fmaj7 -> Em7 -> Dm7 -> Cmaj9 */
  private playMusicStep() {
    if (!this.musicOn || !this.ctx || !this.musicBus || this.ctx.state !== 'running') return;
    const bus = this.musicBus;

    // 32 eighth-note steps (~92 BPM, 325ms per step = calm 4-bar loop ~10.4s)
    const s = this.step % 32;
    const bar = Math.floor(s / 8);
    const beatInBar = s % 8;
    this.step++;

    const chords = [
      { bass: 87.31, notes: [174.61, 220.0, 261.63, 329.63] },  // Fmaj7
      { bass: 82.41, notes: [164.81, 196.0, 246.94, 293.66] },  // Em7
      { bass: 73.42, notes: [146.83, 174.61, 220.0, 261.63] },  // Dm7
      { bass: 65.41, notes: [130.81, 196.0, 246.94, 293.66] },  // Cmaj9
    ];
    const ch = chords[bar];

    // Warm sustained Rhodes pad chord on beat 0 of every bar
    if (beatInBar === 0) {
      ch.notes.forEach((n, idx) => {
        this.playPad(n, 2.75, idx === 0 ? 0.068 : 0.048, bus, idx * 0.035);
      });
      // Soft warm upright bass pluck
      this.playPluck(ch.bass * 2, 1.1, 0.2, bus, 0, 520, false);
    }

    // Secondary soft bass note for chill bounce
    if (beatInBar === 5) {
      this.playPluck(ch.bass * 2, 0.65, 0.12, bus, 0, 480, false);
    }

    // Sparse, sweet crystal kalimba melody with breathing rests (null = silence)
    const melodyPattern: (number | null)[] = [
      // Bar 1 (Fmaj7)
      523.25, null, 659.25, null, 587.33, null, 523.25, null,
      // Bar 2 (Em7)
      493.88, null, 587.33, 659.25, null, null, 392.0, null,
      // Bar 3 (Dm7)
      440.0, null, 523.25, null, 587.33, null, 440.0, null,
      // Bar 4 (Cmaj9)
      392.0, null, 493.88, null, 523.25, null, null, 659.25,
    ];
    const mNote = melodyPattern[s];
    if (mNote !== null) {
      this.playPluck(mNote, 0.95, 0.125, bus, 0, 1950, true);
    }

    // Very gentle soft off-beat brush shaker (gives cozy lo-fi puzzle pulse)
    if (beatInBar === 2 || beatInBar === 6) {
      this.playNoiseBurst(0.065, 5200, 1.4, 0.028, bus, 0);
    }
    if (beatInBar === 4) {
      this.playNoiseBurst(0.045, 3800, 1.2, 0.018, bus, 0);
    }
  }

  public startMusic(playImmediately = false) {
    if (!this.musicOn || typeof window === 'undefined') return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    this.fadeMusicBus(true);
    if (playImmediately && ctx.state === 'running') {
      this.playMusicStep();
    }
    if (this.musicTimer !== null) return;
    this.musicTimer = window.setInterval(() => {
      this.playMusicStep();
    }, 325);
  }

  public stopMusic() {
    if (this.musicTimer !== null) {
      clearInterval(this.musicTimer);
      this.musicTimer = null;
    }
    this.fadeMusicBus(false);
  }

  public setMusicOn(on: boolean) {
    this.musicOn = on;
    if (on) {
      const ctx = this.ensureContext();
      if (ctx?.state === 'suspended') {
        ctx
          .resume()
          .then(() => this.startMusic(true))
          .catch(() => {});
      } else {
        this.startMusic(true);
      }
    } else {
      this.stopMusic();
    }
  }

  // ======== GLOSSY, TACTILE SOUND EFFECTS ========

  private readySfx(): AudioNode | null {
    if (!this.soundOn) return null;
    const ctx = this.ensureContext();
    if (!ctx || !this.sfxBus) return null;
    if (ctx.state === 'suspended') {
      ctx.resume().catch(() => {});
    }
    this.sfxBus.gain.setTargetAtTime(0.72, ctx.currentTime, 0.02);
    return this.sfxBus;
  }

  /** Crisp glossy water-drop button tap */
  public click() {
    const bus = this.readySfx();
    if (!bus || !this.ctx) return;
    this.playPluck(680, 0.09, 0.17, bus, 0, 2600, false);
    this.playNoiseBurst(0.025, 3200, 2.0, 0.04, bus, 0);
    this.vibrate(7);
  }

  /** Soft cushioned crystal pickup */
  public pickup() {
    const bus = this.readySfx();
    if (!bus || !this.ctx) return;
    this.playPluck(490, 0.11, 0.15, bus, 0, 1800, true);
    this.vibrate(6);
  }

  /** Satisfying wooden-tile "thock" placement */
  public place() {
    const bus = this.readySfx();
    if (!bus || !this.ctx) return;
    const now = this.ctx.currentTime;
    const osc = this.ctx.createOscillator();
    const g = this.ctx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(240, now);
    osc.frequency.exponentialRampToValueAtTime(92, now + 0.09);
    g.gain.setValueAtTime(0.0001, now);
    g.gain.linearRampToValueAtTime(0.28, now + 0.008);
    g.gain.exponentialRampToValueAtTime(0.0001, now + 0.11);
    osc.connect(g);
    g.connect(bus);
    osc.start(now);
    osc.stop(now + 0.12);

    // Subtle glass click on top
    this.playPluck(620, 0.07, 0.1, bus, 0.01, 2200, false);
    this.vibrate(14);
  }

  /** Gentle wooden double-tap error (not harsh buzzer!) */
  public invalid() {
    const bus = this.readySfx();
    if (!bus) return;
    this.playPluck(220, 0.14, 0.18, bus, 0, 620, false);
    this.playPluck(180, 0.18, 0.18, bus, 0.08, 520, false);
    this.vibrate([22, 26, 22]);
  }

  /** Sparkling harp/kalimba chord shimmer on line clear & combo */
  public match(combo = 1) {
    const bus = this.readySfx();
    if (!bus) return;
    const sets = [
      [523.25, 659.25, 783.99, 1046.5],
      [587.33, 739.99, 880.0, 1174.66],
      [659.25, 830.61, 987.77, 1318.51],
      [783.99, 987.77, 1174.66, 1567.98],
    ];
    const chord = sets[Math.min(combo - 1, sets.length - 1)];
    chord.forEach((f, idx) => {
      this.playPluck(f, 0.55, 0.18, bus, idx * 0.055, 2900, true);
    });
    this.playNoiseBurst(0.16, 4800, 1.5, 0.05, bus, 0.02);
    this.vibrate(combo >= 2 ? [18, 22, 28] : 20);
  }

  /** Deep warm cinematic pop-boom (no harsh static) */
  public bomb() {
    const bus = this.readySfx();
    if (!bus || !this.ctx) return;
    const now = this.ctx.currentTime;
    const sub = this.ctx.createOscillator();
    const g = this.ctx.createGain();
    sub.type = 'sine';
    sub.frequency.setValueAtTime(160, now);
    sub.frequency.exponentialRampToValueAtTime(38, now + 0.36);
    g.gain.setValueAtTime(0.0001, now);
    g.gain.linearRampToValueAtTime(0.42, now + 0.015);
    g.gain.exponentialRampToValueAtTime(0.0001, now + 0.42);
    sub.connect(g);
    g.connect(bus);
    sub.start(now);
    sub.stop(now + 0.44);

    this.playNoiseBurst(0.28, 760, 0.9, 0.28, bus, 0);
    this.playNoiseBurst(0.18, 1800, 1.2, 0.12, bus, 0.03);
    this.vibrate([38, 18, 45]);
  }

  /** Sweet glossy coin chime */
  public coin() {
    const bus = this.readySfx();
    if (!bus) return;
    this.playPluck(1046.5, 0.22, 0.15, bus, 0, 3200, true);
    this.playPluck(1318.51, 0.45, 0.17, bus, 0.065, 3600, true);
    this.vibrate(12);
  }

  /** Dreamy ascending crystal star chime */
  public star(index = 0) {
    const bus = this.readySfx();
    if (!bus) return;
    const base = [659.25, 783.99, 1046.5][index % 3];
    this.playPluck(base, 0.55, 0.18, bus, 0, 3000, true);
    this.playPluck(base * 1.5, 0.45, 0.09, bus, 0.05, 3400, true);
    this.vibrate(14);
  }

  /** Warm joyful victory arpeggio */
  public win() {
    const bus = this.readySfx();
    if (!bus) return;
    const notes = [523.25, 659.25, 783.99, 1046.5, 1318.51];
    notes.forEach((f, idx) => {
      this.playPluck(f, 0.72, 0.19, bus, idx * 0.095, 3000, true);
    });
    this.playPad(261.63, 1.8, 0.09, bus, 0.15);
    this.playPad(392.0, 1.8, 0.08, bus, 0.2);
    this.vibrate([22, 35, 22, 35, 55]);
  }

  /** Soft gentle encouraging cadence on retry */
  public lose() {
    const bus = this.readySfx();
    if (!bus) return;
    const notes = [392.0, 349.23, 329.63, 261.63];
    notes.forEach((f, idx) => {
      this.playPluck(f, 0.45, 0.14, bus, idx * 0.14, 1100, false);
    });
    this.vibrate([35, 30, 40]);
  }

  /** Soft wooden wheel peg click */
  public spinTick() {
    const bus = this.readySfx();
    if (!bus) return;
    this.playPluck(880, 0.045, 0.09, bus, 0, 2200, false);
  }
}

export const soundEngine = new SoundEngine();

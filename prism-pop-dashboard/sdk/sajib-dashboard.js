// React Native / Web / Node — Sajib Dashboard event pathan.
export class SajibDashboard {
  constructor(appTag, appVersion, deviceId, apiKey) {
    Object.assign(this, { appTag, appVersion, deviceId, apiKey });
  }
  async event(type, { score, level } = {}) {
    const fields = {
      app: { stringValue: this.appTag }, type: { stringValue: type },
      deviceId: { stringValue: this.deviceId },
      appVersion: { stringValue: this.appVersion },
      clientTime: { stringValue: new Date().toISOString() },
    };
    if (score != null) fields.score = { integerValue: String(score) };
    if (level != null) fields.level = { integerValue: String(level) };
    try {
      await fetch('https://firestore.googleapis.com/v1/projects/bangla-golpo-studio' +
        `/databases/(default)/documents/prism_pop_events?key=${this.apiKey}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ fields }),
      });
    } catch (_) { /* offline hole game cholbe */ }
  }
  install() { return this.event('install'); }
  appOpen() { return this.event('app_open'); }
  gameStart() { return this.event('game_start'); }
  gameEnd(score, level) { return this.event('game_end', { score, level }); }
}

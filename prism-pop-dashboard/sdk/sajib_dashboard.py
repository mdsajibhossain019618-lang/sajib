"""Python / jekono language (REST) — Sajib Dashboard event pathan."""
import json, urllib.request
from datetime import datetime, timezone

class SajibDashboard:
    def __init__(self, app_tag, app_version, device_id, api_key):
        self.app_tag, self.app_version = app_tag, app_version
        self.device_id, self.api_key = device_id, api_key

    def event(self, type_, score=None, level=None):
        fields = {k: {"stringValue": v} for k, v in {
            "app": self.app_tag, "type": type_, "deviceId": self.device_id,
            "appVersion": self.app_version,
            "clientTime": datetime.now(timezone.utc).isoformat(),
        }.items()}
        if score is not None: fields["score"] = {"integerValue": str(score)}
        if level is not None: fields["level"] = {"integerValue": str(level)}
        req = urllib.request.Request(
            "https://firestore.googleapis.com/v1/projects/bangla-golpo-studio"
            f"/databases/(default)/documents/prism_pop_events?key={self.api_key}",
            data=json.dumps({"fields": fields}).encode(),
            headers={"Content-Type": "application/json"})
        try: urllib.request.urlopen(req, timeout=10)
        except Exception: pass  # offline hole game cholbe

    def install(self): self.event("install")
    def app_open(self): self.event("app_open")
    def game_start(self): self.event("game_start")
    def game_end(self, score, level): self.event("game_end", score, level)

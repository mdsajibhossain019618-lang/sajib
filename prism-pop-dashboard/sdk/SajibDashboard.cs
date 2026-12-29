// Unity (C#) — Sajib Dashboard event pathan.
using System;
using System.Collections;
using UnityEngine;
using UnityEngine.Networking;

public class SajibDashboard : MonoBehaviour {
    public string appTag, appVersion, deviceId, apiKey;
    public void Event(string type, int? score = null, int? level = null) =>
        StartCoroutine(Send(type, score, level));
    IEnumerator Send(string type, int? score, int? level) {
        string S(string k, string v) => $"\"{k}\":{{\"stringValue\":\"{v}\"}}";
        var parts = new System.Collections.Generic.List<string> {
            S("app", appTag), S("type", type), S("deviceId", deviceId),
            S("appVersion", appVersion),
            S("clientTime", DateTime.UtcNow.ToString("o")) };
        if (score != null) parts.Add($"\"score\":{{\"integerValue\":\"{score}\"}}");
        if (level != null) parts.Add($"\"level\":{{\"integerValue\":\"{level}\"}}");
        var body = "{\"fields\":{" + string.Join(",", parts) + "}}";
        var url = "https://firestore.googleapis.com/v1/projects/bangla-golpo-studio" +
            $"/databases/(default)/documents/prism_pop_events?key={apiKey}";
        using var req = new UnityWebRequest(url, "POST");
        req.uploadHandler = new UploadHandlerRaw(System.Text.Encoding.UTF8.GetBytes(body));
        req.SetRequestHeader("Content-Type", "application/json");
        yield return req.SendWebRequest(); // fail holeo game cholbe
    }
    public void Install() => Event("install");
    public void AppOpen() => Event("app_open");
    public void GameStart() => Event("game_start");
    public void GameEnd(int score, int level) => Event("game_end", score, level);
}

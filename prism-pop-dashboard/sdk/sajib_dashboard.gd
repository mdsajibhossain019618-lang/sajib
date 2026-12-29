# Godot (GDScript) — Sajib Dashboard event pathan.
extends Node
var app_tag := "prism_pop"
var app_version := "1.0.0"
var device_id := "" # phone-e banano sthayi id
var api_key := "YOUR_FIREBASE_API_KEY"

func event(type: String, score := -1, level := -1) -> void:
	var fields := {
		"app": {"stringValue": app_tag}, "type": {"stringValue": type},
		"deviceId": {"stringValue": device_id},
		"appVersion": {"stringValue": app_version},
		"clientTime": {"stringValue": Time.get_datetime_string_from_system(true) + "Z"},
	}
	if score >= 0: fields["score"] = {"integerValue": str(score)}
	if level >= 0: fields["level"] = {"integerValue": str(level)}
	var http := HTTPRequest.new()
	add_child(http)
	http.request(
		"https://firestore.googleapis.com/v1/projects/bangla-golpo-studio/databases/(default)/documents/prism_pop_events?key=" + api_key,
		["Content-Type: application/json"], HTTPClient.METHOD_POST,
		JSON.stringify({"fields": fields}))

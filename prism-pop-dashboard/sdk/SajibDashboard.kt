// Kotlin Android — Sajib Dashboard event pathan (HttpURLConnection, extra lib nai).
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import kotlin.concurrent.thread

class SajibDashboard(
    private val appTag: String, private val appVersion: String,
    private val deviceId: String, private val apiKey: String,
) {
    fun event(type: String, score: Int? = null, level: Int? = null) = thread {
        try {
            val fields = JSONObject()
            fun s(k: String, v: String) = fields.put(k, JSONObject().put("stringValue", v))
            fun i(k: String, v: Int) = fields.put(k, JSONObject().put("integerValue", v.toString()))
            s("app", appTag); s("type", type); s("deviceId", deviceId)
            s("appVersion", appVersion); s("clientTime", Instant.now().toString())
            score?.let { i("score", it) }; level?.let { i("level", it) }
            val url = URL("https://firestore.googleapis.com/v1/projects/bangla-golpo-studio" +
                "/databases/(default)/documents/prism_pop_events?key=$apiKey")
            (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                setRequestProperty("Content-Type", "application/json")
                doOutput = true
                outputStream.write(JSONObject().put("fields", fields).toString().toByteArray())
                inputStream.readBytes(); disconnect()
            }
        } catch (_: Exception) { /* offline hole game cholbe */ }
    }
    fun install() = event("install")
    fun appOpen() = event("app_open")
    fun gameStart() = event("game_start")
    fun gameEnd(score: Int, level: Int) = event("game_end", score, level)
}

package com.zinecmed.terminalvibe_mobile

import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** A FragmentActivity, for the prompt that asks for the finger. */
class MainActivity : FlutterFragmentActivity() {
    private var speech: TextToSpeech? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "terminalvibe/speak")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> speak(channel, call.argument<String>("id")!!, call.argument<String>("text")!!, result)
                "stop" -> { speech?.stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(channel: MethodChannel, id: String, text: String, result: MethodChannel.Result) {
        val ready = speech
        if (ready != null) { say(ready, id, text); result.success(null); return }
        // The first time, the engine has to start.
        var engine: TextToSpeech? = null
        engine = TextToSpeech(applicationContext) { status ->
            runOnUiThread {
                val made = engine
                if (status != TextToSpeech.SUCCESS || made == null) { made?.shutdown(); result.error("none", "No speech engine", null); return@runOnUiThread }
                fun over(at: String?) = runOnUiThread { channel.invokeMethod("done", at) }
                made.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(at: String?) {}
                    override fun onDone(at: String?) { if (at?.startsWith("part ") != true) over(at) }
                    @Deprecated("Deprecated in Java") override fun onError(at: String?) { over(at?.removePrefix("part ")) }
                })
                speech = made
                say(made, id, text)
                result.success(null)
            }
        }
    }

    /** What is said at once has a limit: long replies go in parts, and the last one has the id. */
    private fun say(engine: TextToSpeech, id: String, text: String) {
        val parts = mutableListOf<String>()
        var rest = text.ifBlank { " " }
        val most = minOf(3000, TextToSpeech.getMaxSpeechInputLength() - 1)
        while (rest.length > most) {
            val cut = rest.lastIndexOfAny(charArrayOf('.', '\n', ' '), most).let { if (it <= 0) most else it + 1 }
            parts += rest.substring(0, cut); rest = rest.substring(cut)
        }
        parts += rest
        engine.stop()
        parts.forEachIndexed { i, part -> engine.speak(part, TextToSpeech.QUEUE_ADD, null, if (i == parts.lastIndex) id else "part $id") }
    }

    override fun onDestroy() {
        speech?.shutdown(); speech = null
        super.onDestroy()
    }
}

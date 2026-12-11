package ch.zerokool.pictscher

import android.content.ContentUris
import android.content.Intent
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Pictscher als Galerie: Fotos und Videos ansehen, die andere Apps öffnen («Öffnen mit»),
 * und Handy-Fotos an eine Bearbeitungs-App weitergeben.
 */
class MainActivity : FlutterActivity() {
    private var kanal: MethodChannel? = null
    private var geoeffnet: Map<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        geoeffnet = ansehenAus(intent)
        kanal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pictscher/system").also { k ->
            k.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Wurde die App gestartet, um ein Foto zu zeigen? (nur einmal melden)
                    "geoeffnet" -> {
                        result.success(geoeffnet)
                        geoeffnet = null
                    }
                    "bearbeiten" -> result.success(
                        bearbeiten(call.argument<String>("id") ?: "", call.argument<Boolean>("video") == true)
                    )
                    // Webseite im Browser öffnen (z. B. zerokool.ch)
                    // Nur Webadressen: «intent:», «file:» oder «content:» könnten andere Apps oder Dateien öffnen
                    "link" -> result.success(try {
                        val uri = android.net.Uri.parse(call.argument<String>("url") ?: "")
                        if (uri.scheme == "https" || uri.scheme == "http") {
                            startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                            true
                        } else false
                    } catch (e: Exception) { false })
                    else -> result.notImplemented()
                }
            }
        }
    }

    // App lief schon: das neue Foto gleich zeigen
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ansehenAus(intent)?.let { kanal?.invokeMethod("ansehen", it) }
    }

    private fun ansehenAus(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        val mime = intent.type ?: contentResolver.getType(uri) ?: ""
        // Aus der Mediathek? Dann ist es ein Handy-Foto, das Pictscher kennt
        val id = if (uri.authority == MediaStore.AUTHORITY) {
            try { ContentUris.parseId(uri).takeIf { it >= 0 }?.toString() } catch (e: Exception) { null }
        } else null
        // Sonst (oder als Rückfall bei Fotos) eine Kopie im Zwischenspeicher
        val pfad = if (id == null || mime.startsWith("image/")) {
            try {
                val endung = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "jpg"
                cacheDir.listFiles { f -> f.name.startsWith("geoeffnet-") }?.forEach { it.delete() }
                val ziel = File(cacheDir, "geoeffnet-${System.currentTimeMillis()}.$endung")
                contentResolver.openInputStream(uri)?.use { ein -> ziel.outputStream().use { ein.copyTo(it) } }
                ziel.absolutePath
            } catch (e: Exception) { null }
        } else null
        return mapOf("id" to id, "pfad" to pfad, "mime" to mime)
    }

    private fun bearbeiten(id: String, video: Boolean): Boolean {
        val nummer = id.toLongOrNull() ?: return false
        val basis = if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val absicht = Intent(Intent.ACTION_EDIT).apply {
            setDataAndType(ContentUris.withAppendedId(basis, nummer), if (video) "video/*" else "image/*")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        if (absicht.resolveActivity(packageManager) == null) return false
        return try {
            startActivity(Intent.createChooser(absicht, "Bearbeiten mit"))
            true
        } catch (e: Exception) {
            false
        }
    }
}

package com.pasaki.pasaki

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.pasaki.pasaki/whatsapp_share"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "compartirArchivoWhatsApp") {
                val filePath = call.argument<String>("filePath")
                val mimeType = call.argument<String>("mimeType") ?: "*/*"

                if (filePath == null) {
                    result.error("INVALID_ARGUMENT", "Ruta de archivo no proporcionada", null)
                    return@setMethodCallHandler
                }

                try {
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "El archivo no existe", null)
                        return@setMethodCallHandler
                    }

                    val uri = FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.fileprovider",
                        file
                    )

                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = mimeType
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }

                    val pm = context.packageManager
                    val whatsappIntent = Intent(intent).setPackage("com.whatsapp")
                    if (whatsappIntent.resolveActivity(pm) != null) {
                        startActivity(whatsappIntent)
                        result.success(true)
                    } else {
                        val w4bIntent = Intent(intent).setPackage("com.whatsapp.w4b")
                        if (w4bIntent.resolveActivity(pm) != null) {
                            startActivity(w4bIntent)
                            result.success(true)
                        } else {
                            result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp no está instalado", null)
                        }
                    }
                } catch (e: Exception) {
                    result.error("SHARE_ERROR", e.localizedMessage, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}

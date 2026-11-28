package com.example.allinonedocumentsscanner

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.Settings

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

import java.io.ByteArrayOutputStream
import java.io.File
import java.util.ArrayList
import java.util.HashMap
import java.util.HashSet
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    private val CHANNEL = "all_documents/storage"

    private val scannerExecutor =
        Executors.newSingleThreadExecutor()

    // Dedicated executor for PDF rendering.
    // PDF rendering will NOT block Flutter's UI thread.
    private val pdfExecutor =
        Executors.newFixedThreadPool(2)

    // =========================================================
    // FLUTTER METHOD CHANNEL
    // =========================================================

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                // =================================================
                // STORAGE PERMISSION
                // =================================================

                "isStoragePermissionGranted" -> {

                    result.success(
                        hasStoragePermission()
                    )
                }

                "requestStoragePermission" -> {

                    requestStoragePermission()

                    result.success(true)
                }

                // =================================================
                // SCAN FILES
                // =================================================

                "scanFiles" -> {

                    if (!hasStoragePermission()) {

                        result.error(
                            "NO_PERMISSION",
                            "Storage permission is not granted.",
                            null
                        )

                        return@setMethodCallHandler
                    }

                    scannerExecutor.execute {

                        try {

                            val files =
                                scanAllDocuments()

                            runOnUiThread {

                                result.success(files)
                            }

                        } catch (e: Exception) {

                            runOnUiThread {

                                result.error(
                                    "SCAN_ERROR",
                                    e.message
                                        ?: "Scanning failed.",
                                    null
                                )
                            }
                        }
                    }
                }

                // =================================================
                // PDF INFO
                // =================================================

                "getPdfInfo" -> {

                    val path =
                        call.argument<String>("path")

                    if (path.isNullOrBlank()) {

                        result.error(
                            "INVALID_PATH",
                            "PDF path is empty.",
                            null
                        )

                        return@setMethodCallHandler
                    }

                    pdfExecutor.execute {

                        try {

                            val info =
                                getPdfInfo(path)

                            runOnUiThread {
                                result.success(info)
                            }

                        } catch (e: Exception) {

                            runOnUiThread {

                                result.error(
                                    "PDF_INFO_ERROR",
                                    e.message
                                        ?: "Unable to read PDF.",
                                    null
                                )
                            }
                        }
                    }
                }

                // =================================================
                // RENDER SINGLE PDF PAGE
                // =================================================

                "renderPdfPage" -> {

                    val path =
                        call.argument<String>("path")

                    val pageIndex =
                        call.argument<Int>("pageIndex")

                    val width =
                        call.argument<Int>("width")

                    if (
                        path.isNullOrBlank() ||
                        pageIndex == null ||
                        width == null
                    ) {

                        result.error(
                            "INVALID_ARGUMENTS",
                            "Invalid PDF rendering arguments.",
                            null
                        )

                        return@setMethodCallHandler
                    }

                    pdfExecutor.execute {

                        try {

                            val bytes =
                                renderPdfPage(
                                    path,
                                    pageIndex,
                                    width
                                )

                            runOnUiThread {

                                result.success(bytes)
                            }

                        } catch (e: Exception) {

                            runOnUiThread {

                                result.error(
                                    "PDF_RENDER_ERROR",
                                    e.message
                                        ?: "Unable to render PDF page.",
                                    null
                                )
                            }
                        }
                    }
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    // =========================================================
    // PDF INFO
    // =========================================================

    private fun getPdfInfo(
        path: String
    ): HashMap<String, Any> {

        val file =
            File(path)

        if (!file.exists()) {
            throw Exception("PDF file not found.")
        }

        val descriptor =
            ParcelFileDescriptor.open(
                file,
                ParcelFileDescriptor.MODE_READ_ONLY
            )

        val renderer =
            PdfRenderer(descriptor)

        try {

            if (renderer.pageCount <= 0) {
                throw Exception("PDF contains no pages.")
            }

            val firstPage =
                renderer.openPage(0)

            val width =
                firstPage.width

            val height =
                firstPage.height

            firstPage.close()

            val info =
                HashMap<String, Any>()

            info["pageCount"] =
                renderer.pageCount

            info["width"] =
                width

            info["height"] =
                height

            return info

        } finally {

            renderer.close()
            descriptor.close()
        }
    }

    // =========================================================
    // RENDER PDF PAGE
    // =========================================================

    private fun renderPdfPage(
        path: String,
        pageIndex: Int,
        targetWidth: Int
    ): ByteArray {

        val file =
            File(path)

        if (!file.exists()) {
            throw Exception("PDF file not found.")
        }

        val descriptor =
            ParcelFileDescriptor.open(
                file,
                ParcelFileDescriptor.MODE_READ_ONLY
            )

        val renderer =
            PdfRenderer(descriptor)

        try {

            if (
                pageIndex < 0 ||
                pageIndex >= renderer.pageCount
            ) {

                throw Exception(
                    "Invalid PDF page index."
                )
            }

            val page =
                renderer.openPage(pageIndex)

            try {

                // Maintain original PDF aspect ratio.
                val aspectRatio =
                    page.height.toFloat() /
                            page.width.toFloat()

                val targetHeight =
                    (targetWidth * aspectRatio)
                        .toInt()
                        .coerceAtLeast(1)

                val bitmap =
                    Bitmap.createBitmap(
                        targetWidth,
                        targetHeight,
                        Bitmap.Config.ARGB_8888
                    )

                // White background for transparent PDF areas.
                bitmap.eraseColor(
                    android.graphics.Color.WHITE
                )

                page.render(
                    bitmap,
                    null,
                    null,
                    PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY
                )

                val output =
                    ByteArrayOutputStream()

                // JPEG is much smaller than raw PNG
                // and is faster for scanned documents.
                bitmap.compress(
                    Bitmap.CompressFormat.JPEG,
                    88,
                    output
                )

                bitmap.recycle()

                return output.toByteArray()

            } finally {

                page.close()
            }

        } finally {

            renderer.close()
            descriptor.close()
        }
    }

    // =========================================================
    // STORAGE PERMISSION
    // =========================================================

    private fun hasStoragePermission(): Boolean {

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {

            return Environment.isExternalStorageManager()
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {

            return checkSelfPermission(
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }

        return true
    }

    // =========================================================
    // REQUEST STORAGE PERMISSION
    // =========================================================

    private fun requestStoragePermission() {

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {

            try {

                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION
                )

                intent.data =
                    Uri.parse("package:$packageName")

                startActivity(intent)

            } catch (_: Exception) {

                try {

                    val intent = Intent(
                        Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION
                    )

                    startActivity(intent)

                } catch (_: Exception) {
                }
            }

            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {

            requestPermissions(
                arrayOf(
                    Manifest.permission.READ_EXTERNAL_STORAGE,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE
                ),
                1001
            )
        }
    }

    // =========================================================
    // MAIN SCANNER
    // =========================================================

    private fun scanAllDocuments():
            ArrayList<HashMap<String, String>> {

        val result =
            ArrayList<HashMap<String, String>>()

        val scannedPaths =
            HashSet<String>()

        val root =
            Environment.getExternalStorageDirectory()

        val scanRoot = try {

            root.canonicalFile

        } catch (_: Exception) {

            root
        }

        scanDirectorySafe(
            scanRoot,
            result,
            scannedPaths
        )

        result.sortWith(
            compareBy(
                String.CASE_INSENSITIVE_ORDER
            ) { item ->

                item["name"] ?: ""
            }
        )

        return result
    }

    // =========================================================
    // SAFE DIRECTORY SCANNER
    // =========================================================

    private fun scanDirectorySafe(
        directory: File,
        result: ArrayList<HashMap<String, String>>,
        scannedPaths: HashSet<String>
    ) {

        try {

            if (!directory.exists()) return

            if (!directory.isDirectory) return

            if (shouldSkipDirectory(directory)) {
                return
            }

            val children = try {

                directory.listFiles()

            } catch (_: SecurityException) {

                null

            } catch (_: Exception) {

                null
            }

            if (children == null) return

            for (file in children) {

                try {

                    if (file.isDirectory) {

                        if (
                            !shouldSkipDirectory(file)
                        ) {

                            scanDirectorySafe(
                                file,
                                result,
                                scannedPaths
                            )
                        }

                    } else if (file.isFile) {

                        processFile(
                            file,
                            result,
                            scannedPaths
                        )
                    }

                } catch (_: SecurityException) {

                } catch (_: Exception) {
                }
            }

        } catch (_: SecurityException) {

        } catch (_: Exception) {
        }
    }

    // =========================================================
    // PROCESS FILE
    // =========================================================

    private fun processFile(
        file: File,
        result: ArrayList<HashMap<String, String>>,
        scannedPaths: HashSet<String>
    ) {

        try {

            val fileName =
                file.name

            if (fileName.isBlank()) return

            val extension =
                getExtension(fileName)

            if (!isSupportedExtension(extension)) {
                return
            }

            val path = try {

                file.canonicalPath

            } catch (_: Exception) {

                file.absolutePath
            }

            if (path.isBlank()) return

            addFileIfNotExists(
                fileName,
                path,
                extension,
                result,
                scannedPaths
            )

        } catch (_: SecurityException) {

        } catch (_: Exception) {
        }
    }

    // =========================================================
    // ADD FILE
    // =========================================================

    private fun addFileIfNotExists(
        fileName: String,
        path: String,
        extension: String,
        result: ArrayList<HashMap<String, String>>,
        scannedPaths: HashSet<String>
    ) {

        try {

            val normalizedPath =
                path
                    .replace("\\", "/")
                    .lowercase(Locale.US)

            if (
                scannedPaths.contains(
                    normalizedPath
                )
            ) {
                return
            }

            scannedPaths.add(
                normalizedPath
            )

            val item =
                HashMap<String, String>()

            item["name"] =
                fileName

            item["path"] =
                path

            item["extension"] =
                extension

            result.add(item)

        } catch (_: Exception) {
        }
    }

    // =========================================================
    // SKIP DIRECTORIES
    // =========================================================

    private fun shouldSkipDirectory(
        directory: File
    ): Boolean {

        val path = try {

            directory.absolutePath
                .replace("\\", "/")
                .lowercase(Locale.US)

        } catch (_: Exception) {

            return true
        }

        if (
            path == "/storage/emulated/0/android/data"
        ) {
            return true
        }

        if (
            path.startsWith(
                "/storage/emulated/0/android/data/"
            )
        ) {
            return true
        }

        if (
            path == "/storage/emulated/0/android/obb"
        ) {
            return true
        }

        if (
            path.startsWith(
                "/storage/emulated/0/android/obb/"
            )
        ) {
            return true
        }

        if (
            path.contains("/.thumbnails")
        ) {
            return true
        }

        if (
            path.contains("/.trash")
        ) {
            return true
        }

        if (
            path.endsWith("/lost.dir")
        ) {
            return true
        }

        if (
            path.endsWith("/cache")
        ) {
            return true
        }

        if (
            path.contains("/cache/")
        ) {
            return true
        }

        return false
    }

    // =========================================================
    // GET EXTENSION
    // =========================================================

    private fun getExtension(
        fileName: String
    ): String {

        val index =
            fileName.lastIndexOf(".")

        if (
            index <= 0 ||
            index >= fileName.length - 1
        ) {
            return ""
        }

        return fileName
            .substring(index + 1)
            .trim()
            .lowercase(Locale.US)
    }

    // =========================================================
    // SUPPORTED EXTENSIONS
    // =========================================================

    private fun isSupportedExtension(
        extension: String
    ): Boolean {

        return when (
            extension
                .trim()
                .lowercase(Locale.US)
        ) {

            "pdf" -> true

            "doc",
            "docx" -> true

            "xls",
            "xlsx",
            "csv" -> true

            "ppt",
            "pptx" -> true

            "txt",
            "md",
            "json",
            "xml" -> true

            "dwg",
            "dxf",
            "dws",
            "dwt" -> true

            "jpg",
            "jpeg",
            "png",
            "webp",
            "svg" -> true

            "zip",
            "rar",
            "7z" -> true

            else -> false
        }
    }

    // =========================================================
    // CLEANUP
    // =========================================================

    override fun onDestroy() {

        scannerExecutor.shutdownNow()

        pdfExecutor.shutdownNow()

        super.onDestroy()
    }
}
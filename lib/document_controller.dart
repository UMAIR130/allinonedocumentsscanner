
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class DocumentFile {
  final String name;
  final String path;
  final String extension;

  DocumentFile({
    required this.name,
    required this.path,
    required this.extension,
  });
}

class DocumentController extends GetxController {
  static const MethodChannel _storageChannel =
  MethodChannel('all_documents/storage');

  final RxList<DocumentFile> files = <DocumentFile>[].obs;
  final RxBool scanning = false.obs;

  Future<void> scanFiles() async {
    if (scanning.value) return;

    scanning.value = true;

    try {
      final result = await _storageChannel
          .invokeMethod<List<dynamic>>('scanFiles');

      final List<DocumentFile> scannedFiles = [];

      if (result != null) {
        for (final item in result) {
          if (item is! Map) continue;

          final name = item['name']?.toString() ?? '';
          final path = item['path']?.toString() ?? '';
          final extension =
              item['extension']?.toString() ?? '';

          if (name.isEmpty || path.isEmpty) continue;

          scannedFiles.add(
            DocumentFile(
              name: name,
              path: path,
              extension: extension,
            ),
          );
        }
      }

      // Kotlin already removes duplicate paths and sorts by name.
      files.assignAll(scannedFiles);

      Get.snackbar(
        'Scan complete',
        '${scannedFiles.length} files found',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
      );
    } on PlatformException catch (e) {
      Get.snackbar(
        'Scanning error',
        e.message ?? 'Scanning failed.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Scanning error',
        'An unexpected error occurred.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      scanning.value = false;
    }
  }
}

import 'package:flutter/services.dart';

class StoragePermission {
  static const MethodChannel _channel =
  MethodChannel('all_documents/storage');

  static Future<bool> isGranted() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isStoragePermissionGranted',
      );

      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestStoragePermission',
      );

      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
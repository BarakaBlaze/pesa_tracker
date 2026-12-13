// Bridge to the Android code in android-patch/java (reminders, fingerprint, picking and sharing files).
import 'dart:io';
import 'package:flutter/services.dart';
import 'domain.dart';

class Plat {
  static const MethodChannel _ch = MethodChannel('pesa/platform');
  static String filesDir = '';
  static String cacheDir = Directory.systemTemp.path;

  static Future<void> init() async {
    try {
      final m = await _ch.invokeMapMethod<String, String>('dirs');
      filesDir = m?['files'] ?? '';
      cacheDir = m?['cache'] ?? Directory.systemTemp.path;
    } catch (_) {}
  }

  static Future<bool> notifPermission() async {
    try {
      return (await _ch.invokeMethod<bool>('notifPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> notifEnabled() async {
    try {
      return (await _ch.invokeMethod<bool>('notifEnabled')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> schedule(List<ScheduledNote> l) async {
    try {
      await _ch.invokeMethod<void>('scheduleNotifs', {'list': l.map((e) => e.toMap()).toList()});
    } catch (_) {}
  }

  static Future<bool> bioAvailable() async {
    try {
      return (await _ch.invokeMethod<bool>('bioAvailable')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> bioAuth(String title) async {
    try {
      return (await _ch.invokeMethod<bool>('bioAuth', {'title': title})) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Lets the user pick a picture; it is shrunk and stored inside the app. Returns null if cancelled.
  static Future<Map<String, String>?> pickImage(String id) async {
    try {
      return await _ch.invokeMapMethod<String, String>('pickImage', {'id': id});
    } catch (_) {
      return null;
    }
  }

  static Future<String?> pickText() async {
    try {
      return await _ch.invokeMethod<String>('pickText');
    } catch (_) {
      return null;
    }
  }

  static Future<void> shareFile(String path, String mime, String title) async {
    try {
      await _ch.invokeMethod<void>('shareFile', {'path': path, 'mime': mime, 'title': title});
    } catch (_) {}
  }

  static String attPath(String id) => '$filesDir/att/$id.jpg';
}

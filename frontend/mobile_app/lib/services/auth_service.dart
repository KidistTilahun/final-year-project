import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'api_client.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<UserCredential> studentLogin(String email, String password) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _sendFcmTokenToBackend(credential.user);
    return credential;
  }

  Future<UserCredential> financeLogin(String email, String password) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _sendFcmTokenToBackend(credential.user);
    return credential;
  }

  Future<void> _sendFcmTokenToBackend(User? user) async {
    if (user == null) return;

    try {
      await FirebaseMessaging.instance.requestPermission();
      final fcmToken = await FirebaseMessaging.instance.getToken();
      if (fcmToken == null || fcmToken.isEmpty) {
        return;
      }

      final headers = await ApiClient.authHeaders();
      final response = await http
          .post(
            Uri.parse('${ApiClient.preferredBaseUrl}/api/user/fcm-token'),
            headers: headers,
            body: jsonEncode({'fcmToken': fcmToken}),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode >= 400) {
        debugPrint('FCM token sync failed: ${response.statusCode} ${response.body}');
      }

      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        try {
          final refreshHeaders = await ApiClient.authHeaders();
          await http.post(
            Uri.parse('${ApiClient.preferredBaseUrl}/api/user/fcm-token'),
            headers: refreshHeaders,
            body: jsonEncode({'fcmToken': newToken}),
          );
        } catch (_) {}
      });
    } catch (e) {
      debugPrint('FCM token sync error: $e');
    }
  }
}

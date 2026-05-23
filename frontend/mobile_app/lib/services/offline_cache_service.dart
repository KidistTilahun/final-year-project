import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

class OfflineCacheService {
  static const String _keyUserData = 'cached_user_data';
  static const String _keyDebtData = 'cached_debt_data';
  static const String _keyCostBreakdown = 'cached_cost_breakdown';
  static const String _keyPaymentHistory = 'cached_payment_history';
  static const String _keyLastSyncTime = 'last_sync_time';
  static const String _keyLastLoginTime = 'last_login_time';
  static const String _keyIsLoggedIn = 'is_logged_in';

  // Cache user data
  static Future<void> cacheUserData(Map<String, dynamic> userData) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserData, jsonEncode(userData));
    await prefs.setString(_keyLastLoginTime, DateTime.now().toIso8601String());
    await prefs.setBool(_keyIsLoggedIn, true);
    await _updateLastSyncTime();
  }

  // Get cached user data
  static Future<Map<String, dynamic>?> getCachedUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final userDataString = prefs.getString(_keyUserData);
    if (userDataString != null) {
      try {
        return jsonDecode(userDataString) as Map<String, dynamic>;
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  // Cache debt data
  static Future<void> cacheDebtData(Map<String, dynamic> debtData) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDebtData, jsonEncode(debtData));
    await _updateLastSyncTime();
  }

  // Get cached debt data
  static Future<Map<String, dynamic>?> getCachedDebtData() async {
    final prefs = await SharedPreferences.getInstance();
    final debtDataString = prefs.getString(_keyDebtData);
    if (debtDataString != null) {
      try {
        return jsonDecode(debtDataString) as Map<String, dynamic>;
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  // Cache cost breakdown
  static Future<void> cacheCostBreakdown(Map<String, dynamic> costBreakdown) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCostBreakdown, jsonEncode(costBreakdown));
    await _updateLastSyncTime();
  }

  // Get cached cost breakdown
  static Future<Map<String, dynamic>?> getCachedCostBreakdown() async {
    final prefs = await SharedPreferences.getInstance();
    final costBreakdownString = prefs.getString(_keyCostBreakdown);
    if (costBreakdownString != null) {
      try {
        return jsonDecode(costBreakdownString) as Map<String, dynamic>;
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  // Cache payment history
  static Future<void> cachePaymentHistory(List<dynamic> paymentHistory) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPaymentHistory, jsonEncode(paymentHistory));
    await _updateLastSyncTime();
  }

  // Get cached payment history
  static Future<List<dynamic>?> getCachedPaymentHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final paymentHistoryString = prefs.getString(_keyPaymentHistory);
    if (paymentHistoryString != null) {
      try {
        return jsonDecode(paymentHistoryString) as List<dynamic>;
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  // Check if user is logged in (for offline access)
  static Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsLoggedIn) ?? false;
  }

  // Get last sync time
  static Future<String?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastSyncTime);
  }

  // Get last login time
  static Future<String?> getLastLoginTime() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastLoginTime);
  }

  // Update last sync time
  static Future<void> _updateLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastSyncTime, DateTime.now().toIso8601String());
  }

  // Clear all cached data (on logout)
  static Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUserData);
    await prefs.remove(_keyDebtData);
    await prefs.remove(_keyCostBreakdown);
    await prefs.remove(_keyPaymentHistory);
    await prefs.remove(_keyLastSyncTime);
    await prefs.remove(_keyLastLoginTime);
    await prefs.remove(_keyIsLoggedIn);
  }

  // Check internet connectivity
  static Future<bool> isConnected() async {
    final connectivityResult = await Connectivity().checkConnectivity();
    return connectivityResult != ConnectivityResult.none;
  }

  // Stream connectivity changes
  static Stream<ConnectivityResult> connectivityStream() {
    return Connectivity().onConnectivityChanged;
  }

  // Cache all student data at once
  static Future<void> cacheAllStudentData({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> debtData,
    required Map<String, dynamic> costBreakdown,
    required List<dynamic> paymentHistory,
  }) async {
    await cacheUserData(userData);
    await cacheDebtData(debtData);
    await cacheCostBreakdown(costBreakdown);
    await cachePaymentHistory(paymentHistory);
  }

  // Get all cached student data
  static Future<Map<String, dynamic>> getAllCachedData() async {
    return {
      'userData': await getCachedUserData(),
      'debtData': await getCachedDebtData(),
      'costBreakdown': await getCachedCostBreakdown(),
      'paymentHistory': await getCachedPaymentHistory(),
      'lastSyncTime': await getLastSyncTime(),
      'lastLoginTime': await getLastLoginTime(),
    };
  }
}

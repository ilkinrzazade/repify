import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_app/data/body_store.dart';
import 'package:my_app/data/nutrition.dart';
import 'package:my_app/data/workout_store.dart';

/// Error with a message that can be shown to the user.
/// "ali.mammadov99@gmail.com" -> "Ali".
String nameFromEmail(String? email) {
  final local = (email ?? '').split('@').first;
  final first = local.split(RegExp(r'[._+\-0-9]+')).firstWhere((p) => p.isNotEmpty, orElse: () => '');
  if (first.isEmpty) return 'Athlete';
  return first[0].toUpperCase() + first.substring(1).toLowerCase();
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// What the AI found in an equipment photo.
class EquipmentResult {
  final String equipment;
  final double confidence;
  final List<String> muscles;
  final List<String> exercises;
  final String tip;

  const EquipmentResult({
    required this.equipment,
    required this.confidence,
    required this.muscles,
    required this.exercises,
    required this.tip,
  });

  bool get isUnknown =>
      equipment.trim().isEmpty || equipment.toLowerCase() == 'unknown';

  factory EquipmentResult.fromJson(Map<String, dynamic> json) {
    List<String> list(Object? value) =>
        value is List ? value.map((v) => '$v').toList() : <String>[];
    return EquipmentResult(
      equipment: '${json['equipment'] ?? 'Unknown'}',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      muscles: list(json['muscles']),
      exercises: list(json['exercises']),
      tip: '${json['tip'] ?? ''}',
    );
  }
}

/// Talks to the Django REST backend.
/// Keeps the server address and the login token on the phone.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  // Tests replace this with a fake (MockClient), so no real server is needed.
  http.Client client = http.Client();

  /// 10.0.2.2 is how the Android emulator reaches the laptop it runs on.
  // The emulator reaches the laptop at 10.0.2.2. A release APK gets the online
  // server with: flutter build apk --dart-define=API_URL=https://...
  static const String defaultBaseUrl =
      String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8000');
  // A free online server can need ~1 minute to wake up.
  static const Duration _timeout = Duration(seconds: 30);

  static const String _urlKey = 'server_url';
  static const String _tokenKey = 'auth_token';
  static const String _emailKey = 'auth_email';
  static const String _nameKey = 'auth_name';

  String baseUrl = defaultBaseUrl;
  String? token;
  String? email;
  // First name (from Google or edited in Profile). Home listens to it.
  final ValueNotifier<String?> nameNotifier = ValueNotifier(null);
  String? get name => nameNotifier.value;
  set name(String? value) => nameNotifier.value = value;

  bool get isLoggedIn => token != null;

  /// Name for the Home greeting.
  String get displayName => (name != null && name!.isNotEmpty) ? name! : nameFromEmail(email);

  Future<void> loadSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      baseUrl = prefs.getString(_urlKey) ?? defaultBaseUrl;
      token = prefs.getString(_tokenKey);
      email = prefs.getString(_emailKey);
      name = prefs.getString(_nameKey);
    } catch (_) {
      // Keep the defaults if local storage is not available.
    }
  }

  Future<void> setBaseUrl(String url) async {
    var cleaned = url.trim();
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
      cleaned = 'http://$cleaned';
    }
    baseUrl = cleaned;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, cleaned);
  }

  // ---------- Auth ----------

  Future<void> login(String email, String password) async {
    final data = await _send('POST', '/api/auth/login/', body: {
      'email': email,
      'password': password,
    });
    await _saveSession(data);
  }

  Future<void> register(String email, String password) async {
    final data = await _send('POST', '/api/auth/register/', body: {
      'email': email,
      'password': password,
    });
    await _saveSession(data);
  }

  Future<void> googleLogin(String idToken) async {
    final data = await _send('POST', '/api/auth/google/', body: {'idToken': idToken});
    await _saveSession(data);
  }

  Future<void> updateName(String newName) async {
    final data = await _send('PUT', '/api/auth/me/', body: {'name': newName.trim()});
    name = data is Map ? '${data['name'] ?? ''}' : newName.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, name!);
  }

  Future<void> logout() async {
    try {
      await _send('POST', '/api/auth/logout/');
    } catch (_) {
      // Even if the server is offline, the user is logged out on the phone.
    }
    token = null;
    email = null;
    name = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_nameKey);
  }

  Future<void> _saveSession(dynamic data) async {
    if (data is! Map || data['token'] == null) {
      throw ApiException('Unexpected answer from the server.');
    }
    token = '${data['token']}';
    email = '${data['email'] ?? ''}';
    name = '${data['name'] ?? ''}';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token!);
    await prefs.setString(_emailKey, email!);
    await prefs.setString(_nameKey, name!);
  }

  // ---------- Workouts ----------

  Future<List<Workout>> fetchWorkouts() async {
    final data = await _send('GET', '/api/workouts/');
    if (data is! List) return [];
    return data
        .whereType<Map>()
        .map((w) => Workout.fromJson(Map<String, dynamic>.from(w)))
        .toList();
  }

  Future<Workout> createWorkout(Workout workout) async {
    final data = await _send('POST', '/api/workouts/', body: workout.toJson());
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return Workout.fromJson(Map<String, dynamic>.from(data));
  }

  Future<Workout> updateWorkout(Workout workout) async {
    final data = await _send('PUT', '/api/workouts/${workout.id}/', body: workout.toJson());
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return Workout.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> deleteWorkout(String id) async {
    await _send('DELETE', '/api/workouts/$id/');
  }

  // ---------- Body measurements ----------

  Future<List<BodyMeasurement>> fetchMeasurements() async {
    final data = await _send('GET', '/api/measurements/');
    if (data is! List) return [];
    return data
        .whereType<Map>()
        .map((m) => BodyMeasurement.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<BodyMeasurement> createMeasurement(BodyMeasurement measurement) async {
    final data = await _send('POST', '/api/measurements/', body: measurement.toJson());
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return BodyMeasurement.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> deleteMeasurement(String id) async {
    await _send('DELETE', '/api/measurements/$id/');
  }

  // ---------- Nutrition ----------

  // null when the user has not set up a profile yet.
  Future<NutritionProfile?> fetchProfile() async {
    try {
      final data = await _send('GET', '/api/profile/');
      if (data is! Map) return null;
      return NutritionProfile.fromJson(Map<String, dynamic>.from(data));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<NutritionProfile> saveProfile(NutritionProfile profile) async {
    final data = await _send('PUT', '/api/profile/', body: profile.toJson());
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return NutritionProfile.fromJson(Map<String, dynamic>.from(data));
  }

  Future<List<Meal>> fetchMeals({DateTime? since}) async {
    final query = since == null ? '' : '?since=${dateText(since)}';
    final data = await _send('GET', '/api/meals/$query');
    if (data is! List) return [];
    return data.whereType<Map>().map((m) => Meal.fromJson(Map<String, dynamic>.from(m))).toList();
  }

  Future<Meal> createMeal(Meal meal) async {
    final data = await _send('POST', '/api/meals/', body: meal.toJson());
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return Meal.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> deleteMeal(String id) async {
    await _send('DELETE', '/api/meals/$id/');
  }

  // Sends a photo of a meal. The server asks the AI for calories and macros.
  Future<FoodEstimate> recognizeFood(List<int> imageBytes) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/nutrition/recognize/'),
    );
    if (token != null) request.headers['Authorization'] = 'Token $token';
    request.headers['Accept'] = 'application/json';
    request.files.add(http.MultipartFile.fromBytes('image', imageBytes, filename: 'meal.jpg'));

    late http.Response response;
    try {
      final streamed = await client.send(request).timeout(const Duration(seconds: 60));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw ApiException('Cannot reach the server at $baseUrl');
    }
    if (response.statusCode == 401) {
      throw ApiException('Session expired. Please log in again.');
    }
    if (response.statusCode >= 400) {
      throw ApiException(_errorMessage(response), statusCode: response.statusCode);
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return FoodEstimate.fromJson(Map<String, dynamic>.from(data));
  }

  // ---------- AI equipment scanner ----------

  /// Sends a photo to the server, which asks the AI what equipment it shows.
  Future<EquipmentResult> recognizeEquipment(List<int> imageBytes) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/equipment/recognize/'),
    );
    if (token != null) request.headers['Authorization'] = 'Token $token';
    request.headers['Accept'] = 'application/json';
    request.files.add(
      http.MultipartFile.fromBytes('image', imageBytes, filename: 'equipment.jpg'),
    );

    late http.Response response;
    try {
      final streamed = await client.send(request).timeout(const Duration(seconds: 60));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw ApiException('Cannot reach the server at $baseUrl');
    }
    if (response.statusCode == 401) {
      throw ApiException('Session expired. Please log in again.');
    }
    if (response.statusCode >= 400) {
      throw ApiException(_errorMessage(response));
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map) throw ApiException('Unexpected answer from the server.');
    return EquipmentResult.fromJson(Map<String, dynamic>.from(data));
  }

  // ---------- AI Coach ----------

  /// Sends the chat to the server. The server adds a summary of my workouts
  /// and asks the AI. Returns the coach's answer.
  Future<String> coachChat(
    List<Map<String, String>> messages, {
    Map<String, num>? health,
  }) async {
    final data = await _send(
      'POST',
      '/api/coach/chat/',
      body: {
        'messages': messages,
        'health': ?health,
      },
      timeout: const Duration(seconds: 60),
    );
    if (data is! Map || data['reply'] == null) {
      throw ApiException('Unexpected answer from the server.');
    }
    return '${data['reply']}';
  }

  /// True when the server answers.
  Future<bool> ping() async {
    try {
      await _send('GET', '/api/health/');
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------- HTTP ----------

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Token $token',
      };

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async {
    final limit = timeout ?? _timeout;
    final uri = Uri.parse('$baseUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    late http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await client.get(uri, headers: _headers).timeout(limit);
        case 'POST':
          response = await client
              .post(uri, headers: _headers, body: encoded)
              .timeout(limit);
        case 'PUT':
          response = await client
              .put(uri, headers: _headers, body: encoded)
              .timeout(limit);
        case 'DELETE':
          response = await client.delete(uri, headers: _headers).timeout(limit);
        default:
          throw ApiException('Unsupported method $method');
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Cannot reach the server at $baseUrl');
    }

    if (response.statusCode == 401) {
      throw ApiException('Session expired. Please log in again.');
    }
    if (response.statusCode >= 400) {
      throw ApiException(_errorMessage(response), statusCode: response.statusCode);
    }
    if (response.body.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Turns a Django REST error like {"email": ["Enter a valid email."]}
  /// into a readable sentence.
  String _errorMessage(http.Response response) {
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map) {
        if (data['detail'] != null) return '${data['detail']}';
        for (final value in data.values) {
          if (value is List && value.isNotEmpty) return '${value.first}';
          if (value is String) return value;
        }
      }
    } catch (_) {
      // Not JSON: fall through to the generic message.
    }
    return 'Server error (${response.statusCode})';
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_app/services/api_client.dart';

// Body measurements (weight, arm, waist...) and progress photos.
// Measurements are synced with the server, photos stay on the phone.

class BodyField {
  // Same name as in the server's JSON.
  final String key;
  final String label;
  final String unit;
  final IconData icon;
  final double min;
  final double max;

  const BodyField(this.key, this.label, this.unit, this.icon, this.min, this.max);
}

const List<BodyField> bodyFields = [
  BodyField('weightKg', 'Weight', 'kg', Icons.monitor_weight_outlined, 20, 400),
  BodyField('armCm', 'Arm', 'cm', Icons.fitness_center, 10, 100),
  BodyField('chestCm', 'Chest', 'cm', Icons.accessibility_new, 30, 250),
  BodyField('waistCm', 'Waist', 'cm', Icons.straighten, 30, 250),
  BodyField('hipsCm', 'Hips', 'cm', Icons.straighten, 30, 250),
  BodyField('thighCm', 'Thigh', 'cm', Icons.directions_walk, 20, 150),
  BodyField('calfCm', 'Calf', 'cm', Icons.directions_run, 15, 100),
];

BodyField bodyField(String key) => bodyFields.firstWhere((f) => f.key == key);

// null when the value is fine, otherwise a short message.
String? validateBodyValue(BodyField field, double value) {
  if (value < field.min || value > field.max) {
    return '${field.label}: ${field.min.round()}-${field.max.round()} ${field.unit}';
  }
  return null;
}

String _two(int n) => n.toString().padLeft(2, '0');

String dateText(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

class BodyMeasurement {
  static int _nextId = 0;

  // Server id once synced, otherwise a temporary local id.
  final String id;
  final DateTime date;
  final Map<String, double> values;

  BodyMeasurement({String? id, required this.date, required this.values})
      : id = id ?? 'local-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  bool get isSynced => int.tryParse(id) != null;

  Map<String, dynamic> toJson() => {
        'date': dateText(date),
        for (final f in bodyFields) f.key: values[f.key],
      };

  Map<String, dynamic> toCacheJson() => {'id': id, ...toJson()};

  factory BodyMeasurement.fromJson(Map<String, dynamic> json) {
    final values = <String, double>{};
    for (final f in bodyFields) {
      final v = json[f.key];
      if (v is num) values[f.key] = v.toDouble();
    }
    return BodyMeasurement(
      id: json['id'] == null ? null : '${json['id']}',
      date: DateTime.tryParse('${json['date']}') ?? DateTime.now(),
      values: values,
    );
  }
}

class ProgressPhoto {
  final String path;
  final DateTime date;

  const ProgressPhoto({required this.path, required this.date});

  Map<String, dynamic> toJson() => {'path': path, 'date': date.toIso8601String()};

  factory ProgressPhoto.fromJson(Map<String, dynamic> json) => ProgressPhoto(
        path: '${json['path']}',
        date: DateTime.tryParse('${json['date']}') ?? DateTime.now(),
      );
}

// All values of one field, oldest first.
List<(DateTime, double)> seriesFor(Iterable<BodyMeasurement> list, String key) {
  final points = [
    for (final m in list)
      if (m.values[key] != null) (m.date, m.values[key]!),
  ];
  points.sort((a, b) => a.$1.compareTo(b.$1));
  return points;
}

double? latestValue(Iterable<BodyMeasurement> list, String key) {
  final points = seriesFor(list, key);
  return points.isEmpty ? null : points.last.$2;
}

// Change from the first to the latest value, e.g. arm +1.5 cm.
double? changeFor(Iterable<BodyMeasurement> list, String key) {
  final points = seriesFor(list, key);
  if (points.length < 2) return null;
  return points.last.$2 - points.first.$2;
}

class BodyStore extends ChangeNotifier {
  BodyStore._();
  static final BodyStore instance = BodyStore._();

  List<BodyMeasurement> _measurements = []; // newest first
  List<ProgressPhoto> _photos = []; // oldest first
  bool isLoading = false;
  String? error;
  bool _loaded = false;

  List<BodyMeasurement> get measurements => List.unmodifiable(_measurements);
  List<ProgressPhoto> get photos => List.unmodifiable(_photos);

  // Saved per account, so another user on the same phone sees nothing.
  String get _account => ApiClient.instance.email ?? '';
  String get _measurementsKey => 'body_measurements_$_account';
  String get _photosKey => 'progress_photos_$_account';

  void _sort() {
    _measurements.sort((a, b) => b.date.compareTo(a.date));
    _photos.sort((a, b) => a.date.compareTo(b.date));
  }

  // Loads once, for screens that only need the latest values.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await load();
  }

  // Local copy first, then the server.
  Future<void> load() async {
    _loaded = true;
    await _loadCache();
    await refresh();
  }

  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawMeasurements = prefs.getString(_measurementsKey);
      if (rawMeasurements != null) {
        _measurements = (jsonDecode(rawMeasurements) as List)
            .whereType<Map>()
            .map((m) => BodyMeasurement.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      final rawPhotos = prefs.getString(_photosKey);
      if (rawPhotos != null) {
        _photos = (jsonDecode(rawPhotos) as List)
            .whereType<Map>()
            .map((p) => ProgressPhoto.fromJson(Map<String, dynamic>.from(p)))
            .toList();
      }
    } catch (_) {
      // A broken cache is not a reason to crash.
    }
    _sort();
    notifyListeners();
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _measurementsKey,
        jsonEncode(_measurements.map((m) => m.toCacheJson()).toList()),
      );
      await prefs.setString(_photosKey, jsonEncode(_photos.map((p) => p.toJson()).toList()));
    } catch (_) {}
  }

  // Uploads measurements saved offline, then downloads the list.
  Future<void> refresh() async {
    if (!ApiClient.instance.isLoggedIn || isLoading) return;
    isLoading = true;
    notifyListeners();
    try {
      for (final pending in _measurements.where((m) => !m.isSynced).toList()) {
        final saved = await ApiClient.instance.createMeasurement(pending);
        _measurements.remove(pending);
        _measurements.add(saved);
      }
      _measurements = await ApiClient.instance.fetchMeasurements();
      error = null;
    } catch (e) {
      error = e is ApiException ? e.message : 'Could not sync measurements.';
    }
    _sort();
    isLoading = false;
    notifyListeners();
    await _saveCache();
  }

  Future<void> addMeasurement(BodyMeasurement measurement) async {
    _measurements.add(measurement);
    _sort();
    notifyListeners();
    await _saveCache();
    try {
      final saved = await ApiClient.instance.createMeasurement(measurement);
      _measurements.remove(measurement);
      _measurements.add(saved);
      _sort();
      notifyListeners();
      await _saveCache();
    } catch (_) {
      // Offline: it stays local and is uploaded on the next refresh.
    }
  }

  Future<void> removeMeasurement(BodyMeasurement measurement) async {
    _measurements.remove(measurement);
    notifyListeners();
    await _saveCache();
    if (measurement.isSynced) {
      try {
        await ApiClient.instance.deleteMeasurement(measurement.id);
      } catch (_) {}
    }
  }

  // Copies the picked image into the app folder, so it is not lost
  // when the system cleans the cache.
  Future<void> addPhoto(String sourcePath, DateTime date) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/progress_photos');
    await folder.create(recursive: true);
    final target = '${folder.path}/photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(sourcePath).copy(target);
    _photos.add(ProgressPhoto(path: target, date: date));
    _sort();
    notifyListeners();
    await _saveCache();
  }

  Future<void> removePhoto(ProgressPhoto photo) async {
    _photos.remove(photo);
    notifyListeners();
    await _saveCache();
    try {
      await File(photo.path).delete();
    } catch (_) {}
  }

  // On log out. Photos stay on disk, saved under the account's email.
  void clear() {
    _measurements = [];
    _photos = [];
    error = null;
    _loaded = false;
    notifyListeners();
  }
}

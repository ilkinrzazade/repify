import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_app/services/api_client.dart';

// Nutrition: profile, daily targets, meals and the AI food estimate.

const Map<String, String> activityLabels = {
  'low': 'Low: mostly sitting',
  'medium': 'Medium: training 3-4 times a week',
  'high': 'High: active job or daily training',
};

const Map<String, String> goalLabels = {
  'lose': 'Lose fat',
  'maintain': 'Maintain',
  'gain': 'Build muscle',
};

const Map<String, double> activityFactors = {'low': 1.375, 'medium': 1.55, 'high': 1.725};

class NutritionProfile {
  final double heightCm;
  final int birthYear;
  final String sex; // male / female
  final String activity; // low / medium / high
  final String goal; // lose / maintain / gain

  const NutritionProfile({
    required this.heightCm,
    required this.birthYear,
    required this.sex,
    required this.activity,
    required this.goal,
  });

  Map<String, dynamic> toJson() => {
        'heightCm': heightCm,
        'birthYear': birthYear,
        'sex': sex,
        'activity': activity,
        'goal': goal,
      };

  factory NutritionProfile.fromJson(Map<String, dynamic> json) => NutritionProfile(
        heightCm: (json['heightCm'] as num?)?.toDouble() ?? 175,
        birthYear: (json['birthYear'] as num?)?.toInt() ?? 2000,
        sex: '${json['sex'] ?? 'male'}',
        activity: '${json['activity'] ?? 'medium'}',
        goal: '${json['goal'] ?? 'maintain'}',
      );
}

class NutritionTargets {
  final int kcal;
  final int protein;
  final int carbs;
  final int fat;

  const NutritionTargets({
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
  });
}

// Mifflin-St Jeor formula: calories the body burns at rest.
double restingCalories(NutritionProfile p, double weightKg, int year) {
  final age = year - p.birthYear;
  return 10 * weightKg + 6.25 * p.heightCm - 5 * age + (p.sex == 'female' ? -161 : 5);
}

NutritionTargets calculateTargets(NutritionProfile p, double weightKg, {int? year}) {
  final maintenance =
      restingCalories(p, weightKg, year ?? DateTime.now().year) * (activityFactors[p.activity] ?? 1.55);
  var kcal = switch (p.goal) {
    'lose' => maintenance * 0.85,
    'gain' => maintenance * 1.10,
    _ => maintenance,
  };
  // Never suggest very low calories.
  kcal = math.max(kcal, p.sex == 'female' ? 1200.0 : 1500.0);

  final proteinPerKg = switch (p.goal) {
    'lose' => 2.0,
    'gain' => 1.8,
    _ => 1.6,
  };
  final protein = weightKg * proteinPerKg;
  final fat = kcal * 0.25 / 9;
  final carbs = math.max(0.0, (kcal - protein * 4 - fat * 9) / 4);
  return NutritionTargets(
    kcal: (kcal / 10).round() * 10,
    protein: protein.round(),
    carbs: carbs.round(),
    fat: fat.round(),
  );
}

class Meal {
  static int _nextId = 0;

  final String id;
  final String name;
  final DateTime eatenAt;
  final int kcal;
  final double protein;
  final double carbs;
  final double fat;
  final bool fromAi;

  Meal({
    String? id,
    required this.name,
    required this.eatenAt,
    required this.kcal,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.fromAi = false,
  }) : id = id ?? 'local-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  bool get isSynced => int.tryParse(id) != null;

  Map<String, dynamic> toJson() => {
        'name': name,
        'eatenAt': eatenAt.toUtc().toIso8601String(),
        'kcal': kcal,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'fromAi': fromAi,
      };

  Map<String, dynamic> toCacheJson() => {'id': id, ...toJson()};

  factory Meal.fromJson(Map<String, dynamic> json) => Meal(
        id: json['id'] == null ? null : '${json['id']}',
        name: '${json['name'] ?? 'Meal'}',
        eatenAt: (DateTime.tryParse('${json['eatenAt']}') ?? DateTime.now()).toLocal(),
        kcal: (json['kcal'] as num?)?.round() ?? 0,
        protein: (json['protein'] as num?)?.toDouble() ?? 0,
        carbs: (json['carbs'] as num?)?.toDouble() ?? 0,
        fat: (json['fat'] as num?)?.toDouble() ?? 0,
        fromAi: json['fromAi'] == true,
      );
}

class MacroTotals {
  final int kcal;
  final double protein;
  final double carbs;
  final double fat;

  const MacroTotals(this.kcal, this.protein, this.carbs, this.fat);
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

// Meals of one day, in the order they were eaten.
List<Meal> mealsOn(Iterable<Meal> meals, DateTime day) =>
    meals.where((m) => sameDay(m.eatenAt, day)).toList()
      ..sort((a, b) => a.eatenAt.compareTo(b.eatenAt));

MacroTotals totalsOn(Iterable<Meal> meals, DateTime day) {
  final list = mealsOn(meals, day);
  return MacroTotals(
    list.fold<int>(0, (s, m) => s + m.kcal),
    list.fold<double>(0, (s, m) => s + m.protein),
    list.fold<double>(0, (s, m) => s + m.carbs),
    list.fold<double>(0, (s, m) => s + m.fat),
  );
}

// Meals eaten before, newest first and each name once, for "quick add".
List<Meal> recentMeals(Iterable<Meal> meals, {int limit = 6}) {
  final sorted = meals.toList()..sort((a, b) => b.eatenAt.compareTo(a.eatenAt));
  final seen = <String>{};
  final result = <Meal>[];
  for (final m in sorted) {
    if (seen.add(m.name.trim().toLowerCase())) result.add(m);
    if (result.length == limit) break;
  }
  return result;
}

class FoodItem {
  final String name;
  final int grams;
  final int kcal;

  const FoodItem(this.name, this.grams, this.kcal);
}

// What the AI thinks is on the plate. The user checks it before saving.
class FoodEstimate {
  final String name;
  final List<FoodItem> items;
  final int kcal;
  final double protein;
  final double carbs;
  final double fat;
  final double confidence;
  final String note;

  const FoodEstimate({
    required this.name,
    required this.items,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.confidence,
    required this.note,
  });

  factory FoodEstimate.fromJson(Map<String, dynamic> json) {
    final items = (json['items'] is List ? json['items'] as List : const [])
        .whereType<Map>()
        .map((i) => FoodItem(
              '${i['name'] ?? ''}',
              (i['grams'] as num?)?.round() ?? 0,
              (i['kcal'] as num?)?.round() ?? 0,
            ))
        .toList();
    return FoodEstimate(
      name: '${json['name'] ?? 'Meal'}',
      items: items,
      kcal: (json['kcal'] as num?)?.round() ?? 0,
      protein: (json['protein'] as num?)?.toDouble() ?? 0,
      carbs: (json['carbs'] as num?)?.toDouble() ?? 0,
      fat: (json['fat'] as num?)?.toDouble() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      note: '${json['note'] ?? ''}',
    );
  }
}

class NutritionStore extends ChangeNotifier {
  NutritionStore._();
  static final NutritionStore instance = NutritionStore._();

  List<Meal> _meals = []; // newest first
  NutritionProfile? profile;
  bool isLoading = false;
  String? error;
  bool _loaded = false;

  List<Meal> get meals => List.unmodifiable(_meals);

  String get _account => ApiClient.instance.email ?? '';
  String get _mealsKey => 'meals_$_account';
  String get _profileKey => 'nutrition_profile_$_account';

  // Loads once per app start (the home card and the screen both call it).
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    await _loadCache();
    await refresh();
  }

  void _sort() => _meals.sort((a, b) => b.eatenAt.compareTo(a.eatenAt));

  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawMeals = prefs.getString(_mealsKey);
      if (rawMeals != null) {
        _meals = (jsonDecode(rawMeals) as List)
            .whereType<Map>()
            .map((m) => Meal.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      final rawProfile = prefs.getString(_profileKey);
      if (rawProfile != null) {
        profile = NutritionProfile.fromJson(Map<String, dynamic>.from(jsonDecode(rawProfile) as Map));
      }
    } catch (_) {}
    _sort();
    notifyListeners();
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_mealsKey, jsonEncode(_meals.map((m) => m.toCacheJson()).toList()));
      if (profile != null) await prefs.setString(_profileKey, jsonEncode(profile!.toJson()));
    } catch (_) {}
  }

  Future<void> refresh() async {
    if (!ApiClient.instance.isLoggedIn || isLoading) return;
    isLoading = true;
    notifyListeners();
    try {
      for (final pending in _meals.where((m) => !m.isSynced).toList()) {
        final saved = await ApiClient.instance.createMeal(pending);
        _meals.remove(pending);
        _meals.add(saved);
      }
      final since = DateTime.now().subtract(const Duration(days: 30));
      _meals = await ApiClient.instance.fetchMeals(since: since);
      profile = await ApiClient.instance.fetchProfile() ?? profile;
      error = null;
    } catch (e) {
      error = e is ApiException ? e.message : 'Could not sync meals.';
    }
    _sort();
    isLoading = false;
    notifyListeners();
    await _saveCache();
  }

  Future<void> addMeal(Meal meal) async {
    _meals.add(meal);
    _sort();
    notifyListeners();
    await _saveCache();
    try {
      final saved = await ApiClient.instance.createMeal(meal);
      _meals.remove(meal);
      _meals.add(saved);
      _sort();
      notifyListeners();
      await _saveCache();
    } catch (_) {
      // Offline: uploaded on the next refresh.
    }
  }

  Future<void> removeMeal(Meal meal) async {
    _meals.remove(meal);
    notifyListeners();
    await _saveCache();
    if (meal.isSynced) {
      try {
        await ApiClient.instance.deleteMeal(meal.id);
      } catch (_) {}
    }
  }

  // Throws ApiException if the server says no, so the form can show it.
  Future<void> saveProfile(NutritionProfile newProfile) async {
    profile = await ApiClient.instance.saveProfile(newProfile);
    notifyListeners();
    await _saveCache();
  }

  void clear() {
    _meals = [];
    profile = null;
    error = null;
    _loaded = false;
    notifyListeners();
  }
}

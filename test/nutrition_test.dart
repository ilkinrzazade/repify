import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/data/nutrition.dart';
import 'package:my_app/screens/nutrition_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const man = NutritionProfile(heightCm: 180, birthYear: 1999, sex: 'male', activity: 'medium', goal: 'gain');

  test('daily targets with the Mifflin-St Jeor formula', () {
    // 10 x 79 + 6.25 x 180 - 5 x 27 + 5 = 1785 kcal at rest, x 1.55 activity, +10% to build muscle.
    expect(restingCalories(man, 79, 2026), 1785);
    final t = calculateTargets(man, 79, year: 2026);
    expect(t.kcal, 3040);
    expect(t.protein, 142);
    expect(t.fat, 85);
    expect(t.carbs, 428);
  });

  test('the goal changes the calories', () {
    NutritionTargets withGoal(String goal) => calculateTargets(
          NutritionProfile(heightCm: 180, birthYear: 1999, sex: 'male', activity: 'medium', goal: goal),
          79,
          year: 2026,
        );
    expect(withGoal('lose').kcal, lessThan(withGoal('maintain').kcal));
    expect(withGoal('maintain').kcal, lessThan(withGoal('gain').kcal));
  });

  test('never suggests very low calories', () {
    const small = NutritionProfile(heightCm: 150, birthYear: 1966, sex: 'female', activity: 'low', goal: 'lose');
    expect(calculateTargets(small, 40, year: 2026).kcal, 1200);
  });

  test('meal JSON matches the server', () {
    final meal = Meal(name: 'Pasta', eatenAt: DateTime.utc(2026, 12, 9, 13), kcal: 700, protein: 25);
    final json = meal.toJson();
    expect(json['eatenAt'], '2026-12-09T13:00:00.000Z');
    expect(json['kcal'], 700);
    expect(meal.isSynced, isFalse);

    final saved = Meal.fromJson({'id': 5, 'name': 'Pasta', 'eatenAt': '2026-12-09T13:00:00Z', 'kcal': 700, 'fromAi': true});
    expect(saved.isSynced, isTrue);
    expect(saved.fromAi, isTrue);
    expect(saved.protein, 0);
  });

  test('totals only count the chosen day', () {
    final day = DateTime(2026, 12, 9);
    final meals = [
      Meal(name: 'Oats', eatenAt: DateTime(2026, 12, 9, 8), kcal: 400, protein: 15),
      Meal(name: 'Chicken', eatenAt: DateTime(2026, 12, 9, 13), kcal: 650, protein: 48),
      Meal(name: 'Pizza', eatenAt: DateTime(2026, 12, 8, 20), kcal: 900, protein: 30),
    ];
    final totals = totalsOn(meals, day);
    expect(totals.kcal, 1050);
    expect(totals.protein, 63);
    expect(mealsOn(meals, day).first.name, 'Oats');
  });

  test('quick add shows each meal once, newest first', () {
    final meals = [
      Meal(name: 'Oats', eatenAt: DateTime(2026, 12, 7, 8), kcal: 400),
      Meal(name: 'oats', eatenAt: DateTime(2026, 12, 9, 8), kcal: 420),
      Meal(name: 'Chicken', eatenAt: DateTime(2026, 12, 8, 13), kcal: 650),
    ];
    final recent = recentMeals(meals);
    expect(recent.map((m) => m.name), ['oats', 'Chicken']);
  });

  test('AI estimate is read from the server answer', () {
    final estimate = FoodEstimate.fromJson({
      'name': 'Chicken and rice',
      'items': [
        {'name': 'Chicken', 'grams': 150, 'kcal': 250},
        {'name': 'Rice', 'grams': 200, 'kcal': 260},
      ],
      'kcal': 510,
      'protein': 50,
      'carbs': 56,
      'fat': 7,
      'confidence': 0.8,
      'note': 'Portion looks medium.',
    });
    expect(estimate.items.length, 2);
    expect(estimate.items.first.grams, 150);
    expect(estimate.kcal, 510);
    expect(estimate.confidence, 0.8);
  });

  testWidgets('Nutrition asks for a goal first', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: NutritionScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Set your daily goal'), findsOneWidget);
    expect(find.text('Snap meal (AI)'), findsOneWidget);
  });
}

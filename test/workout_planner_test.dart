import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/data/workout_store.dart';
import 'package:my_app/logic/coach.dart';
import 'package:my_app/logic/workout_planner.dart';
import 'package:my_app/screens/smart_workout_screen.dart';

WorkoutFocus focusNamed(String name) => workoutFocuses.firstWhere((f) => f.name == name);

Workout session(DateTime date, List<Exercise> exercises) =>
    Workout(name: 'Test', date: date, exercises: exercises, duration: const Duration(minutes: 50));

void main() {
  final now = DateTime(2026, 12, 9, 18);
  final history = [
    session(now.subtract(const Duration(days: 4)), const [
      Exercise(name: 'Bench Press', sets: '3', reps: '10', weight: '60'),
      Exercise(name: 'Dips', sets: '3', reps: '12', weight: '0'),
    ]),
  ];

  test('more time gives more exercises', () {
    expect(exerciseCount(20, TrainingGoal.muscle), 3);
    expect(exerciseCount(45, TrainingGoal.muscle), 6);
    expect(exerciseCount(60, TrainingGoal.muscle), 7);
    expect(exerciseCount(30, TrainingGoal.strength), 3);
    expect(exerciseCount(20, TrainingGoal.strength), 2);
  });

  test('plan starts with the main lifts', () {
    final plan = generatePlan(
      focus: focusNamed('Push Day'),
      minutes: 45,
      goal: TrainingGoal.strength,
      history: history,
    );
    expect(plan.exercises.length, 5);
    expect(plan.exercises.where((e) => e.main).length, 2);
    expect(plan.exercises.first.name, 'Bench Press');
    expect(plan.exercises.first.sets, 4);
    expect(plan.exercises.first.reps, 5);
    // No exercise twice.
    expect(plan.exercises.map((e) => e.name).toSet().length, plan.exercises.length);
  });

  test('weights come from the history', () {
    // 10 reps at 60 kg -> one-rep max about 80 kg.
    final last = history.first.exercises.first;
    expect(estimatedOneRepMax(60, 10), closeTo(80, 0.01));
    expect(plannedWeight(last, 'Bench Press', 5).weight, 67.5);
    // Same reps as last time: add the normal 2.5 kg step.
    expect(plannedWeight(last, 'Bench Press', 10).weight, 62.5);
    expect(plannedWeight(null, 'Bench Press', 8).weight, isNull);
    expect(plannedWeight(history.first.exercises[1], 'Dips', 12).weight, 0);
  });

  test('swap picks another exercise of the same kind', () {
    final plan = generatePlan(
      focus: focusNamed('Leg Day'),
      minutes: 30,
      goal: TrainingGoal.muscle,
      history: const [],
    );
    final swapped = swapExercise(plan, 0, const []);
    expect(swapped.exercises.length, plan.exercises.length);
    expect(swapped.exercises.first.name, isNot(plan.exercises.first.name));
    expect(swapped.exercises.first.main, isTrue);
    expect(focusNamed('Leg Day').mainLifts, contains(swapped.exercises.first.name));
  });

  test('regenerate keeps the plan valid', () {
    final focus = focusNamed('Pull Day');
    for (var seed = 1; seed < 5; seed++) {
      final plan = generatePlan(
        focus: focus,
        minutes: 60,
        goal: TrainingGoal.muscle,
        history: const [],
        seed: seed,
      );
      final main = plan.exercises.where((e) => e.main).map((e) => e.name);
      final other = plan.exercises.where((e) => !e.main).map((e) => e.name);
      expect(main.every(focus.mainLifts.contains), isTrue);
      expect(other.every(focus.accessories.contains), isTrue);
    }
  });

  test('a recovering muscle group is not recommended', () {
    final legsToday = [
      session(now, const [Exercise(name: 'Squat', sets: '4', reps: '6', weight: '100')]),
    ];
    final statuses = muscleRecovery(legsToday, now: now);
    final legs = readinessOf(focusNamed('Leg Day'), statuses);
    expect(legs.ready, isFalse);
    expect(legs.recovering, ['Legs']);
    expect(recommendedFocus(statuses).name, isNot('Leg Day'));
    expect(recommendedFocus(statuses).name, isNot('Full Body'));
  });

  test('the AI question lists the plan', () {
    final plan = generatePlan(
      focus: focusNamed('Push Day'),
      minutes: 30,
      goal: TrainingGoal.muscle,
      history: history,
    );
    final prompt = explainPrompt(plan);
    expect(prompt, contains('30-minute Push Day'));
    expect(prompt, contains('Bench Press: 4 x 8'));
    expect(prompt, contains('muscle growth'));
  });

  testWidgets('Smart workout creates a plan', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SmartWorkoutScreen()));
    expect(find.text('What do you want to train?'), findsOneWidget);

    await tester.tap(find.text('Create my plan'));
    await tester.pumpAndSettle();

    expect(find.text('Your plan'), findsOneWidget);
    expect(find.text('Let AI explain this plan'), findsOneWidget);
  });
}

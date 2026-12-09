import 'dart:math' as math;

import 'package:my_app/data/workout_store.dart';
import 'package:my_app/logic/coach.dart';
import 'package:my_app/logic/exercise_catalog.dart';
import 'package:my_app/logic/workout_stats.dart';

// Smart Workout: builds a ready plan from a focus, the time and a goal.
// Everything here is plain logic, so it is easy to test.

enum TrainingGoal { strength, muscle }

String goalLabel(TrainingGoal goal) =>
    goal == TrainingGoal.strength ? 'Strength' : 'Muscle growth';

class WorkoutFocus {
  final String name;
  final String description;
  // These groups should be rested before this workout.
  final List<String> groups;
  // Big compound lifts come first in the plan.
  final List<String> mainLifts;
  final List<String> accessories;

  const WorkoutFocus({
    required this.name,
    required this.description,
    required this.groups,
    required this.mainLifts,
    required this.accessories,
  });
}

const List<WorkoutFocus> workoutFocuses = [
  WorkoutFocus(
    name: 'Push Day',
    description: 'Chest · Shoulders · Triceps',
    groups: ['Chest', 'Shoulders'],
    mainLifts: ['Bench Press', 'Overhead Press', 'Incline Bench Press', 'Dumbbell Bench Press'],
    accessories: [
      'Dumbbell Shoulder Press',
      'Chest Fly',
      'Lateral Raise',
      'Triceps Pushdown',
      'Cable Crossover',
      'Dips',
      'Skull Crusher',
    ],
  ),
  WorkoutFocus(
    name: 'Pull Day',
    description: 'Back · Biceps',
    groups: ['Back'],
    mainLifts: ['Deadlift', 'Barbell Row', 'Pull-up', 'Lat Pulldown'],
    accessories: [
      'Seated Cable Row',
      'Dumbbell Row',
      'Biceps Curl',
      'Face Pull',
      'Hammer Curl',
      'Rear Delt Fly',
      'Preacher Curl',
    ],
  ),
  WorkoutFocus(
    name: 'Leg Day',
    description: 'Quads · Hamstrings · Calves',
    groups: ['Legs'],
    mainLifts: ['Squat', 'Leg Press', 'Romanian Deadlift'],
    accessories: ['Lunges', 'Leg Curl', 'Leg Extension', 'Calf Raise'],
  ),
  WorkoutFocus(
    name: 'Upper Body',
    description: 'Chest · Back · Shoulders · Arms',
    groups: ['Chest', 'Back', 'Shoulders'],
    mainLifts: ['Bench Press', 'Barbell Row', 'Overhead Press', 'Lat Pulldown'],
    accessories: [
      'Dumbbell Row',
      'Lateral Raise',
      'Biceps Curl',
      'Triceps Pushdown',
      'Chest Fly',
      'Face Pull',
    ],
  ),
  WorkoutFocus(
    name: 'Full Body',
    description: 'Every big muscle group',
    groups: ['Chest', 'Back', 'Legs'],
    mainLifts: ['Squat', 'Bench Press', 'Barbell Row', 'Romanian Deadlift'],
    accessories: [
      'Lat Pulldown',
      'Overhead Press',
      'Lunges',
      'Biceps Curl',
      'Triceps Pushdown',
      'Leg Curl',
    ],
  ),
];

const List<int> planDurations = [20, 30, 45, 60];

class PlannedExercise {
  final String name;
  final bool main;
  final int sets;
  final int reps;
  // null: no history yet. 0: bodyweight.
  final double? weight;
  final int restSeconds;
  final String note;

  const PlannedExercise({
    required this.name,
    required this.main,
    required this.sets,
    required this.reps,
    required this.weight,
    required this.restSeconds,
    required this.note,
  });

  String get weightText {
    if (weight == null) return 'Your choice';
    if (weight == 0) return 'Bodyweight';
    return '${formatKg(weight!)} kg';
  }

  String get restText {
    final m = restSeconds ~/ 60;
    final s = restSeconds % 60;
    return s == 0 ? '$m min' : '$m:${s.toString().padLeft(2, '0')} min';
  }
}

class WorkoutPlan {
  final WorkoutFocus focus;
  final TrainingGoal goal;
  final int minutes;
  final List<PlannedExercise> exercises;

  const WorkoutPlan({
    required this.focus,
    required this.goal,
    required this.minutes,
    required this.exercises,
  });

  int get totalSets => exercises.fold<int>(0, (sum, e) => sum + e.sets);

  // About 45 seconds of work per set plus the rest after it.
  int get estimatedMinutes =>
      (exercises.fold<int>(0, (sum, e) => sum + e.sets * (45 + e.restSeconds)) / 60).round();

  WorkoutPlan withExercises(List<PlannedExercise> list) =>
      WorkoutPlan(focus: focus, goal: goal, minutes: minutes, exercises: list);
}

// ---------- Recovery ----------

class FocusReadiness {
  final WorkoutFocus focus;
  final List<String> recovering;
  // Days since the most recently trained group of this focus (max 7).
  final int restDays;

  const FocusReadiness(this.focus, this.recovering, this.restDays);

  bool get ready => recovering.isEmpty;
}

FocusReadiness readinessOf(WorkoutFocus focus, List<MuscleStatus> statuses) {
  final recovering = <String>[];
  var restDays = 7;
  for (final group in focus.groups) {
    final status = statuses.firstWhere(
      (s) => s.group == group,
      orElse: () => MuscleStatus(group, null),
    );
    if (!status.ready) recovering.add(group);
    restDays = math.min(restDays, status.daysSince ?? 7);
  }
  return FocusReadiness(focus, recovering, restDays);
}

// The rested focus whose muscles had the longest break.
WorkoutFocus recommendedFocus(List<MuscleStatus> statuses) {
  FocusReadiness? best;
  for (final focus in workoutFocuses) {
    final r = readinessOf(focus, statuses);
    if (!r.ready) continue;
    if (best == null || r.restDays > best.restDays) best = r;
  }
  return best?.focus ?? workoutFocuses.last;
}

// ---------- Building the plan ----------

int exerciseCount(int minutes, TrainingGoal goal) {
  // Heavy sets need longer rests, so strength plans have fewer exercises.
  final perExercise = goal == TrainingGoal.strength ? 10 : 8;
  return math.min(7, math.max(2, (minutes / perExercise).round()));
}

// (sets, reps, rest seconds)
(int, int, int) setScheme(TrainingGoal goal, bool main) {
  if (goal == TrainingGoal.strength) return main ? (4, 5, 150) : (3, 8, 90);
  return main ? (4, 8, 90) : (3, 12, 60);
}

// Epley formula: one-rep max = weight x (1 + reps / 30).
double estimatedOneRepMax(double weight, int reps) => weight * (1 + reps / 30);

double _roundDown(double value, double step) => (value / step).floor() * step;

// Weight for [reps] reps, based on the last time the user did this exercise.
({double? weight, String note}) plannedWeight(Exercise? last, String name, int reps) {
  if (last == null) {
    return (weight: null, note: 'New exercise: start light and find your weight.');
  }
  final lastReps = int.tryParse(last.reps) ?? 0;
  if (last.weightKg <= 0 || lastReps <= 0) {
    return (weight: 0.0, note: 'Bodyweight. Last time: ${last.sets} × ${last.reps}.');
  }
  final step = weightStepFor(name);
  final oneRepMax = estimatedOneRepMax(last.weightKg, lastReps);
  var weight = _roundDown(oneRepMax / (1 + reps / 30), step);
  // Did at least these reps last time: time for a little more weight.
  if (lastReps >= reps) weight = math.max(weight, last.weightKg + step);
  weight = math.max(weight, step);
  return (
    weight: weight,
    note: 'Last time: ${last.reps} × ${formatKg(last.weightKg)} kg',
  );
}

PlannedExercise _plan(String name, bool main, TrainingGoal goal, List<Workout> history) {
  final (sets, reps, rest) = setScheme(goal, main);
  final w = plannedWeight(lastExerciseFor(history, name), name, reps);
  return PlannedExercise(
    name: name,
    main: main,
    sets: sets,
    reps: reps,
    weight: w.weight,
    restSeconds: rest,
    note: w.note,
  );
}

List<String> _pick(List<String> pool, int count, int seed) {
  final options = List.of(pool);
  // seed 0 keeps the default order, "Regenerate" shuffles.
  if (seed > 0) options.shuffle(math.Random(seed));
  return options.take(count).toList();
}

WorkoutPlan generatePlan({
  required WorkoutFocus focus,
  required int minutes,
  required TrainingGoal goal,
  required Iterable<Workout> history,
  int seed = 0,
}) {
  final count = exerciseCount(minutes, goal);
  final mainCount = math.min(count <= 3 ? 1 : (count <= 5 ? 2 : 3), focus.mainLifts.length);
  final names = [
    ..._pick(focus.mainLifts, mainCount, seed),
    ..._pick(focus.accessories, count - mainCount, seed),
  ];
  final list = history.toList();
  return WorkoutPlan(
    focus: focus,
    goal: goal,
    minutes: minutes,
    exercises: [
      for (var i = 0; i < names.length; i++) _plan(names[i], i < mainCount, goal, list),
    ],
  );
}

// Replaces one exercise with the next unused one of the same kind.
WorkoutPlan swapExercise(WorkoutPlan plan, int index, Iterable<Workout> history) {
  final current = plan.exercises[index];
  final pool = current.main ? plan.focus.mainLifts : plan.focus.accessories;
  final used = plan.exercises.map((e) => e.name).toSet();
  final start = pool.indexOf(current.name);
  for (var i = 1; i <= pool.length; i++) {
    final candidate = pool[(start + i) % pool.length];
    if (used.contains(candidate)) continue;
    final list = List.of(plan.exercises);
    list[index] = _plan(candidate, current.main, plan.goal, history.toList());
    return plan.withExercises(list);
  }
  return plan;
}

// Question for the AI coach. The server adds the user's history to it.
String explainPrompt(WorkoutPlan plan) {
  final lines = plan.exercises.map((e) {
    final weight = e.weight == null
        ? 'no history yet'
        : (e.weight == 0 ? 'bodyweight' : '${formatKg(e.weight!)} kg');
    return '- ${e.name}: ${e.sets} x ${e.reps}, $weight';
  }).join('\n');
  return 'The Smart Workout feature made this ${plan.minutes}-minute ${plan.focus.name} plan '
      'for me. My goal is ${goalLabel(plan.goal).toLowerCase()}.\n$lines\n\n'
      'In 3 or 4 short bullet points, explain why this plan fits me today: my muscle recovery, '
      'the weights compared to my last workouts, and the sets and reps for my goal. '
      'End with one practical tip.';
}

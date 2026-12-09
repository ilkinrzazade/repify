import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/data/workout_store.dart';
import 'package:my_app/screens/active_workout_screen.dart';

void main() {
  final saved = Workout(
    id: '42',
    name: 'Chest Day',
    date: DateTime.now().subtract(const Duration(days: 2)),
    duration: const Duration(minutes: 50),
    exercises: const [
      Exercise(name: 'Bench Press', sets: '4', reps: '8', weight: '80'),
      Exercise(name: 'Chest Fly', sets: '3', reps: '12', weight: '20'),
    ],
  );

  testWidgets('Edit opens the saved workout in the form', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ActiveWorkoutScreen(editWorkout: saved)));
    await tester.pumpAndSettle();

    expect(find.text('Edit workout'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('EDIT WORKOUT'), findsOneWidget);
    // The name and the duration of the saved workout are filled in.
    expect(find.text('Chest Day'), findsWidgets);
    expect(find.text('50'), findsOneWidget);
  });

  testWidgets('Tapping an exercise moves it to the editor', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ActiveWorkoutScreen(editWorkout: saved)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Chest Fly'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Chest Fly'));
    await tester.pumpAndSettle();

    // Now it is in the editor with its old values, ready to change.
    expect(find.text('Add to workout'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });
}

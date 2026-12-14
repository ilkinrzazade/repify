import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/data/workout_store.dart';
import 'package:my_app/screens/health_screen.dart';
import 'package:my_app/screens/history_screen.dart';
import 'package:my_app/screens/profile_screen.dart';
import 'package:my_app/screens/progress_screen.dart';
import 'package:my_app/screens/settings_screen.dart';
import 'package:my_app/screens/train_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Screens shown with six weeks of sample workouts (no server needed).
Future<void> show(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'workouts_cache_v2': encodeWorkouts(sampleWorkouts()),
    });
    await WorkoutStore.instance.loadCache();
  });

  testWidgets('Progress: overview, achievements, records and chart types', (tester) async {
    await show(tester, const Scaffold(body: ProgressScreen()));
    expect(find.text('This week overview'), findsOneWidget);
    expect(find.text('Achievements'), findsOneWidget);
    expect(find.text('Personal records'), findsOneWidget);

    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('Monthly overview'), findsOneWidget);

    await tester.tap(find.text('Bar'));
    await tester.pumpAndSettle();
    expect(find.text('Strength progress'), findsOneWidget);
  });

  testWidgets('History opens a workout with edit and delete', (tester) async {
    await show(tester, const Scaffold(body: HistoryScreen()));
    expect(find.text('18 workouts · swipe left to delete'), findsOneWidget);

    await tester.tap(find.text('Pull Day').first);
    await tester.pumpAndSettle();
    expect(find.text('Edit workout'), findsOneWidget);
    expect(find.text('Deadlift'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsOneWidget);
  });

  testWidgets('Train shows every way to start', (tester) async {
    await show(tester, Scaffold(body: TrainScreen(onOpenHistory: () {})));
    expect(find.text('Smart workout'), findsOneWidget);
    expect(find.text('Quick start'), findsOneWidget);
    expect(find.text('Push Day'), findsOneWidget);

    await tester.tap(find.text('Smart workout'));
    await tester.pumpAndSettle();
    expect(find.text('What do you want to train?'), findsOneWidget);
  });

  testWidgets('Profile shows totals', (tester) async {
    await show(tester, const ProfileScreen());
    expect(find.text('Athlete'), findsOneWidget);
    expect(find.byTooltip('Edit name'), findsOneWidget);
    expect(find.text('18'), findsWidgets);
    expect(find.text('Body measurements & photos'), findsOneWidget);
  });

  testWidgets('Settings lets the user change the server address', (tester) async {
    await show(tester, const SettingsScreen());
    expect(find.text('Account'), findsOneWidget);

    await tester.tap(find.text('Server address'));
    await tester.pumpAndSettle();
    expect(find.text('Server URL'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Server URL'), findsNothing);
  });

  testWidgets('Health Connect screen explains what is used', (tester) async {
    await show(tester, const HealthScreen());
    expect(find.text('Health Connect'), findsOneWidget);
    expect(find.text('What Repify uses'), findsOneWidget);
    expect(find.text('Heart rate'), findsOneWidget);
  });
}

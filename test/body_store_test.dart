import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/data/body_store.dart';
import 'package:my_app/screens/body_progress_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final list = [
    BodyMeasurement(id: '2', date: DateTime(2026, 12, 1), values: {'armCm': 40, 'weightKg': 78}),
    BodyMeasurement(id: '1', date: DateTime(2026, 10, 1), values: {'armCm': 38.5, 'weightKg': 80}),
    BodyMeasurement(id: '3', date: DateTime(2026, 11, 1), values: {'waistCm': 84}),
  ];

  test('JSON matches the server format', () {
    final m = BodyMeasurement(date: DateTime(2026, 12, 9), values: {'armCm': 40});
    final json = m.toJson();
    expect(json['date'], '2026-12-09');
    expect(json['armCm'], 40);
    expect(json.containsKey('waistCm'), isTrue);
    expect(json['waistCm'], isNull);
    expect(m.isSynced, isFalse);

    final fromServer = BodyMeasurement.fromJson({
      'id': 7,
      'date': '2026-12-09',
      'armCm': 40,
      'waistCm': null,
    });
    expect(fromServer.id, '7');
    expect(fromServer.isSynced, isTrue);
    expect(fromServer.values, {'armCm': 40.0});
  });

  test('series are sorted by date', () {
    final arm = seriesFor(list, 'armCm');
    expect(arm.map((p) => p.$2), [38.5, 40]);
    expect(seriesFor(list, 'waistCm').length, 1);
    expect(seriesFor(list, 'calfCm'), isEmpty);
  });

  test('latest value and change since the start', () {
    expect(latestValue(list, 'armCm'), 40);
    expect(changeFor(list, 'armCm'), 1.5);
    expect(changeFor(list, 'weightKg'), -2);
    expect(changeFor(list, 'waistCm'), isNull);
    expect(latestValue(list, 'calfCm'), isNull);
  });

  test('unrealistic values are rejected', () {
    expect(validateBodyValue(bodyField('armCm'), 40), isNull);
    expect(validateBodyValue(bodyField('armCm'), 400), isNotNull);
    expect(validateBodyValue(bodyField('weightKg'), 5), isNotNull);
  });

  test('photo keeps its path and date', () {
    final photo = ProgressPhoto(path: '/photos/a.jpg', date: DateTime(2026, 10, 1));
    final copy = ProgressPhoto.fromJson(photo.toJson());
    expect(copy.path, '/photos/a.jpg');
    expect(copy.date, DateTime(2026, 10, 1));
  });

  testWidgets('Body progress shows the empty state', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: BodyProgressScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Body progress'), findsOneWidget);
    expect(find.text('Add first measurement'), findsOneWidget);
    expect(find.text('Measure'), findsOneWidget);
  });
}

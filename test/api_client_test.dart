import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_app/data/nutrition.dart';
import 'package:my_app/data/workout_store.dart';
import 'package:my_app/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The API client talks to a fake server here (MockClient), so we can check
// the requests it sends and how it reads the answers.
void main() {
  final api = ApiClient.instance;
  final sent = <http.Request>[];

  void fakeServer(http.Response Function(http.Request request) answer) {
    sent.clear();
    api.client = MockClient((request) async {
      sent.add(request);
      return answer(request);
    });
  }

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api.baseUrl = 'http://test';
    api.token = null;
    api.email = null;
  });

  test('login saves the token and sends it with the next requests', () async {
    fakeServer((r) => r.url.path == '/api/auth/login/'
        ? json({'token': 'abc', 'email': 'ilkin@example.com'})
        : json([]));

    await api.login('ilkin@example.com', 'secret123');
    expect(api.token, 'abc');
    expect(jsonDecode(sent.first.body), {'email': 'ilkin@example.com', 'password': 'secret123'});

    await api.fetchWorkouts();
    expect(sent.last.headers['Authorization'], 'Token abc');
  });

  test('server validation errors become readable messages', () async {
    fakeServer((_) => json({'email': ['An account with this email already exists.']}, 400));
    await expectLater(
      api.register('ilkin@example.com', 'secret123'),
      throwsA(isA<ApiException>()
          .having((e) => e.message, 'message', 'An account with this email already exists.')
          .having((e) => e.statusCode, 'statusCode', 400)),
    );
  });

  test('an expired token asks to log in again', () async {
    fakeServer((_) => json({'detail': 'Invalid token.'}, 401));
    await expectLater(
      api.fetchWorkouts(),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('log in again'))),
    );
  });

  test('no connection gives a clear message', () async {
    api.client = MockClient((_) async => throw http.ClientException('offline'));
    await expectLater(
      api.fetchWorkouts(),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('Cannot reach'))),
    );
    expect(await api.ping(), isFalse);
  });

  test('workouts are read from JSON', () async {
    fakeServer((_) => json([
          {
            'id': 7,
            'name': 'Chest Day',
            'date': '2026-12-09T18:00:00Z',
            'durationSeconds': 2700,
            'exercises': [
              {'name': 'Bench Press', 'sets': 4, 'reps': 8, 'weight': 82.5},
            ],
          },
        ]));
    final workouts = await api.fetchWorkouts();
    expect(workouts.single.id, '7');
    expect(workouts.single.isSynced, isTrue);
    expect(workouts.single.duration, const Duration(minutes: 45));
    expect(workouts.single.exercises.single.weight, '82.5');
  });

  test('editing a workout sends PUT to its address', () async {
    fakeServer((r) => json(jsonDecode(r.body) as Map<String, dynamic>));
    final workout = Workout(
      id: '7',
      name: 'Heavy Chest Day',
      date: DateTime.utc(2026, 12, 9, 18),
      exercises: const [Exercise(name: 'Bench Press', sets: '5', reps: '5', weight: '90')],
    );
    final saved = await api.updateWorkout(workout);
    expect(sent.single.method, 'PUT');
    expect(sent.single.url.path, '/api/workouts/7/');
    expect(saved.name, 'Heavy Chest Day');
  });

  test('a missing nutrition profile is null, not an error', () async {
    fakeServer((_) => json({'detail': 'No profile yet.'}, 404));
    expect(await api.fetchProfile(), isNull);
  });

  test('meals are sent in UTC and the server id is kept', () async {
    fakeServer((r) => json({...jsonDecode(r.body) as Map<String, dynamic>, 'id': 3}, 201));
    final meal = Meal(name: 'Pasta', eatenAt: DateTime.utc(2026, 12, 9, 13), kcal: 700);
    final saved = await api.createMeal(meal);
    expect(jsonDecode(sent.single.body)['eatenAt'], '2026-12-09T13:00:00.000Z');
    expect(saved.id, '3');
    expect(saved.isSynced, isTrue);
  });

  test('coach chat sends the history and health data', () async {
    fakeServer((_) => json({'reply': 'Train legs today.'}));
    final reply = await api.coachChat(
      [
        {'role': 'user', 'text': 'What should I train?'},
      ],
      health: {'steps': 5200},
    );
    final body = jsonDecode(sent.single.body);
    expect(reply, 'Train legs today.');
    expect(body['messages'][0]['text'], 'What should I train?');
    expect(body['health'], {'steps': 5200});
  });

  test('food photo is uploaded and the estimate is read', () async {
    fakeServer((r) => json({
          'name': 'Chicken and rice',
          'items': [
            {'name': 'Chicken', 'grams': 150, 'kcal': 250},
          ],
          'kcal': 510,
          'protein': 50,
          'carbs': 56,
          'fat': 7,
          'confidence': 0.8,
          'note': '',
        }));
    final estimate = await api.recognizeFood([1, 2, 3]);
    expect(sent.single.url.path, '/api/nutrition/recognize/');
    expect(sent.single.headers['content-type'], startsWith('multipart/form-data'));
    expect(estimate.kcal, 510);
    expect(estimate.items.single.name, 'Chicken');
  });

  test('greeting name comes from the email', () {
    expect(nameFromEmail('ali.mammadov99@gmail.com'), 'Ali');
    expect(nameFromEmail('KAMIL@mail.com'), 'Kamil');
    expect(nameFromEmail('123@mail.com'), 'Athlete');
    expect(nameFromEmail(null), 'Athlete');
  });
}

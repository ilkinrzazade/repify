# Repify

Repify is a gym tracker for Android, built with Flutter and a Django REST backend.
It logs workouts, shows progress, plans the next workout and has two AI features
(equipment scanner and a coach chat) that use Google Gemini through the server.

Made for the Mobile Application Development course (T120M159) at KTU.

## Features

**Training**
- Live workout with a timer, or log a past workout (date and duration)
- Smart workout: pick a focus (Push, Pull, Legs, Upper, Full body), your time and goal,
  and get a plan with sets, reps and weights based on your history
- Weight suggestions (progressive overload) and muscle recovery (48 hour rule)
- Edit and delete saved workouts
- Exercise library with pictures, steps and video tutorials

**Progress**
- Week and month overview charts, personal records, strength chart (line or bar)
- Achievements and week streak
- Body measurements (weight, arm, waist...) with a chart
- Progress photos with a before / after slider (photos never leave the phone)

**Nutrition**
- Daily calorie and protein targets (Mifflin-St Jeor formula, based on your goal)
- Meal log with quick add
- AI calorie estimate from a photo of the meal (the user checks the numbers before saving)

**AI and health**
- Equipment scanner: take a photo of a machine, get the exercises you can do on it
- AI coach chat that knows your workouts, records, body measurements and meals
- Google Health Connect: steps, heart rate and active calories; finished workouts are saved there

**Technical**
- Email or Google sign-in (token auth), every user only sees their own data
- Offline first: everything is saved on the phone and synced when the server is reachable
- 103 Flutter tests and 61 backend tests

## Architecture

```
Flutter app  --- HTTPS + JSON, token auth --->  Django REST Framework  --->  PostgreSQL / SQLite
(screens, stores,                                (API, admin panel)     --->  Google Gemini (AI)
 local cache, Health Connect)
```

The Gemini API key is only on the server. The app never sees it.

## Project structure

```
lib/
  main.dart
  screens/    all screens
  widgets/    reusable cards and sheets
  services/   API client, Health Connect
  data/       stores and models (workouts, body, nutrition, coach chat)
  logic/      plain Dart logic: stats, coach rules, workout planner, achievements
  theme/      colors and theme
test/         Flutter unit and widget tests
backend/      Django project (config/ and the workouts app)
render.yaml   deploy settings for Render
```

## Run it locally

You need the Flutter SDK, Android Studio with an emulator, and Python 3.10 or newer.

**1. Backend**

```bash
cd backend
python -m venv venv
venv\Scripts\activate            # macOS / Linux: source venv/bin/activate
pip install -r requirements.txt
python manage.py migrate
python manage.py seed_demo       # demo user, sample data and an admin account
python manage.py runserver
```

For the AI features put a Gemini API key in `backend/ai_key.txt` (this file is in
`.gitignore`) or set the `GEMINI_API_KEY` environment variable.

**2. App** (in a second terminal, with the emulator running)

```bash
flutter pub get
flutter run
```

The emulator reaches the laptop at `http://10.0.2.2:8000`, which is the default.
Log in with `demo@repify.app` / `demo1234`.

Local admin panel: http://127.0.0.1:8000/admin/ with `admin` / `admin12345`.

## Tests

```bash
flutter test                        # app
cd backend && python manage.py test # API
```

The AI is replaced by a fake in the tests, so they run without internet.

## Build the APK

```bash
flutter build apk --release --dart-define=API_URL=https://<your-server>.onrender.com --dart-define=GOOGLE_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
```

`GOOGLE_CLIENT_ID` is optional: without it the "Continue with Google" button is hidden.
Google sign-in needs two OAuth clients in Google Cloud: a Web client (its ID goes here and
in the server's `GOOGLE_CLIENT_IDS`) and an Android client with package `com.example.my_app`
and the SHA-1 of the key that signs the APK.

The APK is at `build/app/outputs/flutter-apk/app-release.apk`.
Without `API_URL` the app uses the emulator address. The server address can also be
changed in the app (Settings, or the server icon on the login screen).

## Deploy the server (Render, free)

1. Push the repo to GitHub.
2. On render.com: New > Blueprint, choose the repo. Render reads `render.yaml` and creates
   the web service and a PostgreSQL database.
3. Fill in `GEMINI_API_KEY`, `DJANGO_ADMIN_PASSWORD` and `GOOGLE_CLIENT_IDS` (the Web OAuth client ID, for Google sign-in) when Render asks for them.

Every deploy runs the migrations and refreshes the demo account. A free server sleeps
after 15 minutes without requests and needs about a minute to wake up.

## API

All endpoints except health, register, login and Google login need `Authorization: Token <token>`.

| Method | URL | What it does |
|---|---|---|
| GET | `/api/health/` | Server check |
| GET | `/` and `/privacy/` | Public homepage and privacy policy (needed for Google sign-in) |
| POST | `/api/auth/register/` | Create an account, returns a token |
| POST | `/api/auth/login/` | Log in, returns a token |
| GET, PUT | `/api/auth/me/` | Read or change the user's name |
| POST | `/api/auth/google/` | Sign in with a Google ID token (account is created on first login) |
| POST | `/api/auth/logout/` | Delete the token |
| GET, POST | `/api/workouts/` | My workouts / save a workout with its exercises |
| GET, PUT, DELETE | `/api/workouts/<id>/` | One workout: read, change, delete |
| GET | `/api/stats/` | Totals and personal records |
| GET, POST | `/api/measurements/` | Body measurements |
| DELETE | `/api/measurements/<id>/` | Delete a measurement |
| GET, PUT | `/api/profile/` | Nutrition profile (height, age, goal...) |
| GET, POST | `/api/meals/` | Meals (`?since=YYYY-MM-DD`) |
| DELETE | `/api/meals/<id>/` | Delete a meal |
| POST | `/api/equipment/recognize/` | Photo of a machine > equipment and exercises (AI) |
| POST | `/api/nutrition/recognize/` | Photo of a meal > calories and macros (AI) |
| POST | `/api/coach/chat/` | AI coach answer based on my data |

## Status

- Iteration 1, UI: done
- Iteration 2, backend and framework: done
- Iteration 3, finished app: smart workout, nutrition, body progress, editing,
  online server and APK

## License

MIT, see `LICENSE`.

## Author

Ilkin Rzazade, KTU

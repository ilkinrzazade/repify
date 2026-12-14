from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import SimpleTestCase
from rest_framework import status
from rest_framework.authtoken.models import Token
from rest_framework.test import APITestCase

from .ai import AiError, AiNotConfigured, chat_contents, parse_ai_answer, parse_food_answer
from .coach import build_coach_context
from .google_auth import GoogleAuthError, check_token_info
from .models import BodyMeasurement, Meal, NutritionProfile, Workout

User = get_user_model()

SAMPLE_WORKOUT = {
    "name": "Chest Day",
    "date": "2026-11-25T18:00:00Z",
    "durationSeconds": 2700,
    "exercises": [
        {"name": "Bench Press", "sets": "4", "reps": "8", "weight": "82.5"},
        {"name": "Chest Fly", "sets": 3, "reps": 12, "weight": 20},
    ],
}


class AuthTests(APITestCase):
    def test_register_returns_token(self):
        response = self.client.post(
            "/api/auth/register/",
            {"email": "Ilkin@Example.com", "password": "secret123"},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertIn("token", response.data)
        self.assertEqual(response.data["email"], "ilkin@example.com")

    def test_register_duplicate_email_fails(self):
        User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        response = self.client.post(
            "/api/auth/register/",
            {"email": "ilkin@example.com", "password": "secret123"},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_register_short_password_fails(self):
        response = self.client.post(
            "/api/auth/register/",
            {"email": "a@example.com", "password": "123"},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_login_with_correct_password(self):
        User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        response = self.client.post(
            "/api/auth/login/",
            {"email": "ilkin@example.com", "password": "secret123"},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertIn("token", response.data)

    def test_login_with_wrong_password_fails(self):
        User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        response = self.client.post(
            "/api/auth/login/",
            {"email": "ilkin@example.com", "password": "wrong"},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_health_is_public(self):
        response = self.client.get("/api/health/")
        self.assertEqual(response.status_code, status.HTTP_200_OK)


GOOGLE_INFO = {
    "aud": "web-client.apps.googleusercontent.com",
    "iss": "https://accounts.google.com",
    "email": "Ali@Gmail.com",
    "email_verified": "true",
}


class GoogleTokenCheckTests(SimpleTestCase):
    ids = {"web-client.apps.googleusercontent.com"}

    def test_good_token_gives_lowercase_email(self):
        self.assertEqual(check_token_info(GOOGLE_INFO, self.ids), ("ali@gmail.com", ""))
        named = {**GOOGLE_INFO, "given_name": "Ali"}
        self.assertEqual(check_token_info(named, self.ids), ("ali@gmail.com", "Ali"))

    def test_token_for_another_app_is_refused(self):
        with self.assertRaises(GoogleAuthError):
            check_token_info({**GOOGLE_INFO, "aud": "other-app"}, self.ids)

    def test_unverified_email_is_refused(self):
        with self.assertRaises(GoogleAuthError):
            check_token_info({**GOOGLE_INFO, "email_verified": "false"}, self.ids)

    def test_server_without_client_ids_is_refused(self):
        with self.assertRaises(GoogleAuthError):
            check_token_info(GOOGLE_INFO, set())


class GoogleLoginTests(APITestCase):
    url = "/api/auth/google/"

    @patch("workouts.views.verify_google_token", return_value=("ali@gmail.com", "Ali"))
    def test_first_google_login_creates_account(self, _):
        response = self.client.post(self.url, {"idToken": "abc"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["email"], "ali@gmail.com")
        self.assertEqual(response.data["name"], "Ali")
        user = User.objects.get(username="ali@gmail.com")
        self.assertFalse(user.has_usable_password())

    @patch("workouts.views.verify_google_token", return_value=("tester@repify.app", ""))
    def test_existing_email_logs_into_same_account(self, _):
        user = User.objects.create_user("tester@repify.app", "tester@repify.app", "secret123")
        response = self.client.post(self.url, {"idToken": "abc"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["token"], Token.objects.get(user=user).key)
        self.assertEqual(User.objects.count(), 1)

    @patch("workouts.views.verify_google_token", side_effect=GoogleAuthError("This sign-in was made for another app."))
    def test_bad_token_is_refused(self, _):
        response = self.client.post(self.url, {"idToken": "abc"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("another app", response.data["detail"])

    def test_missing_token(self):
        response = self.client.post(self.url, {}, format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)


class WorkoutApiTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        self.other = User.objects.create_user("other@example.com", "other@example.com", "secret123")
        token = Token.objects.create(user=self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")

    def test_workouts_require_login(self):
        self.client.credentials()
        response = self.client.get("/api/workouts/")
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_create_and_list_workout(self):
        response = self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["durationSeconds"], 2700)
        self.assertEqual(len(response.data["exercises"]), 2)
        self.assertEqual(response.data["exercises"][0]["name"], "Bench Press")
        self.assertEqual(response.data["exercises"][0]["weight"], 82.5)

        response = self.client.get("/api/workouts/")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(len(response.data), 1)
        self.assertEqual(Workout.objects.get().user, self.user)

    def test_workout_needs_at_least_one_exercise(self):
        data = dict(SAMPLE_WORKOUT, exercises=[])
        response = self.client.post("/api/workouts/", data, format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_update_workout(self):
        workout_id = self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json").data["id"]
        changed = dict(
            SAMPLE_WORKOUT,
            name="Heavy Chest Day",
            exercises=[{"name": "Bench Press", "sets": 5, "reps": 5, "weight": 90}],
        )
        response = self.client.put(f"/api/workouts/{workout_id}/", changed, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["name"], "Heavy Chest Day")
        self.assertEqual(len(response.data["exercises"]), 1)
        self.assertEqual(response.data["exercises"][0]["weight"], 90)
        self.assertEqual(Workout.objects.get().exercises.count(), 1)

    def test_update_needs_an_exercise(self):
        workout_id = self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json").data["id"]
        response = self.client.put(
            f"/api/workouts/{workout_id}/", dict(SAMPLE_WORKOUT, exercises=[]), format="json"
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(Workout.objects.get().exercises.count(), 2)

    def test_cannot_update_other_users_workout(self):
        theirs = Workout.objects.create(user=self.other, name="Not mine", date="2026-11-20T18:00:00Z")
        response = self.client.put(f"/api/workouts/{theirs.id}/", SAMPLE_WORKOUT, format="json")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        theirs.refresh_from_db()
        self.assertEqual(theirs.name, "Not mine")

    def test_user_sees_only_own_workouts(self):
        Workout.objects.create(user=self.other, name="Not mine", date="2026-11-20T18:00:00Z")
        self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json")
        response = self.client.get("/api/workouts/")
        self.assertEqual([w["name"] for w in response.data], ["Chest Day"])

    def test_delete_own_workout(self):
        workout_id = self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json").data["id"]
        response = self.client.delete(f"/api/workouts/{workout_id}/")
        self.assertEqual(response.status_code, status.HTTP_204_NO_CONTENT)
        self.assertFalse(Workout.objects.filter(id=workout_id).exists())

    def test_cannot_delete_other_users_workout(self):
        other_workout = Workout.objects.create(
            user=self.other, name="Not mine", date="2026-11-20T18:00:00Z"
        )
        response = self.client.delete(f"/api/workouts/{other_workout.id}/")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        self.assertTrue(Workout.objects.filter(id=other_workout.id).exists())

    def test_stats(self):
        self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json")
        response = self.client.get("/api/stats/")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["workouts"], 1)
        self.assertEqual(response.data["exercises"], 2)
        # 4*8*82.5 + 3*12*20 = 2640 + 720
        self.assertEqual(response.data["totalVolume"], 3360)
        self.assertEqual(response.data["personalRecords"]["Bench Press"], 82.5)

    def test_logout_deletes_token(self):
        response = self.client.post("/api/auth/logout/")
        self.assertEqual(response.status_code, status.HTTP_204_NO_CONTENT)
        self.assertFalse(Token.objects.filter(user=self.user).exists())


class EquipmentRecognitionTests(APITestCase):
    """The AI service is replaced by a fake, so these tests need no internet."""

    def setUp(self):
        self.user = User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        token = Token.objects.create(user=self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")

    def _photo(self):
        return SimpleUploadedFile("machine.jpg", b"fake-image-bytes", content_type="image/jpeg")

    @patch("workouts.views.recognize_equipment")
    def test_recognize_returns_exercises(self, fake_ai):
        fake_ai.return_value = {
            "equipment": "Cable Machine",
            "confidence": 0.93,
            "muscles": ["Chest", "Arms"],
            "exercises": ["Cable Crossover", "Triceps Pushdown"],
            "tip": "Keep your elbows slightly bent.",
        }
        response = self.client.post(
            "/api/equipment/recognize/", {"image": self._photo()}, format="multipart"
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["equipment"], "Cable Machine")
        fake_ai.assert_called_once()

    def test_recognize_needs_a_photo(self):
        response = self.client.post("/api/equipment/recognize/", {}, format="multipart")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    @patch("workouts.views.recognize_equipment", side_effect=AiNotConfigured("not configured"))
    def test_recognize_without_api_key(self, fake_ai):
        response = self.client.post(
            "/api/equipment/recognize/", {"image": self._photo()}, format="multipart"
        )
        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)

    def test_recognize_requires_login(self):
        self.client.credentials()
        response = self.client.post(
            "/api/equipment/recognize/", {"image": self._photo()}, format="multipart"
        )
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)


class AiAnswerParsingTests(SimpleTestCase):
    def test_parses_and_cleans_the_answer(self):
        result = parse_ai_answer(
            '```json\n{"equipment": "Dumbbells", "confidence": 1.7, '
            '"muscles": ["Arms"], "exercises": ["Biceps Curl", "Hammer Curl"], "tip": "Go slow."}\n```'
        )
        self.assertEqual(result["equipment"], "Dumbbells")
        self.assertEqual(result["confidence"], 1.0)
        self.assertEqual(result["exercises"], ["Biceps Curl", "Hammer Curl"])

    def test_invalid_answer_raises(self):
        with self.assertRaises(AiError):
            parse_ai_answer("this is not json")


class CoachChatTests(APITestCase):
    """The AI is replaced by a fake: we check what the server sends to it."""

    def setUp(self):
        self.user = User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        token = Token.objects.create(user=self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")

    def _chat(self, messages, **extra):
        return self.client.post("/api/coach/chat/", {"messages": messages, **extra}, format="json")

    @patch("workouts.views.coach_reply", return_value="Train legs today.")
    def test_chat_uses_my_workouts(self, fake_ai):
        self.client.post("/api/workouts/", SAMPLE_WORKOUT, format="json")
        response = self._chat([{"role": "user", "text": "What should I train today?"}])
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["reply"], "Train legs today.")
        messages, context = fake_ai.call_args.args
        self.assertEqual(messages[-1]["text"], "What should I train today?")
        self.assertIn("Chest Day", context)
        self.assertIn("Bench Press 4x8 @ 82.5 kg", context)

    @patch("workouts.views.coach_reply", return_value="Nice walk!")
    def test_health_data_is_added_to_context(self, fake_ai):
        response = self._chat(
            [{"role": "user", "text": "How active was I?"}],
            health={"steps": 6400, "heartRateAvg": 71.6},
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        context = fake_ai.call_args.args[1]
        self.assertIn("steps: 6400", context)
        self.assertIn("average heart rate today (bpm): 72", context)

    def test_chat_requires_login(self):
        self.client.credentials()
        response = self._chat([{"role": "user", "text": "Hi"}])
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_chat_needs_a_message(self):
        response = self._chat([])
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_last_message_must_be_from_user(self):
        response = self._chat([{"role": "assistant", "text": "Hello!"}])
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    @patch("workouts.views.coach_reply", side_effect=AiNotConfigured("not configured"))
    def test_chat_without_api_key(self, fake_ai):
        response = self._chat([{"role": "user", "text": "Hi"}])
        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)

    def test_context_for_new_user(self):
        context = build_coach_context(self.user)
        self.assertIn("has not logged any workouts", context)


class ChatContentsTests(SimpleTestCase):
    def test_roles_are_converted_and_merged(self):
        contents = chat_contents([
            {"role": "assistant", "text": "Hi! I am your coach."},
            {"role": "user", "text": "Hello"},
            {"role": "user", "text": "What should I train?"},
            {"role": "assistant", "text": "Legs."},
        ])
        # The greeting is dropped: Gemini expects the user to speak first.
        self.assertEqual([c["role"] for c in contents], ["user", "model"])
        self.assertEqual(contents[0]["parts"][0]["text"], "Hello\nWhat should I train?")


class BodyMeasurementTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        self.other = User.objects.create_user("other@example.com", "other@example.com", "secret123")
        token = Token.objects.create(user=self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")

    def test_add_and_list(self):
        response = self.client.post(
            "/api/measurements/",
            {"date": "2026-12-01", "weightKg": 78.5, "armCm": 40},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["armCm"], 40)
        self.assertIsNone(response.data["waistCm"])

        response = self.client.get("/api/measurements/")
        self.assertEqual(len(response.data), 1)
        self.assertEqual(BodyMeasurement.objects.get().user, self.user)

    def test_needs_at_least_one_value(self):
        response = self.client.post("/api/measurements/", {"date": "2026-12-01"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_unrealistic_value_is_rejected(self):
        response = self.client.post(
            "/api/measurements/", {"date": "2026-12-01", "weightKg": 1000}, format="json"
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_only_my_measurements(self):
        theirs = BodyMeasurement.objects.create(user=self.other, date="2026-12-01", arm_cm=35)
        self.assertEqual(len(self.client.get("/api/measurements/").data), 0)
        response = self.client.delete(f"/api/measurements/{theirs.id}/")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        self.assertTrue(BodyMeasurement.objects.filter(id=theirs.id).exists())

    def test_coach_sees_body_progress(self):
        BodyMeasurement.objects.create(user=self.user, date="2026-10-01", arm_cm=38.5, weight_kg=80)
        BodyMeasurement.objects.create(user=self.user, date="2026-12-01", arm_cm=40)
        context = build_coach_context(self.user)
        self.assertIn("arm 40 cm (+1.5 cm since 01 Oct 2026)", context)
        self.assertIn("weight 80 kg", context)


PROFILE = {"heightCm": 180, "birthYear": 1999, "sex": "male", "activity": "medium", "goal": "gain"}
MEAL = {"name": "Chicken and rice", "eatenAt": "2026-12-09T13:00:00Z", "kcal": 650,
        "protein": 48, "carbs": 70, "fat": 16}


class NutritionTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user("ilkin@example.com", "ilkin@example.com", "secret123")
        self.other = User.objects.create_user("other@example.com", "other@example.com", "secret123")
        token = Token.objects.create(user=self.user)
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")

    def test_profile_is_created_and_updated(self):
        self.assertEqual(self.client.get("/api/profile/").status_code, status.HTTP_404_NOT_FOUND)
        response = self.client.put("/api/profile/", PROFILE, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        response = self.client.put("/api/profile/", dict(PROFILE, goal="lose"), format="json")
        self.assertEqual(response.data["goal"], "lose")
        self.assertEqual(NutritionProfile.objects.count(), 1)
        self.assertEqual(self.client.get("/api/profile/").data["heightCm"], 180)

    def test_profile_validation(self):
        response = self.client.put("/api/profile/", dict(PROFILE, heightCm=20), format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        response = self.client.put("/api/profile/", dict(PROFILE, birthYear=2025), format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_add_and_list_meals(self):
        response = self.client.post("/api/meals/", MEAL, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["kcal"], 650)
        self.assertFalse(response.data["fromAi"])
        Meal.objects.create(user=self.other, eaten_at="2026-12-09T09:00:00Z", name="Theirs", kcal=100)
        response = self.client.get("/api/meals/")
        self.assertEqual([m["name"] for m in response.data], ["Chicken and rice"])

    def test_since_filter(self):
        self.client.post("/api/meals/", MEAL, format="json")
        self.client.post("/api/meals/", dict(MEAL, eatenAt="2026-11-01T13:00:00Z"), format="json")
        response = self.client.get("/api/meals/?since=2026-12-01")
        self.assertEqual(len(response.data), 1)

    def test_meal_validation(self):
        response = self.client.post("/api/meals/", dict(MEAL, kcal=-5), format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_cannot_delete_other_users_meal(self):
        theirs = Meal.objects.create(user=self.other, eaten_at="2026-12-09T09:00:00Z", name="X", kcal=1)
        response = self.client.delete(f"/api/meals/{theirs.id}/")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)

    @patch("workouts.views.recognize_food")
    def test_food_photo_returns_estimate(self, fake_ai):
        fake_ai.return_value = {"name": "Pasta", "items": [], "kcal": 700, "protein": 25,
                                "carbs": 90, "fat": 20, "confidence": 0.8, "note": ""}
        photo = SimpleUploadedFile("food.jpg", b"fake-image-bytes", content_type="image/jpeg")
        response = self.client.post("/api/nutrition/recognize/", {"image": photo}, format="multipart")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["kcal"], 700)
        self.assertEqual(Meal.objects.count(), 0)  # nothing is saved before the user checks it

    def test_food_photo_needs_an_image(self):
        response = self.client.post("/api/nutrition/recognize/", {}, format="multipart")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_coach_sees_todays_meals(self):
        self.client.put("/api/profile/", PROFILE, format="json")
        self.client.post("/api/meals/", dict(MEAL, eatenAt="2026-12-09T13:00:00Z"), format="json")
        from datetime import datetime, timezone as dt_timezone
        context = build_coach_context(self.user, now=datetime(2026, 12, 9, 18, tzinfo=dt_timezone.utc))
        self.assertIn("goal: build muscle", context)
        self.assertIn("Eaten today: 1 meals, 650 kcal, protein 48 g", context)


class FoodParsingTests(SimpleTestCase):
    def test_totals_are_added_up(self):
        result = parse_food_answer(
            '{"name": "Chicken and rice", "confidence": 0.8, "items": ['
            '{"name": "Chicken", "grams": 150, "kcal": 250, "protein": 45, "carbs": 0, "fat": 6},'
            '{"name": "Rice", "grams": 200, "kcal": 260, "protein": 5, "carbs": 56, "fat": 1}]}'
        )
        self.assertEqual(result["kcal"], 510)
        self.assertEqual(result["protein"], 50)
        self.assertEqual(len(result["items"]), 2)

    def test_bad_numbers_are_cleaned(self):
        result = parse_food_answer(
            '{"items": [{"name": "Pizza", "kcal": "-100", "protein": "abc", "carbs": 99999}]}'
        )
        self.assertEqual(result["kcal"], 0)
        self.assertEqual(result["protein"], 0)
        self.assertEqual(result["carbs"], 300)
        self.assertEqual(result["name"], "Pizza")

    def test_no_food_raises_error(self):
        with self.assertRaises(AiError):
            parse_food_answer('{"name": "", "items": []}')


class PublicPagesTests(APITestCase):
    def test_homepage_links_to_privacy_policy(self):
        response = self.client.get("/")
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "/privacy/")

    def test_privacy_policy_is_public(self):
        response = self.client.get("/privacy/")
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "Progress photos are saved only on your phone")


class MeTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user("kamil@gmail.com", "kamil@gmail.com", "secret123")
        self.client.force_authenticate(self.user)

    def test_change_name(self):
        response = self.client.put("/api/auth/me/", {"name": "  Kamil "}, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["name"], "Kamil")
        self.user.refresh_from_db()
        self.assertEqual(self.user.first_name, "Kamil")

    def test_empty_or_long_name_is_refused(self):
        for name in ["", "   ", "x" * 31]:
            response = self.client.put("/api/auth/me/", {"name": name}, format="json")
            self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_needs_login(self):
        self.client.force_authenticate(None)
        self.assertEqual(self.client.get("/api/auth/me/").status_code, status.HTTP_401_UNAUTHORIZED)

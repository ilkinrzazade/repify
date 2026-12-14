from datetime import timedelta

import os

from django.conf import settings
from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand
from django.utils import timezone

from workouts.models import BodyMeasurement, ExerciseEntry, Meal, NutritionProfile, Workout

DEMO_EMAIL = "demo@repify.app"
DEMO_PASSWORD = "demo1234"
ADMIN_USERNAME = "admin"
ADMIN_PASSWORD = "admin12345"


class Command(BaseCommand):
    help = "Creates a demo user with six weeks of sample workouts and an admin account (development only)."

    def handle(self, *args, **options):
        User = get_user_model()

        # On a public server the admin password must come from an environment variable.
        admin_password = os.environ.get("DJANGO_ADMIN_PASSWORD") or (
            ADMIN_PASSWORD if settings.DEBUG else None
        )
        if admin_password and not User.objects.filter(username=ADMIN_USERNAME).exists():
            User.objects.create_superuser(ADMIN_USERNAME, "admin@repify.app", admin_password)
            self.stdout.write(f"Admin created: {ADMIN_USERNAME}")

        user, created = User.objects.get_or_create(
            username=DEMO_EMAIL, defaults={"email": DEMO_EMAIL}
        )
        user.set_password(DEMO_PASSWORD)
        user.first_name = "Ilkin"
        user.save()
        Workout.objects.filter(user=user).delete()

        today = timezone.localtime().replace(hour=18, minute=0, second=0, microsecond=0)

        def days_ago(days):
            return today - timedelta(days=days)

        bench = [60, 65, 70, 72.5, 77.5, 82.5]
        squat = [80, 85, 90, 95, 100, 105]
        deadlift = [100, 105, 112.5, 117.5, 122.5, 127.5]

        plans = []
        for week in range(6):
            offset = 7 * week
            plans.append(("Push Day", days_ago(40 - offset), 50 + week, [
                ("Bench Press", 4, 8, bench[week]),
                ("Overhead Press", 3, 10, 35 + 2.5 * week),
                ("Triceps Pushdown", 3, 12, 25),
            ]))
            plans.append(("Leg Day", days_ago(38 - offset), 58 + week, [
                ("Squat", 4, 8, squat[week]),
                ("Leg Press", 3, 12, 160 + 10 * week),
                ("Leg Curl", 3, 12, 40),
            ]))
            plans.append(("Pull Day", days_ago(36 - offset), 62 + week, [
                ("Deadlift", 3, 5, deadlift[week]),
                ("Lat Pulldown", 3, 10, 50 + 2.5 * week),
                ("Barbell Row", 3, 10, 60 + 2.5 * week),
            ]))

        for name, date, minutes, exercises in plans:
            workout = Workout.objects.create(
                user=user, name=name, date=date, duration_seconds=minutes * 60
            )
            ExerciseEntry.objects.bulk_create([
                ExerciseEntry(workout=workout, order=i, name=n, sets=s, reps=r, weight=w)
                for i, (n, s, r, w) in enumerate(exercises)
            ])

        # One measurement every two weeks: arm grows, waist gets smaller.
        BodyMeasurement.objects.filter(user=user).delete()
        sizes = [(80.5, 38.0, 86.0), (80.0, 38.5, 85.0), (79.5, 39.0, 84.5), (79.0, 39.5, 84.0)]
        for i, (weight, arm, waist) in enumerate(sizes):
            BodyMeasurement.objects.create(
                user=user,
                date=(today - timedelta(days=42 - 14 * i)).date(),
                weight_kg=weight,
                arm_cm=arm,
                waist_cm=waist,
                chest_cm=100 + i,
            )

        # Nutrition: a profile and meals for the last three days (only past times).
        NutritionProfile.objects.update_or_create(
            user=user,
            defaults={"height_cm": 180, "birth_year": 1999, "sex": "male",
                      "activity": "medium", "goal": "gain"},
        )
        Meal.objects.filter(user=user).delete()
        day_meals = [
            (8, 30, "Oatmeal with banana", 420, 14, 72, 8),
            (13, 0, "Chicken, rice and salad", 650, 48, 70, 16),
            (16, 30, "Greek yogurt with nuts", 280, 20, 14, 15),
            (19, 30, "Salmon with potatoes", 610, 40, 45, 26),
        ]
        now = timezone.localtime()
        midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
        for days in (2, 1, 0):
            for hour, minute, name, kcal, protein, carbs, fat in day_meals:
                eaten_at = midnight - timedelta(days=days) + timedelta(hours=hour, minutes=minute)
                if eaten_at > now:
                    continue
                Meal.objects.create(
                    user=user, eaten_at=eaten_at, name=name, kcal=kcal,
                    protein_g=protein, carbs_g=carbs, fat_g=fat,
                )

        self.stdout.write(self.style.SUCCESS(
            f"Demo user ready: {DEMO_EMAIL} / {DEMO_PASSWORD} ({len(plans)} workouts)"
        ))

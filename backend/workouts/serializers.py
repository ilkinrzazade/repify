from django.contrib.auth import authenticate, get_user_model
from rest_framework import serializers

from django.db import transaction
from django.utils import timezone

from .models import BodyMeasurement, ExerciseEntry, Meal, NutritionProfile, Workout

User = get_user_model()


class ExerciseSerializer(serializers.ModelSerializer):
    class Meta:
        model = ExerciseEntry
        fields = ["name", "sets", "reps", "weight"]


class WorkoutSerializer(serializers.ModelSerializer):
    """JSON format shared with the Flutter app (camelCase durationSeconds)."""

    durationSeconds = serializers.IntegerField(
        source="duration_seconds", min_value=0, default=0
    )
    exercises = ExerciseSerializer(many=True)

    class Meta:
        model = Workout
        fields = ["id", "name", "date", "durationSeconds", "exercises"]
        read_only_fields = ["id"]

    def validate_exercises(self, value):
        if not value:
            raise serializers.ValidationError("A workout needs at least one exercise.")
        return value

    # Workout and exercises are saved together: all or nothing.
    @transaction.atomic
    def create(self, validated_data):
        exercises = validated_data.pop("exercises")
        workout = Workout.objects.create(**validated_data)
        self._save_exercises(workout, exercises)
        return workout

    @transaction.atomic
    def update(self, instance, validated_data):
        exercises = validated_data.pop("exercises", None)
        for field, value in validated_data.items():
            setattr(instance, field, value)
        instance.save()
        if exercises is not None:
            # Simplest correct way: replace the old list with the new one.
            instance.exercises.all().delete()
            self._save_exercises(instance, exercises)
        return instance

    @staticmethod
    def _save_exercises(workout, exercises):
        ExerciseEntry.objects.bulk_create(
            [
                ExerciseEntry(workout=workout, order=index, **exercise)
                for index, exercise in enumerate(exercises)
            ]
        )


class RegisterSerializer(serializers.Serializer):
    email = serializers.EmailField()
    password = serializers.CharField(min_length=6, write_only=True)

    def validate_email(self, value):
        value = value.strip().lower()
        if User.objects.filter(username=value).exists():
            raise serializers.ValidationError("An account with this email already exists.")
        return value

    def create(self, validated_data):
        return User.objects.create_user(
            username=validated_data["email"],
            email=validated_data["email"],
            password=validated_data["password"],
        )


class LoginSerializer(serializers.Serializer):
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True)

    def validate(self, attrs):
        user = authenticate(
            username=attrs["email"].strip().lower(),
            password=attrs["password"],
        )
        if user is None:
            raise serializers.ValidationError("Wrong email or password.")
        attrs["user"] = user
        return attrs


def _size(source, low, high):
    return serializers.FloatField(
        source=source, required=False, allow_null=True, min_value=low, max_value=high
    )


class BodyMeasurementSerializer(serializers.ModelSerializer):
    """camelCase names for the app, e.g. {"date": "2026-12-09", "armCm": 40}."""

    weightKg = _size("weight_kg", 20, 400)
    chestCm = _size("chest_cm", 30, 250)
    waistCm = _size("waist_cm", 30, 250)
    hipsCm = _size("hips_cm", 30, 250)
    armCm = _size("arm_cm", 10, 100)
    thighCm = _size("thigh_cm", 20, 150)
    calfCm = _size("calf_cm", 15, 100)

    class Meta:
        model = BodyMeasurement
        fields = ["id", "date", "weightKg", "chestCm", "waistCm", "hipsCm", "armCm", "thighCm", "calfCm"]
        read_only_fields = ["id"]

    def validate(self, attrs):
        if all(attrs.get(field) is None for field in BodyMeasurement.FIELDS):
            raise serializers.ValidationError("Enter at least one measurement.")
        return attrs


class NutritionProfileSerializer(serializers.ModelSerializer):
    heightCm = serializers.FloatField(source="height_cm", min_value=100, max_value=250)
    birthYear = serializers.IntegerField(source="birth_year")

    class Meta:
        model = NutritionProfile
        fields = ["heightCm", "birthYear", "sex", "activity", "goal"]

    def validate_birthYear(self, value):
        year = timezone.localdate().year
        if not year - 100 <= value <= year - 12:
            raise serializers.ValidationError("Enter a real birth year (age 12-100).")
        return value


class MealSerializer(serializers.ModelSerializer):
    eatenAt = serializers.DateTimeField(source="eaten_at")
    kcal = serializers.IntegerField(min_value=0, max_value=5000)
    protein = serializers.FloatField(source="protein_g", min_value=0, max_value=500, default=0)
    carbs = serializers.FloatField(source="carbs_g", min_value=0, max_value=500, default=0)
    fat = serializers.FloatField(source="fat_g", min_value=0, max_value=500, default=0)
    fromAi = serializers.BooleanField(source="from_ai", default=False)

    class Meta:
        model = Meal
        fields = ["id", "name", "eatenAt", "kcal", "protein", "carbs", "fat", "fromAi"]
        read_only_fields = ["id"]

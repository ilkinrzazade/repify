from django.conf import settings
from django.core.validators import MaxValueValidator, MinValueValidator
from django.db import models


class Workout(models.Model):
    """One finished workout session of a user."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="workouts",
    )
    name = models.CharField(max_length=100)
    date = models.DateTimeField()
    duration_seconds = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-date"]

    def __str__(self):
        return f"{self.name} ({self.date:%Y-%m-%d}) - {self.user}"

    @property
    def total_volume(self):
        """Total weight moved: sum of sets x reps x weight."""
        return sum(e.volume for e in self.exercises.all())


class ExerciseEntry(models.Model):
    """One exercise inside a workout, e.g. Bench Press 4 x 8 @ 80 kg."""

    workout = models.ForeignKey(
        Workout,
        on_delete=models.CASCADE,
        related_name="exercises",
    )
    name = models.CharField(max_length=100)
    sets = models.PositiveIntegerField()
    reps = models.PositiveIntegerField()
    weight = models.FloatField(validators=[MinValueValidator(0)])
    order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["order", "id"]
        verbose_name_plural = "exercise entries"

    def __str__(self):
        return f"{self.name} {self.sets}x{self.reps} @ {self.weight} kg"

    @property
    def volume(self):
        return self.sets * self.reps * self.weight


class BodyMeasurement(models.Model):
    """Body weight and sizes on one day, e.g. arm 40 cm."""

    FIELDS = ["weight_kg", "chest_cm", "waist_cm", "hips_cm", "arm_cm", "thigh_cm", "calf_cm"]

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="measurements",
    )
    date = models.DateField()
    weight_kg = models.FloatField(null=True, blank=True)
    chest_cm = models.FloatField(null=True, blank=True)
    waist_cm = models.FloatField(null=True, blank=True)
    hips_cm = models.FloatField(null=True, blank=True)
    arm_cm = models.FloatField(null=True, blank=True)
    thigh_cm = models.FloatField(null=True, blank=True)
    calf_cm = models.FloatField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-date", "-id"]

    def __str__(self):
        return f"{self.user} - {self.date}"


class NutritionProfile(models.Model):
    """What we need to estimate daily calories: height, age, sex, activity, goal."""

    SEX_CHOICES = [("male", "Male"), ("female", "Female")]
    ACTIVITY_CHOICES = [("low", "Low"), ("medium", "Medium"), ("high", "High")]
    GOAL_CHOICES = [("lose", "Lose fat"), ("maintain", "Maintain"), ("gain", "Build muscle")]

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="nutrition_profile",
    )
    height_cm = models.FloatField(validators=[MinValueValidator(100), MaxValueValidator(250)])
    birth_year = models.PositiveIntegerField()
    sex = models.CharField(max_length=10, choices=SEX_CHOICES)
    activity = models.CharField(max_length=10, choices=ACTIVITY_CHOICES, default="medium")
    goal = models.CharField(max_length=10, choices=GOAL_CHOICES, default="maintain")

    def __str__(self):
        return f"{self.user} ({self.goal})"


class Meal(models.Model):
    """One meal or snack with its calories and macros."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="meals",
    )
    eaten_at = models.DateTimeField()
    name = models.CharField(max_length=100)
    kcal = models.PositiveIntegerField()
    protein_g = models.FloatField(default=0, validators=[MinValueValidator(0)])
    carbs_g = models.FloatField(default=0, validators=[MinValueValidator(0)])
    fat_g = models.FloatField(default=0, validators=[MinValueValidator(0)])
    from_ai = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-eaten_at", "-id"]

    def __str__(self):
        return f"{self.name} ({self.kcal} kcal) - {self.user}"

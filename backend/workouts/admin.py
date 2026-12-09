from django.contrib import admin

from .models import BodyMeasurement, ExerciseEntry, Meal, NutritionProfile, Workout


class ExerciseEntryInline(admin.TabularInline):
    model = ExerciseEntry
    extra = 0
    fields = ["order", "name", "sets", "reps", "weight"]


@admin.register(Workout)
class WorkoutAdmin(admin.ModelAdmin):
    list_display = ["name", "user", "date", "duration_minutes", "exercise_count", "volume_kg"]
    list_filter = ["user", "name"]
    search_fields = ["name", "user__email", "exercises__name"]
    date_hierarchy = "date"
    inlines = [ExerciseEntryInline]

    @admin.display(description="Minutes")
    def duration_minutes(self, obj):
        return obj.duration_seconds // 60

    @admin.display(description="Exercises")
    def exercise_count(self, obj):
        return obj.exercises.count()

    @admin.display(description="Volume (kg)")
    def volume_kg(self, obj):
        return round(obj.total_volume)


@admin.register(ExerciseEntry)
class ExerciseEntryAdmin(admin.ModelAdmin):
    list_display = ["name", "sets", "reps", "weight", "workout"]
    search_fields = ["name"]


@admin.register(BodyMeasurement)
class BodyMeasurementAdmin(admin.ModelAdmin):
    list_display = ["user", "date", "weight_kg", "arm_cm", "chest_cm", "waist_cm"]
    list_filter = ["user"]
    date_hierarchy = "date"


@admin.register(Meal)
class MealAdmin(admin.ModelAdmin):
    list_display = ["name", "user", "eaten_at", "kcal", "protein_g", "carbs_g", "fat_g", "from_ai"]
    list_filter = ["user", "from_ai"]
    search_fields = ["name"]
    date_hierarchy = "eaten_at"


@admin.register(NutritionProfile)
class NutritionProfileAdmin(admin.ModelAdmin):
    list_display = ["user", "sex", "birth_year", "height_cm", "activity", "goal"]

from django.urls import include, path
from rest_framework.routers import DefaultRouter

from . import views

router = DefaultRouter()
router.register("workouts", views.WorkoutViewSet, basename="workout")
router.register("measurements", views.BodyMeasurementViewSet, basename="measurement")
router.register("meals", views.MealViewSet, basename="meal")

urlpatterns = [
    path("health/", views.health, name="health"),
    path("auth/register/", views.RegisterView.as_view(), name="register"),
    path("auth/login/", views.LoginView.as_view(), name="login"),
    path("auth/google/", views.GoogleLoginView.as_view(), name="google-login"),
    path("auth/me/", views.MeView.as_view(), name="me"),
    path("auth/logout/", views.LogoutView.as_view(), name="logout"),
    path("stats/", views.stats, name="stats"),
    path("equipment/recognize/", views.EquipmentRecognizeView.as_view(), name="equipment-recognize"),
    path("coach/chat/", views.CoachChatView.as_view(), name="coach-chat"),
    path("profile/", views.NutritionProfileView.as_view(), name="nutrition-profile"),
    path("nutrition/recognize/", views.FoodRecognizeView.as_view(), name="food-recognize"),
    path("", include(router.urls)),
]

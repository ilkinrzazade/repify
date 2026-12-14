from django.contrib.auth import get_user_model
from rest_framework import mixins, status, viewsets
from rest_framework.authtoken.models import Token
from rest_framework.decorators import api_view, permission_classes
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from .ai import AiError, AiNotConfigured, coach_reply, recognize_equipment, recognize_food
from .coach import CoachChatSerializer, build_coach_context
from .google_auth import GoogleAuthError, verify_google_token
from .models import BodyMeasurement, Meal, NutritionProfile, Workout
from .serializers import (
    BodyMeasurementSerializer,
    LoginSerializer,
    MealSerializer,
    NutritionProfileSerializer,
    RegisterSerializer,
    WorkoutSerializer,
)

User = get_user_model()

MAX_IMAGE_BYTES = 8 * 1024 * 1024


def _auth_response(user, status_code=status.HTTP_200_OK):
    token, _ = Token.objects.get_or_create(user=user)
    return Response(
        {"token": token.key, "email": user.email, "name": user.first_name},
        status=status_code,
    )


@api_view(["GET"])
@permission_classes([AllowAny])
def health(request):
    """Used by the app to check that the server is reachable."""
    return Response({"status": "ok"})


class RegisterView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        return _auth_response(user, status.HTTP_201_CREATED)


class LoginView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = LoginSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return _auth_response(serializer.validated_data["user"])


class GoogleLoginView(APIView):
    """Signs in with a Google ID token. A new email gets a new account."""

    permission_classes = [AllowAny]

    def post(self, request):
        id_token = request.data.get("idToken")
        if not id_token or not isinstance(id_token, str):
            return Response({"detail": "Google token is missing."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            email, first_name = verify_google_token(id_token)
        except GoogleAuthError as e:
            return Response({"detail": str(e)}, status=status.HTTP_400_BAD_REQUEST)

        user, created = User.objects.get_or_create(username=email, defaults={"email": email})
        if created:
            # Google accounts have no Repify password.
            user.set_unusable_password()
        if first_name and not user.first_name:
            user.first_name = first_name[:150]
        user.save()
        return _auth_response(user, status.HTTP_201_CREATED if created else status.HTTP_200_OK)


class MeView(APIView):
    """GET or PUT /api/auth/me/ - the user's email and first name."""

    permission_classes = [IsAuthenticated]

    def get(self, request):
        return Response({"email": request.user.email, "name": request.user.first_name})

    def put(self, request):
        name = request.data.get("name")
        name = name.strip() if isinstance(name, str) else ""
        if not name or len(name) > 30:
            return Response({"detail": "Name must be 1 to 30 characters."},
                            status=status.HTTP_400_BAD_REQUEST)
        request.user.first_name = name
        request.user.save(update_fields=["first_name"])
        return Response({"email": request.user.email, "name": name})


class LogoutView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        Token.objects.filter(user=request.user).delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class WorkoutViewSet(
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.RetrieveModelMixin,
    mixins.UpdateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    """
    GET    /api/workouts/       list my workouts (newest first)
    POST   /api/workouts/       create a workout with its exercises
    GET    /api/workouts/<id>/  one workout
    PUT    /api/workouts/<id>/  change a workout (its exercise list is replaced)
    DELETE /api/workouts/<id>/  delete a workout
    Each user only ever sees their own workouts.
    """

    serializer_class = WorkoutSerializer
    permission_classes = [IsAuthenticated]

    def get_queryset(self):
        return Workout.objects.filter(user=self.request.user).prefetch_related("exercises")

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


@api_view(["GET"])
def stats(request):
    """Summary computed on the server: totals and personal records."""
    workouts = Workout.objects.filter(user=request.user).prefetch_related("exercises")
    records = {}
    exercise_count = 0
    total_volume = 0.0
    total_seconds = 0
    for workout in workouts:
        total_seconds += workout.duration_seconds
        for exercise in workout.exercises.all():
            exercise_count += 1
            total_volume += exercise.volume
            key = exercise.name.strip().lower()
            if exercise.weight > records.get(key, (None, -1))[1]:
                records[key] = (exercise.name.strip(), exercise.weight)
    return Response(
        {
            "workouts": len(workouts),
            "exercises": exercise_count,
            "totalVolume": round(total_volume),
            "totalMinutes": total_seconds // 60,
            "personalRecords": {name: weight for name, weight in records.values()},
        }
    )


class EquipmentRecognizeView(APIView):
    """
    POST /api/equipment/recognize/  (multipart form, field "image")
    Returns the equipment in the photo and exercises that can be done with it.
    """

    permission_classes = [IsAuthenticated]
    parser_classes = [MultiPartParser]

    def post(self, request):
        image = request.FILES.get("image")
        if image is None:
            return Response({"detail": "Send a photo in the 'image' field."},
                            status=status.HTTP_400_BAD_REQUEST)
        if image.size > MAX_IMAGE_BYTES:
            return Response({"detail": "The photo is too large (max 8 MB)."},
                            status=status.HTTP_400_BAD_REQUEST)
        mime_type = image.content_type or "image/jpeg"
        if not mime_type.startswith("image/"):
            mime_type = "image/jpeg"
        try:
            result = recognize_equipment(image.read(), mime_type)
        except AiNotConfigured as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
        except AiError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_502_BAD_GATEWAY)
        return Response(result)


class CoachChatView(APIView):
    """
    POST /api/coach/chat/
    {"messages": [{"role": "user", "text": "What should I train today?"}],
     "health": {"steps": 6400, "heartRateAvg": 72}}      <- optional
    The server adds a summary of the user's workouts, so the AI answers
    based on real data. Returns {"reply": "..."}.
    """

    permission_classes = [IsAuthenticated]

    def post(self, request):
        serializer = CoachChatSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        context = build_coach_context(request.user, data.get("health"))
        try:
            reply = coach_reply(data["messages"], context)
        except AiNotConfigured as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
        except AiError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_502_BAD_GATEWAY)
        return Response({"reply": reply})


class BodyMeasurementViewSet(
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    """
    GET    /api/measurements/       my body measurements (newest first)
    POST   /api/measurements/       add one, e.g. {"date": "2026-12-09", "armCm": 40}
    DELETE /api/measurements/<id>/  delete one
    """

    serializer_class = BodyMeasurementSerializer
    permission_classes = [IsAuthenticated]

    def get_queryset(self):
        return BodyMeasurement.objects.filter(user=self.request.user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class NutritionProfileView(APIView):
    """
    GET /api/profile/  my nutrition profile (404 if not set yet)
    PUT /api/profile/  create or update it
    """

    permission_classes = [IsAuthenticated]

    def get(self, request):
        profile = NutritionProfile.objects.filter(user=request.user).first()
        if profile is None:
            return Response({"detail": "No profile yet."}, status=status.HTTP_404_NOT_FOUND)
        return Response(NutritionProfileSerializer(profile).data)

    def put(self, request):
        profile = NutritionProfile.objects.filter(user=request.user).first()
        serializer = NutritionProfileSerializer(profile, data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save(user=request.user)
        return Response(serializer.data)


class MealViewSet(
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    """
    GET    /api/meals/?since=2026-12-01  my meals (newest first)
    POST   /api/meals/                   add a meal
    DELETE /api/meals/<id>/              delete a meal
    """

    serializer_class = MealSerializer
    permission_classes = [IsAuthenticated]

    def get_queryset(self):
        meals = Meal.objects.filter(user=self.request.user)
        since = self.request.query_params.get("since")
        if since:
            meals = meals.filter(eaten_at__date__gte=since)
        return meals

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class FoodRecognizeView(APIView):
    """
    POST /api/nutrition/recognize/  (multipart form, field "image")
    Returns the AI's estimate: foods, calories and macros. Nothing is saved,
    the user checks the numbers first.
    """

    permission_classes = [IsAuthenticated]
    parser_classes = [MultiPartParser]

    def post(self, request):
        image = request.FILES.get("image")
        if image is None:
            return Response({"detail": "Send a photo in the 'image' field."},
                            status=status.HTTP_400_BAD_REQUEST)
        if image.size > MAX_IMAGE_BYTES:
            return Response({"detail": "The photo is too large (max 8 MB)."},
                            status=status.HTTP_400_BAD_REQUEST)
        mime_type = image.content_type or "image/jpeg"
        if not mime_type.startswith("image/"):
            mime_type = "image/jpeg"
        try:
            result = recognize_food(image.read(), mime_type)
        except AiNotConfigured as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
        except AiError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_502_BAD_GATEWAY)
        return Response(result)

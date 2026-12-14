from django.contrib import admin
from django.urls import include, path

from workouts import pages

urlpatterns = [
    path("", pages.home, name="home"),
    path("privacy/", pages.privacy, name="privacy"),
    path("admin/", admin.site.urls),
    path("api/", include("workouts.urls")),
]

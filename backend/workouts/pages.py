"""Two public web pages: the app's homepage and its privacy policy.
Google asks for both before Google sign-in can be used by everyone."""
import os
from html import escape

from django.http import HttpResponse

STYLE = """
body { font-family: Arial, sans-serif; background: #0e0f12; color: #e8e8ea;
       max-width: 720px; margin: 0 auto; padding: 32px 20px; line-height: 1.6; }
h1 { color: #c6ff3d; margin-bottom: 4px; }
h2 { margin-top: 28px; font-size: 20px; }
a { color: #c6ff3d; }
.muted { color: #9a9aa3; }
"""


def _page(title, body):
    html = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<style>{STYLE}</style>
</head>
<body>
{body}
</body>
</html>"""
    return HttpResponse(html)


def _contact():
    email = os.environ.get("PRIVACY_CONTACT_EMAIL", "").strip()
    if email:
        safe = escape(email)
        return f'<a href="mailto:{safe}">{safe}</a>'
    return "the support email shown on the Google sign-in screen"


def home(request):
    return _page("Repify", """
<h1>Repify</h1>
<p class="muted">Gym tracker for Android. Student project at Kaunas University of Technology.</p>
<p>Repify helps you log workouts, follow your progress and train smarter:</p>
<ul>
  <li>Workout logging with sets, reps and weights, history and personal records</li>
  <li>Smart workout plans based on your goal, time and recovery</li>
  <li>AI coach, AI gym equipment scanner and AI meal photo calorie estimate</li>
  <li>Nutrition goals, body measurements and before/after progress photos</li>
  <li>Steps and heart rate from Health Connect</li>
</ul>
<p>This address is also the app's server (API).</p>
<p><a href="/privacy/">Privacy policy</a></p>
""")


def privacy(request):
    return _page("Repify - Privacy policy", f"""
<h1>Privacy policy</h1>
<p class="muted">Repify, last updated December 2026</p>

<h2>What we store</h2>
<ul>
  <li>Your email address, used as your account name. With Google sign-in we only receive
      your email from Google, never your Google password.</li>
  <li>Data you enter in the app: workouts, body measurements, nutrition profile and meals.</li>
</ul>

<h2>What stays on your phone</h2>
<ul>
  <li>Progress photos are saved only on your phone and are never uploaded.</li>
  <li>Health Connect data (steps, heart rate, calories) is read on your phone. A short daily
      summary is sent to the server only when you chat with the AI coach.</li>
</ul>

<h2>AI features</h2>
<p>Photos for the equipment scanner and the meal calorie estimate are sent to Google Gemini
for analysis and are not stored on our server. AI coach messages are sent to Google Gemini
together with a summary of your training.</p>

<h2>Sharing</h2>
<p>We do not sell your data and do not use it for ads. It is shared only with Google Gemini
for the AI features above.</p>

<h2>Deleting your data</h2>
<p>You can delete workouts, measurements and meals in the app. To delete your whole account,
contact {_contact()}.</p>
""")

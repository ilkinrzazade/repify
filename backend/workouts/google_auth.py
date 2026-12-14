"""Sign in with Google.

The app gets an ID token from Google and sends it here. We ask Google to
check the token and read the email from it. The token must be made for one
of our own client IDs (environment variable GOOGLE_CLIENT_IDS, comma separated).
"""
import json
import os
import urllib.error
import urllib.parse
import urllib.request

TOKENINFO_URL = "https://oauth2.googleapis.com/tokeninfo"
ISSUERS = {"accounts.google.com", "https://accounts.google.com"}


class GoogleAuthError(Exception):
    pass


def allowed_client_ids():
    raw = os.environ.get("GOOGLE_CLIENT_IDS", "")
    return {c.strip() for c in raw.split(",") if c.strip()}


def fetch_token_info(id_token):
    url = TOKENINFO_URL + "?" + urllib.parse.urlencode({"id_token": id_token})
    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            return json.loads(response.read().decode())
    except urllib.error.HTTPError:
        raise GoogleAuthError("Google did not accept this sign-in. Try again.")
    except (urllib.error.URLError, TimeoutError, ValueError):
        raise GoogleAuthError("Could not reach Google. Try again.")


def check_token_info(info, client_ids):
    """Returns (email, first name) from Google's answer."""
    if not client_ids:
        raise GoogleAuthError("Google sign-in is not set up on the server.")
    if info.get("aud") not in client_ids:
        raise GoogleAuthError("This sign-in was made for another app.")
    if info.get("iss") not in ISSUERS:
        raise GoogleAuthError("This sign-in did not come from Google.")
    if str(info.get("email_verified")).lower() != "true" or not info.get("email"):
        raise GoogleAuthError("Your Google email is not verified.")
    return info["email"].strip().lower(), (info.get("given_name") or "").strip()


def verify_google_token(id_token):
    client_ids = allowed_client_ids()
    if not client_ids:
        raise GoogleAuthError("Google sign-in is not set up on the server.")
    return check_token_info(fetch_token_info(id_token), client_ids)

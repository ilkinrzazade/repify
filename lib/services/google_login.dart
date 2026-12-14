import 'package:google_sign_in/google_sign_in.dart';

import 'package:my_app/services/api_client.dart';

// Web client ID from Google Cloud, given when building:
// --dart-define=GOOGLE_CLIENT_ID=xxxx.apps.googleusercontent.com
// Without it the Google button is hidden.
const String googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

bool get googleLoginAvailable => googleClientId.isNotEmpty;

/// The user closed the Google account picker.
class GoogleLoginCancelled implements Exception {}

bool _initialized = false;

Future<void> _init() async {
  if (_initialized) return;
  await GoogleSignIn.instance.initialize(serverClientId: googleClientId);
  _initialized = true;
}

/// Shows the Google account picker and returns the ID token for our server.
Future<String> googleIdToken() async {
  await _init();
  try {
    final account = await GoogleSignIn.instance.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw ApiException('Google did not return a sign-in token');
    return token;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) throw GoogleLoginCancelled();
    throw ApiException('Google sign-in failed: ${e.description ?? e.code.name}');
  }
}

/// So the account picker shows again after logging out.
Future<void> googleSignOut() async {
  if (!googleLoginAvailable) return;
  try {
    await _init();
    await GoogleSignIn.instance.signOut();
  } catch (_) {
    // Not signed in with Google, nothing to do.
  }
}

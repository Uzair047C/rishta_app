{{flutter_js}}
{{flutter_build_config}}

// flutter_bootstrap.js — Flutter web loader + Google Sign-In client config.
// The two tokens above are expanded by `flutter build web` into the engine
// loader and build config; load() with no args = default boot.
_flutter.loader.load();

// The Web OAuth client ID from Google Cloud Console. Read by
// lib/core/auth/google_signin_service_web.dart via dart:js_interop.
window.GOOGLE_SERVER_CLIENT_ID =
    '550519095432-mhdvj63d9kf5m1ej57rr1d93v1f77l46.apps.googleusercontent.com';

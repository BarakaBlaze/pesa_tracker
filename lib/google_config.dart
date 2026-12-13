/// Google Cloud > Credentials > OAuth client ID of type **Web application** (looks like 123456-abc.apps.googleusercontent.com).
/// It is an identifier, not a secret, so it can live in the code. Paste yours here (or build with
/// --dart-define=GOOGLE_SERVER_CLIENT_ID=...).
const String kGoogleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue: '806766295880-vl78a95bduaij1nf00jsejedh7d9pimk.apps.googleusercontent.com',
);

bool get googleConfigured => !kGoogleServerClientId.startsWith('PASTE-');

/// Drive's hidden app folder: Pesa can only see the backup file it created itself.
const List<String> kGoogleScopes = ['https://www.googleapis.com/auth/drive.appdata'];

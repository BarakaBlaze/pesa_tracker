package com.pesa.pesa_app;

import android.content.Context;
import android.content.SharedPreferences;
import android.accounts.Account;
import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.Scope;
import com.google.android.gms.tasks.Tasks;
import java.util.Collections;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import org.json.JSONArray;
import org.json.JSONObject;

/** Google Drive backup (hidden app folder) using plain HTTPS. Used by the screen and by the background worker. */
public class Cloud {
    static final String SCOPE = "https://www.googleapis.com/auth/drive.appdata";
    static final String FILE_NAME = "pesa-backup.json";
    static final String BACKUP_FILE = "pesa_backup.json"; // written by the app inside its private files folder

    /** The signed-in e-mail (stored by the Dart side after google_sign_in succeeds), or null. */
    public static String account(Context c) {
        String e = prefs(c).getString("email", "");
        return e == null || e.isEmpty() ? null : e;
    }

    public static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("pesa_cloud", Context.MODE_PRIVATE);
    }

    /** Gets a Drive access token without any screen (the user already granted access when signing in). */
    static String token(Context c) throws Exception {
        String email = account(c);
        if (email == null) throw new Exception("Not signed in to Google");
        AuthorizationRequest req = AuthorizationRequest.builder()
                .setRequestedScopes(Collections.singletonList(new Scope(SCOPE)))
                .setAccount(new Account(email, "com.google"))
                .build();
        AuthorizationResult r = Tasks.await(Identity.getAuthorizationClient(c).authorize(req));
        if (r.hasResolution() || r.getAccessToken() == null) throw new Exception("Open Pesa and sign in with Google again.");
        return r.getAccessToken();
    }

    /** Runs a request; on 401 the token is renewed once. */
    interface Req {
        HttpURLConnection open(String token) throws Exception;
    }

    static byte[] call(Context c, Req r) throws Exception {
        for (int attempt = 0; attempt < 2; attempt++) {
            String t = token(c);
            HttpURLConnection h = r.open(t);
            int code = h.getResponseCode();
            if (code == 401 && attempt == 0) {
                h.disconnect();
                continue;
            }
            InputStream in = code >= 400 ? h.getErrorStream() : h.getInputStream();
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (in != null) {
                byte[] b = new byte[16384];
                int n;
                while ((n = in.read(b)) > 0) out.write(b, 0, n);
            }
            h.disconnect();
            if (code >= 400) throw new Exception("Google Drive said " + code + ": " + out.toString("UTF-8"));
            return out.toByteArray();
        }
        throw new Exception("Google sign-in expired. Sign in again.");
    }

    static HttpURLConnection open(String url, String method, String token) throws Exception {
        HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
        h.setRequestMethod(method);
        h.setConnectTimeout(20000);
        h.setReadTimeout(60000);
        h.setRequestProperty("Authorization", "Bearer " + token);
        return h;
    }

    /** Returns {id, modifiedTime} of the backup, or null if there is none. */
    public static JSONObject find(Context c) throws Exception {
        String q = URLEncoder.encode("name='" + FILE_NAME + "'", "UTF-8");
        String url = "https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&q=" + q + "&fields=files(id,modifiedTime)&orderBy=modifiedTime%20desc&pageSize=1";
        byte[] b = call(c, t -> open(url, "GET", t));
        JSONArray a = new JSONObject(new String(b, "UTF-8")).optJSONArray("files");
        return a == null || a.length() == 0 ? null : a.getJSONObject(0);
    }

    public static String download(Context c, String id) throws Exception {
        String url = "https://www.googleapis.com/drive/v3/files/" + id + "?alt=media";
        return new String(call(c, t -> open(url, "GET", t)), "UTF-8");
    }

    public static void upload(Context c, byte[] data) throws Exception {
        JSONObject f = find(c);
        if (f != null) {
            String url = "https://www.googleapis.com/upload/drive/v3/files/" + f.getString("id") + "?uploadType=media";
            call(c, t -> {
                HttpURLConnection h = open(url, "PATCH", t);
                h.setRequestProperty("Content-Type", "application/json");
                h.setDoOutput(true);
                try (OutputStream o = h.getOutputStream()) {
                    o.write(data);
                }
                return h;
            });
        } else {
            String boundary = "pesa" + System.nanoTime();
            String head = "--" + boundary + "\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n"
                    + "{\"name\":\"" + FILE_NAME + "\",\"parents\":[\"appDataFolder\"]}\r\n--" + boundary
                    + "\r\nContent-Type: application/json\r\n\r\n";
            String tail = "\r\n--" + boundary + "--";
            call(c, t -> {
                HttpURLConnection h = open("https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart", "POST", t);
                h.setRequestProperty("Content-Type", "multipart/related; boundary=" + boundary);
                h.setDoOutput(true);
                try (OutputStream o = h.getOutputStream()) {
                    o.write(head.getBytes("UTF-8"));
                    o.write(data);
                    o.write(tail.getBytes("UTF-8"));
                }
                return h;
            });
        }
    }

    /** Uploads the file the app keeps up to date. Returns false when there is nothing to back up (empty app). */
    public static boolean backupFromFile(Context c) throws Exception {
        File f = new File(c.getFilesDir(), BACKUP_FILE);
        if (!f.exists() || f.length() < 10) return false;
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (InputStream in = new FileInputStream(f)) {
            byte[] b = new byte[16384];
            int n;
            while ((n = in.read(b)) > 0) out.write(b, 0, n);
        }
        upload(c, out.toByteArray());
        prefs(c).edit().putLong("last_ok", System.currentTimeMillis()).remove("last_err").apply();
        return true;
    }
}

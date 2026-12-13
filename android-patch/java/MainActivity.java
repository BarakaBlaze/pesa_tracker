package com.pesa.pesa_app;

import android.Manifest;
import android.app.NotificationManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.net.Uri;
import android.os.Build;
import androidx.core.content.FileProvider;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** The native side of the app: reminders, fingerprint, picking images/files and sharing files. */
public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "pesa/platform";
    private static final int REQ_NOTIF = 7001, REQ_IMAGE = 7002, REQ_TEXT = 7003;
    private MethodChannel.Result pending;
    private String pendingImageId = "";

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL).setMethodCallHandler((call, result) -> {
            try {
                handle(call, result);
            } catch (Exception e) {
                result.error("native", String.valueOf(e.getMessage()), null);
            }
        });
    }

    private void handle(MethodCall call, MethodChannel.Result result) throws Exception {
        switch (call.method) {
            case "dirs": {
                Map<String, String> m = new HashMap<>();
                m.put("files", getFilesDir().getAbsolutePath());
                m.put("cache", getCacheDir().getAbsolutePath());
                result.success(m);
                break;
            }
            case "notifEnabled":
                result.success(((NotificationManager) getSystemService(NOTIFICATION_SERVICE)).areNotificationsEnabled());
                break;
            case "notifPermission":
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    pending = result;
                    requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, REQ_NOTIF);
                } else {
                    result.success(true);
                }
                break;
            case "scheduleNotifs": {
                List<?> list = call.argument("list");
                JSONArray arr = new JSONArray();
                if (list != null) {
                    for (Object o : list) arr.put(new JSONObject((Map<?, ?>) o));
                }
                Notifs.schedule(getApplicationContext(), arr);
                result.success(null);
                break;
            }
            case "bioAvailable":
                result.success(Build.VERSION.SDK_INT >= 29 && Bio.available(this));
                break;
            case "bioAuth": {
                if (Build.VERSION.SDK_INT < 29 || !Bio.available(this)) {
                    result.success(false);
                    break;
                }
                String title = call.argument("title");
                Bio.ask(this, title == null ? "Unlock Pesa" : title, ok -> result.success(ok));
                break;
            }
            case "pickImage": {
                String id = call.argument("id");
                pendingImageId = id == null ? "img" : id;
                pending = result;
                Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                i.setType("image/*");
                i.addCategory(Intent.CATEGORY_OPENABLE);
                startActivityForResult(i, REQ_IMAGE);
                break;
            }
            case "pickText": {
                pending = result;
                Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                i.setType("*/*");
                i.addCategory(Intent.CATEGORY_OPENABLE);
                startActivityForResult(i, REQ_TEXT);
                break;
            }
            case "shareFile": {
                String path = call.argument("path"), mime = call.argument("mime"), title = call.argument("title");
                Uri u = FileProvider.getUriForFile(this, getPackageName() + ".fileprovider", new File(path));
                Intent i = new Intent(Intent.ACTION_SEND);
                i.setType(mime == null ? "*/*" : mime);
                i.putExtra(Intent.EXTRA_STREAM, u);
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                startActivity(Intent.createChooser(i, title == null ? "Share" : title));
                result.success(null);
                break;
            }
            case "gSetAccount": {
                String email = call.argument("email");
                if (email == null || email.isEmpty()) {
                    Cloud.prefs(this).edit().remove("email").apply();
                    CloudWorker.set(this, "off");
                } else {
                    Cloud.prefs(this).edit().putString("email", email).apply();
                }
                result.success(null);
                break;
            }
            case "gStatus": {
                Map<String, Object> m = new HashMap<>();
                android.content.SharedPreferences p = Cloud.prefs(this);
                m.put("freq", p.getString("freq", "off"));
                m.put("lastOk", p.getLong("last_ok", 0L));
                m.put("lastErr", p.getString("last_err", ""));
                result.success(m);
                break;
            }
            case "gAuto": {
                String f = call.argument("freq");
                CloudWorker.set(this, f == null ? "off" : f);
                result.success(null);
                break;
            }
            default:
                result.notImplemented();
        }
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] perms, int[] grants) {
        super.onRequestPermissionsResult(code, perms, grants);
        if (code == REQ_NOTIF && pending != null) {
            pending.success(grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED);
            pending = null;
        }
    }

    @Override
    protected void onActivityResult(int code, int res, Intent data) {
        super.onActivityResult(code, res, data);
        if (code != REQ_IMAGE && code != REQ_TEXT) return;
        MethodChannel.Result r = pending;
        pending = null;
        if (r == null) return;
        if (res != RESULT_OK || data == null || data.getData() == null) {
            r.success(null);
            return;
        }
        try {
            Uri u = data.getData();
            if (code == REQ_IMAGE) {
                r.success(saveImage(u, pendingImageId));
            } else {
                r.success(readText(u));
            }
        } catch (Exception e) {
            r.error("native", String.valueOf(e.getMessage()), null);
        }
    }

    private String readText(Uri u) throws Exception {
        try (InputStream in = getContentResolver().openInputStream(u)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) {
                out.write(buf, 0, n);
                if (out.size() > 20 * 1024 * 1024) throw new Exception("File is too large");
            }
            return out.toString("UTF-8");
        }
    }

    /** Shrinks the picked picture (max 1400 px, JPEG) and stores it inside the app. */
    private Map<String, String> saveImage(Uri u, String id) throws Exception {
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inJustDecodeBounds = true;
        try (InputStream in = getContentResolver().openInputStream(u)) {
            BitmapFactory.decodeStream(in, null, o);
        }
        int sample = 1;
        while (Math.max(o.outWidth, o.outHeight) / (sample * 2) >= 1400) sample *= 2;
        BitmapFactory.Options o2 = new BitmapFactory.Options();
        o2.inSampleSize = sample;
        Bitmap src;
        try (InputStream in = getContentResolver().openInputStream(u)) {
            src = BitmapFactory.decodeStream(in, null, o2);
        }
        if (src == null) throw new Exception("That file is not an image");
        float k = Math.min(1f, 1400f / Math.max(src.getWidth(), src.getHeight()));
        int w = Math.max(1, Math.round(src.getWidth() * k)), h = Math.max(1, Math.round(src.getHeight() * k));
        Bitmap out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        Canvas cv = new Canvas(out);
        cv.drawColor(0xFFFFFFFF);
        cv.drawBitmap(Bitmap.createScaledBitmap(src, w, h, true), 0, 0, null);
        File dir = new File(getFilesDir(), "att");
        if (!dir.exists() && !dir.mkdirs()) throw new Exception("Cannot create folder");
        File f = new File(dir, id + ".jpg");
        try (FileOutputStream fo = new FileOutputStream(f)) {
            out.compress(Bitmap.CompressFormat.JPEG, 78, fo);
        }
        Map<String, String> m = new HashMap<>();
        m.put("id", id);
        m.put("path", f.getAbsolutePath());
        return m;
    }
}

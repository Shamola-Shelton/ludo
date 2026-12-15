package com.ludoheist.firebase;

import android.Manifest;
import android.app.Activity;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;

import com.google.firebase.analytics.FirebaseAnalytics;
import com.google.firebase.crashlytics.FirebaseCrashlytics;
import com.google.firebase.messaging.FirebaseMessaging;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Iterator;

/** Firebase for the game. Called from client/autoload/Telemetry.gd. */
public class LudoFirebase extends GodotPlugin {
    public LudoFirebase(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "LudoFirebase";
    }

    /** Analytics and crash reports. Off also erases what is still waiting on the phone. */
    @UsedByGodot
    public void setSharing(boolean on) {
        analytics().setAnalyticsCollectionEnabled(on);
        FirebaseCrashlytics crashes = FirebaseCrashlytics.getInstance();
        crashes.setCrashlyticsCollectionEnabled(on);
        if (!on) {
            analytics().resetAnalyticsData();
            crashes.deleteUnsentReports();
        }
    }

    /** `json` is a flat object with texts, numbers and booleans. */
    @UsedByGodot
    public void logEvent(String name, String json) {
        Bundle values = new Bundle();
        try {
            JSONObject data = new JSONObject(json);
            for (Iterator<String> keys = data.keys(); keys.hasNext(); ) {
                String key = keys.next();
                Object value = data.get(key);
                if (value instanceof Boolean) {
                    values.putLong(key, (Boolean) value ? 1 : 0);
                } else if (value instanceof Number) {
                    values.putDouble(key, ((Number) value).doubleValue());
                } else {
                    values.putString(key, value.toString());
                }
            }
        } catch (JSONException e) {
            return;
        }
        analytics().logEvent(name, values);
        FirebaseCrashlytics.getInstance().log(name + " " + json);
    }

    /** Shown with every later crash report. */
    @UsedByGodot
    public void setCrashInfo(String key, String value) {
        FirebaseCrashlytics.getInstance().setCustomKey(key, value);
    }

    /** A script error that didn't close the game. */
    @UsedByGodot
    public void recordError(String message, String function, String file, int line) {
        Exception error = new Exception(message);
        error.setStackTrace(new StackTraceElement[] {new StackTraceElement("GDScript", function, file, line)});
        FirebaseCrashlytics.getInstance().recordException(error);
    }

    /** News on the lock screen, for everybody ("news") and by language ("news_en"). */
    @UsedByGodot
    public void setNews(boolean on, String language) {
        FirebaseMessaging messages = FirebaseMessaging.getInstance();
        messages.setAutoInitEnabled(on);
        if (!on) {
            messages.deleteToken();
            return;
        }
        Activity activity = getActivity();
        if (activity != null && Build.VERSION.SDK_INT >= 33
                && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, 7301);
        }
        messages.subscribeToTopic("news");
        messages.subscribeToTopic("news_" + language);
    }

    /** Closes the game with a real crash, to check that reports arrive. Test builds only. */
    @UsedByGodot
    public void crashNow() {
        Activity activity = getActivity();
        if (activity != null && (activity.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            activity.runOnUiThread(() -> {
                throw new RuntimeException("Test crash");
            });
        }
    }

    private FirebaseAnalytics analytics() {
        return FirebaseAnalytics.getInstance(getContext());
    }
}

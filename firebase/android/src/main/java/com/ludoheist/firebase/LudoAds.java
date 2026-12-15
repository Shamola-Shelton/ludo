package com.ludoheist.firebase;

import android.app.Activity;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;

import com.google.android.libraries.ads.mobile.sdk.MobileAds;
import com.google.android.libraries.ads.mobile.sdk.banner.AdSize;
import com.google.android.libraries.ads.mobile.sdk.banner.AdView;
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAd;
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAdRequest;
import com.google.android.libraries.ads.mobile.sdk.common.AdLoadCallback;
import com.google.android.libraries.ads.mobile.sdk.common.AdRequest;
import com.google.android.libraries.ads.mobile.sdk.common.FullScreenContentError;
import com.google.android.libraries.ads.mobile.sdk.common.LoadAdError;
import com.google.android.libraries.ads.mobile.sdk.common.PreloadCallback;
import com.google.android.libraries.ads.mobile.sdk.common.PreloadConfiguration;
import com.google.android.libraries.ads.mobile.sdk.common.RequestConfiguration;
import com.google.android.libraries.ads.mobile.sdk.common.ResponseInfo;
import com.google.android.libraries.ads.mobile.sdk.initialization.InitializationConfig;
import com.google.android.libraries.ads.mobile.sdk.interstitial.InterstitialAd;
import com.google.android.libraries.ads.mobile.sdk.interstitial.InterstitialAdEventCallback;
import com.google.android.libraries.ads.mobile.sdk.interstitial.InterstitialAdPreloader;
import com.google.android.libraries.ads.mobile.sdk.rewarded.RewardedAd;
import com.google.android.libraries.ads.mobile.sdk.rewarded.RewardedAdEventCallback;
import com.google.android.libraries.ads.mobile.sdk.rewarded.RewardedAdPreloader;
import com.google.android.libraries.ads.mobile.sdk.rewardedinterstitial.RewardedInterstitialAd;
import com.google.android.libraries.ads.mobile.sdk.rewardedinterstitial.RewardedInterstitialAdEventCallback;
import com.google.android.libraries.ads.mobile.sdk.rewardedinterstitial.RewardedInterstitialAdPreloader;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.HashSet;
import java.util.Set;

/** AdMob for the game. Called from client/autoload/Ads.gd, which decides when ads are shown. */
public class LudoAds extends GodotPlugin {
    private static final String REWARDED = "rewarded";
    private static final String INTERSTITIAL = "interstitial";
    private static final String BONUS = "rewarded_interstitial";

    private String appId = "";
    private String rewardedId = "";
    private String interstitialId = "";
    private String bonusId = "";
    private String bannerId = "";
    private AdView banner = null; // only touched on the main thread
    private boolean bannerWanted = false;
    private boolean loading = false;
    private volatile boolean ready = false;

    public LudoAds(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "LudoAds";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("ad_ready", String.class));
        signals.add(new SignalInfo("ad_reward"));
        signals.add(new SignalInfo("ad_closed", String.class));
        signals.add(new SignalInfo("banner_height", Integer.class)); // in pixels, 0 = none
        return signals;
    }

    /**
     * Google's consent form first, where it is required. Then ads are loaded ahead of time.
     * `ids` is data/ads.json. `fullScreen` is false for players who paid to see fewer ads.
     */
    @UsedByGodot
    public void start(String ids, boolean fullScreen) {
        try {
            JSONObject all = new JSONObject(ids);
            appId = all.getString("app_id");
            rewardedId = all.getString(REWARDED);
            interstitialId = fullScreen ? all.getString(INTERSTITIAL) : "";
            bonusId = fullScreen ? all.getString(BONUS) : "";
            bannerId = fullScreen ? all.getString("banner") : "";
        } catch (JSONException e) {
            return;
        }
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> consent().requestConsentInfoUpdate(activity,
                new ConsentRequestParameters.Builder().build(),
                () -> UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, error -> load()),
                error -> load()));
    }

    /** Loads ads if the player's choices allow it. They are kept from the last session if offline. */
    private synchronized void load() {
        if (loading || !consent().canRequestAds()) {
            return;
        }
        loading = true;
        new Thread(() -> {
            RequestConfiguration limits = new RequestConfiguration.Builder()
                    .setMaxAdContentRating(RequestConfiguration.MaxAdContentRating.MAX_AD_CONTENT_RATING_T)
                    .build();
            MobileAds.initialize(getContext(),
                    new InitializationConfig.Builder(appId).setRequestConfiguration(limits).build(),
                    status -> {
                        RewardedAdPreloader.start(rewardedId, configuration(rewardedId), new Watcher(REWARDED));
                        if (!interstitialId.isEmpty()) {
                            InterstitialAdPreloader.start(interstitialId, configuration(interstitialId), new Watcher(INTERSTITIAL));
                            RewardedInterstitialAdPreloader.start(bonusId, configuration(bonusId), new Watcher(BONUS));
                        }
                        ready = true;
                        onMain(this::placeBanner);
                    });
        }).start();
    }

    private static PreloadConfiguration configuration(String unit) {
        return new PreloadConfiguration(new AdRequest.Builder(unit).build());
    }

    @UsedByGodot
    public boolean isReady(String kind) {
        if (!ready) {
            return false;
        }
        switch (kind) {
            case REWARDED:
                return RewardedAdPreloader.isAdAvailable(rewardedId);
            case BONUS:
                return !bonusId.isEmpty() && RewardedInterstitialAdPreloader.isAdAvailable(bonusId);
            default:
                return !interstitialId.isEmpty() && InterstitialAdPreloader.isAdAvailable(interstitialId);
        }
    }

    /** Always ends with the signal ad_closed, also when the ad fails. */
    @UsedByGodot
    public void show(String kind) {
        Activity activity = getActivity();
        if (activity == null || !ready) {
            emitSignal("ad_closed", kind);
            return;
        }
        activity.runOnUiThread(() -> {
            if (kind.equals(REWARDED)) {
                showRewarded(activity);
            } else if (kind.equals(BONUS)) {
                showBonus(activity);
            } else {
                showInterstitial(activity);
            }
        });
    }

    private void showRewarded(Activity activity) {
        RewardedAd ad = RewardedAdPreloader.pollAd(rewardedId);
        if (ad == null) {
            emitSignal("ad_closed", REWARDED);
            return;
        }
        ad.setAdEventCallback(new RewardedAdEventCallback() {
            @Override
            public void onAdDismissedFullScreenContent() {
                emitSignal("ad_closed", REWARDED);
            }

            @Override
            public void onAdFailedToShowFullScreenContent(@NonNull FullScreenContentError error) {
                emitSignal("ad_closed", REWARDED);
            }
        });
        ad.show(activity, reward -> emitSignal("ad_reward"));
    }

    private void showBonus(Activity activity) {
        RewardedInterstitialAd ad = RewardedInterstitialAdPreloader.pollAd(bonusId);
        if (ad == null) {
            emitSignal("ad_closed", BONUS);
            return;
        }
        ad.setAdEventCallback(new RewardedInterstitialAdEventCallback() {
            @Override
            public void onAdDismissedFullScreenContent() {
                emitSignal("ad_closed", BONUS);
            }

            @Override
            public void onAdFailedToShowFullScreenContent(@NonNull FullScreenContentError error) {
                emitSignal("ad_closed", BONUS);
            }
        });
        ad.show(activity, reward -> emitSignal("ad_reward"));
    }

    private void showInterstitial(Activity activity) {
        InterstitialAd ad = InterstitialAdPreloader.pollAd(interstitialId);
        if (ad == null) {
            emitSignal("ad_closed", INTERSTITIAL);
            return;
        }
        ad.setAdEventCallback(new InterstitialAdEventCallback() {
            @Override
            public void onAdDismissedFullScreenContent() {
                emitSignal("ad_closed", INTERSTITIAL);
            }

            @Override
            public void onAdFailedToShowFullScreenContent(@NonNull FullScreenContentError error) {
                emitSignal("ad_closed", INTERSTITIAL);
            }
        });
        ad.show(activity);
    }

    // --- Banner at the bottom of the menus ---------------------------------------------------

    @UsedByGodot
    public void showBanner() {
        onMain(() -> {
            bannerWanted = true;
            placeBanner();
        });
    }

    @UsedByGodot
    public void hideBanner() {
        onMain(() -> {
            bannerWanted = false;
            removeBanner();
        });
    }

    /** A new one each time, because its width depends on how the phone is held. */
    private void placeBanner() {
        Activity activity = getActivity();
        if (activity == null || !ready || !bannerWanted || bannerId.isEmpty()) {
            return;
        }
        removeBanner();
        View window = activity.getWindow().getDecorView();
        int width = (int) (window.getWidth() / activity.getResources().getDisplayMetrics().density);
        AdSize size = AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(activity, width);
        AdView view = new AdView(activity);
        banner = view;
        activity.addContentView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL));
        view.loadAd(new BannerAdRequest.Builder(bannerId, size).build(), new AdLoadCallback<BannerAd>() {
            @Override
            public void onAdLoaded(@NonNull BannerAd ad) {
                onMain(() -> {
                    if (banner == view) {
                        emitSignal("banner_height", ad.getAdSize().getHeightInPixels(activity));
                    }
                });
            }

            @Override
            public void onAdFailedToLoad(@NonNull LoadAdError error) {
            }
        });
    }

    private void removeBanner() {
        if (banner == null) {
            return;
        }
        ((ViewGroup) banner.getParent()).removeView(banner);
        banner.destroy();
        banner = null;
        emitSignal("banner_height", 0);
    }

    private void onMain(Runnable what) {
        Activity activity = getActivity();
        if (activity != null) {
            activity.runOnUiThread(what);
        }
    }

    /** True where the law wants a button to change the ad choices later. */
    @UsedByGodot
    public boolean hasChoices() {
        return consent().getPrivacyOptionsRequirementStatus() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
    }

    @UsedByGodot
    public void showChoices() {
        Activity activity = getActivity();
        if (activity != null) {
            activity.runOnUiThread(() -> UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> load()));
        }
    }

    private ConsentInformation consent() {
        return UserMessagingPlatform.getConsentInformation(getContext());
    }

    private class Watcher implements PreloadCallback {
        private final String kind;

        Watcher(String kind) {
            this.kind = kind;
        }

        @Override
        public void onAdPreloaded(@NonNull String id, @NonNull ResponseInfo info) {
            emitSignal("ad_ready", kind);
        }

        @Override
        public void onAdsExhausted(@NonNull String id) {
        }

        @Override
        public void onAdFailedToPreload(@NonNull String id, @NonNull LoadAdError error) {
        }
    }
}

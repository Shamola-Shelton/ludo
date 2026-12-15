package com.ludoheist.firebase;

import android.app.Activity;

import androidx.annotation.NonNull;
import androidx.core.content.ContextCompat;
import androidx.credentials.ClearCredentialStateRequest;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.CustomCredential;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.exceptions.ClearCredentialException;
import androidx.credentials.exceptions.GetCredentialCancellationException;
import androidx.credentials.exceptions.GetCredentialException;

import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;
import com.revenuecat.purchases.CustomerInfo;
import com.revenuecat.purchases.ProductType;
import com.revenuecat.purchases.PurchaseParams;
import com.revenuecat.purchases.Purchases;
import com.revenuecat.purchases.PurchasesConfiguration;
import com.revenuecat.purchases.PurchasesError;
import com.revenuecat.purchases.PurchasesErrorCode;
import com.revenuecat.purchases.interfaces.GetStoreProductsCallback;
import com.revenuecat.purchases.interfaces.LogInCallback;
import com.revenuecat.purchases.interfaces.PurchaseCallback;
import com.revenuecat.purchases.interfaces.ReceiveCustomerInfoCallback;
import com.revenuecat.purchases.models.StoreProduct;
import com.revenuecat.purchases.models.StoreTransaction;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Signing in with Google and Google Play purchases (through RevenueCat). Called from
 * client/autoload/Store.gd. Nothing is trusted here: our server checks the sign-in and the payments.
 */
public class LudoShop extends GodotPlugin {
    private final Map<String, StoreProduct> products = new HashMap<>();

    public LudoShop(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "LudoShop";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("google_token", String.class)); // "" = failed, "cancelled"
        signals.add(new SignalInfo("prices", String.class)); // {"coins_500": "$0.99"}
        signals.add(new SignalInfo("purchase_ended", String.class, String.class)); // product, "ok", "cancelled", "pending", "owned" or "failed"
        signals.add(new SignalInfo("restored", Boolean.class));
        return signals;
    }

    // --- Google account --------------------------------------------------------------------

    @UsedByGodot
    public void signIn(String clientId) {
        Activity activity = getActivity();
        if (activity == null) {
            emitSignal("google_token", "");
            return;
        }
        GetCredentialRequest request = new GetCredentialRequest.Builder()
                .addCredentialOption(new GetSignInWithGoogleOption.Builder(clientId).build())
                .build();
        activity.runOnUiThread(() -> CredentialManager.create(activity).getCredentialAsync(
                activity, request, null, ContextCompat.getMainExecutor(activity),
                new CredentialManagerCallback<GetCredentialResponse, GetCredentialException>() {
                    @Override
                    public void onResult(GetCredentialResponse response) {
                        emitSignal("google_token", tokenOf(response));
                    }

                    @Override
                    public void onError(@NonNull GetCredentialException error) {
                        emitSignal("google_token", error instanceof GetCredentialCancellationException ? "cancelled" : "");
                    }
                }));
    }

    private static String tokenOf(GetCredentialResponse response) {
        if (response.getCredential() instanceof CustomCredential
                && response.getCredential().getType().equals(GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL)) {
            return GoogleIdTokenCredential.createFrom(response.getCredential().getData()).getIdToken();
        }
        return "";
    }

    /** Next time Google asks again which account to use. */
    @UsedByGodot
    public void signOut() {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        CredentialManager.create(activity).clearCredentialStateAsync(new ClearCredentialStateRequest(), null,
                ContextCompat.getMainExecutor(activity), new CredentialManagerCallback<Void, ClearCredentialException>() {
                    @Override
                    public void onResult(Void nothing) {
                    }

                    @Override
                    public void onError(@NonNull ClearCredentialException error) {
                    }
                });
    }

    // --- Purchases -------------------------------------------------------------------------

    /** `buyer` is an id made only for payments. Ends with the signal `prices`, if Google Play answers. */
    @UsedByGodot
    public void openShop(String key, String buyer, String ids) {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            if (!Purchases.isConfigured()) {
                Purchases.configure(new PurchasesConfiguration.Builder(activity.getApplicationContext(), key)
                        .appUserID(buyer)
                        .automaticDeviceIdentifierCollectionEnabled(false)
                        .build());
                loadPrices(ids);
            } else if (Purchases.getSharedInstance().getAppUserID().equals(buyer)) {
                loadPrices(ids);
            } else {
                Purchases.getSharedInstance().logIn(buyer, new LogInCallback() {
                    @Override
                    public void onReceived(@NonNull CustomerInfo info, boolean created) {
                        loadPrices(ids);
                    }

                    @Override
                    public void onError(@NonNull PurchasesError error) {
                    }
                });
            }
        });
    }

    private void loadPrices(String ids) {
        Purchases.getSharedInstance().getProducts(Arrays.asList(ids.split(",")), ProductType.INAPP, new GetStoreProductsCallback() {
            @Override
            public void onReceived(@NonNull List<StoreProduct> found) {
                JSONObject prices = new JSONObject();
                for (StoreProduct product : found) {
                    products.put(product.getId(), product);
                    try {
                        prices.put(product.getId(), product.getPrice().getFormatted());
                    } catch (JSONException e) {
                        // A text in a plain object can't fail
                    }
                }
                emitSignal("prices", prices.toString());
            }

            @Override
            public void onError(@NonNull PurchasesError error) {
            }
        });
    }

    @UsedByGodot
    public void buy(String id) {
        Activity activity = getActivity();
        if (activity == null) {
            emitSignal("purchase_ended", id, "failed");
            return;
        }
        activity.runOnUiThread(() -> {
            StoreProduct product = products.get(id);
            if (product == null) {
                emitSignal("purchase_ended", id, "failed");
                return;
            }
            Purchases.getSharedInstance().purchase(new PurchaseParams.Builder(activity, product).build(), new PurchaseCallback() {
                @Override
                public void onCompleted(@NonNull StoreTransaction transaction, @NonNull CustomerInfo info) {
                    emitSignal("purchase_ended", id, "ok");
                }

                @Override
                public void onError(@NonNull PurchasesError error, boolean cancelled) {
                    String result = "failed";
                    if (cancelled) {
                        result = "cancelled";
                    } else if (error.getCode() == PurchasesErrorCode.PaymentPendingError) {
                        result = "pending";
                    } else if (error.getCode() == PurchasesErrorCode.ProductAlreadyPurchasedError) {
                        result = "owned";
                    }
                    emitSignal("purchase_ended", id, result);
                }
            });
        });
    }

    /** Finds earlier purchases of this Google Play account, for example on a new phone. */
    @UsedByGodot
    public void restore() {
        if (!Purchases.isConfigured()) {
            emitSignal("restored", false);
            return;
        }
        Purchases.getSharedInstance().restorePurchases(new ReceiveCustomerInfoCallback() {
            @Override
            public void onReceived(@NonNull CustomerInfo info) {
                emitSignal("restored", true);
            }

            @Override
            public void onError(@NonNull PurchasesError error) {
                emitSignal("restored", false);
            }
        });
    }
}

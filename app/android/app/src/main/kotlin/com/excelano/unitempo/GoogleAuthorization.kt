// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

package com.excelano.unitempo

import android.accounts.Account
import android.app.Activity
import android.content.Intent
import android.content.IntentSender
import androidx.core.content.pm.PackageInfoCompat
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.auth.api.identity.RevokeAccessRequest
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.Scope
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class GoogleAuthorization(private val activity: Activity) {
    private val client get() = Identity.getAuthorizationClient(activity)
    private var pending: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var late: Map<String, String?>? = null
    private var dartListening = false

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "com.excelano.unitempo/google")
        channel!!
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(available())
                    "takeGrant" -> {
                        result.success(late)
                        late = null
                        dartListening = true
                    }
                    "authorize" -> if (call.argument<Boolean>("prompt") == true) {
                        GoogleApiAvailability.getInstance()
                            .makeGooglePlayServicesAvailable(activity)
                            .addOnSuccessListener { authorize(call, result) }
                            .addOnFailureListener {
                                val backedOut = it is ApiException &&
                                    it.statusCode == ConnectionResult.CANCELED
                                result.error(if (backedOut) "cancelled" else "failed", it.message, null)
                            }
                    } else {
                        authorize(call, result)
                    }
                    "clearToken" -> client
                        .clearToken(
                            ClearTokenRequest.builder()
                                .setToken(call.argument<String>("token")!!)
                                .build(),
                        )
                        .addOnSuccessListener { result.success(null) }
                        .addOnFailureListener { result.error("failed", it.message, null) }
                    "revoke" -> client
                        .revokeAccess(
                            RevokeAccessRequest.builder()
                                .setAccount(account(call.argument<String>("email")!!))
                                .setScopes(scopes(call))
                                .build(),
                        )
                        .addOnSuccessListener { result.success(null) }
                        .addOnFailureListener { result.error("failed", it.message, null) }
                    else -> result.notImplemented()
                }
            }
    }

    private fun authorize(call: MethodCall, result: MethodChannel.Result) {
        val email = call.argument<String>("email")
        val request = AuthorizationRequest.builder()
            .setRequestedScopes(scopes(call))
            .apply {
                if (email != null) {
                    setAccount(account(email))
                } else if (call.argument<Boolean>("prompt") == true) {
                    setPrompt(AuthorizationRequest.Prompt.SELECT_ACCOUNT)
                }
            }
            .build()
        client.authorize(request)
            .addOnSuccessListener { authorization ->
                if (!authorization.hasResolution()) {
                    result.success(grant(authorization))
                } else if (call.argument<Boolean>("prompt") != true) {
                    result.success(null)
                } else {
                    prompt(authorization, result)
                }
            }
            .addOnFailureListener {
                if (call.argument<Boolean>("prompt") == true && predatesAuthorization()) {
                    promptUpdate(result)
                } else {
                    result.error("failed", it.message, null)
                }
            }
    }

    /// Play services this old pass Google's availability check and then
    /// refuse the authorization call.
    private fun predatesAuthorization(): Boolean {
        val installed = activity.packageManager
            .getPackageInfo(GoogleApiAvailability.GOOGLE_PLAY_SERVICES_PACKAGE, 0)
        return PackageInfoCompat.getLongVersionCode(installed) < AUTHORIZATION_VERSION
    }

    private fun promptUpdate(result: MethodChannel.Result) {
        GoogleApiAvailability.getInstance()
            .getErrorDialog(
                activity,
                ConnectionResult.SERVICE_VERSION_UPDATE_REQUIRED,
                UPDATE_REQUEST_CODE,
            )
            ?.show()
        result.error("cancelled", null, null)
    }

    private fun prompt(authorization: AuthorizationResult, result: MethodChannel.Result) {
        pending?.error("cancelled", "replaced by a newer request", null)
        pending = result
        try {
            activity.startIntentSenderForResult(
                authorization.pendingIntent!!.intentSender,
                REQUEST_CODE,
                null,
                0,
                0,
                0,
                null,
            )
        } catch (e: IntentSender.SendIntentException) {
            pending = null
            result.error("failed", e.message, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending
        if (result == null) {
            if (resultCode == Activity.RESULT_OK) keepLate(data)
            return true
        }
        pending = null
        if (resultCode != Activity.RESULT_OK) {
            result.error("cancelled", null, null)
            return true
        }
        try {
            result.success(grant(client.getAuthorizationResultFromIntent(data)))
        } catch (e: ApiException) {
            result.error("failed", e.message, null)
        }
        return true
    }

    private fun keepLate(data: Intent?) {
        val grant = try {
            grant(client.getAuthorizationResultFromIntent(data))
        } catch (e: ApiException) {
            return
        }
        if (dartListening) {
            channel?.invokeMethod("grant", grant)
        } else {
            late = grant
        }
    }

    private fun available(): Boolean {
        val availability = GoogleApiAvailability.getInstance()
        val status = availability.isGooglePlayServicesAvailable(activity)
        return status == ConnectionResult.SUCCESS || availability.isUserResolvableError(status)
    }

    private fun grant(authorization: AuthorizationResult) = mapOf(
        "token" to authorization.accessToken,
        "account" to authorization.toGoogleSignInAccount()?.account?.name,
    )

    private fun account(email: String) = Account(email, "com.google")

    private fun scopes(call: MethodCall) =
        call.argument<List<String>>("scopes")!!.map { Scope(it) }

    private companion object {
        const val REQUEST_CODE = 0x6F0A
        const val UPDATE_REQUEST_CODE = 0x6F0B

        /// The first Play services of 2022, the year Google released the
        /// Authorization API.
        const val AUTHORIZATION_VERSION = 220_000_000L
    }
}

package app.tinystride.phone

import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

/** Asks for the fingerprint or face, or the phone's PIN, pattern or password. */
object Lock {
    /** True once the person is checked, or when the phone has no screen lock to check against. */
    suspend fun unlock(activity: Context, reason: String): Boolean {
        if (!activity.getSystemService(KeyguardManager::class.java).isDeviceSecure) return true
        return suspendCancellableCoroutine { done ->
            val cancel = CancellationSignal()
            done.invokeOnCancellation { cancel.cancel() }
            BiometricPrompt.Builder(activity).setTitle(reason)
                .setAllowedAuthenticators(Authenticators.BIOMETRIC_WEAK or Authenticators.DEVICE_CREDENTIAL)
                .build().authenticate(cancel, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) {
                        if (done.isActive) done.resume(true)
                    }
                    override fun onAuthenticationError(code: Int, message: CharSequence?) {
                        if (done.isActive) done.resume(false)
                    }
                })
        }
    }
}

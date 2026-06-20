package com.ghostkey.ghostkey

import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

// FlutterFragmentActivity is required by `local_auth` for biometric prompts and
// by androidx BiometricPrompt (which we use to gate the vault-key unwrap).
// FLAG_SECURE prevents screenshots and excludes the app from the recents thumbnail.
class MainActivity : FlutterFragmentActivity() {

    private val securityChannel = "ghostkey/security"

    // Android Keystore RSA key used to wrap the vault key. The private half is
    // marked setUserAuthenticationRequired(true), so the OS only allows a
    // decrypt operation through a successful BiometricPrompt bound to it.
    private val keyAlias = "ghostkey_bio_kek_v1"
    private val androidKeyStore = "AndroidKeyStore"
    private val rsaTransform = "RSA/ECB/OAEPWithSHA-256AndMGF1Padding"

    override fun onCreate(savedInstanceState: Bundle?) {
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isDeveloperModeEnabled" -> result.success(isDeveloperModeEnabled())
                    "isAdbEnabled" -> result.success(isAdbEnabled())
                    "biometricKeyAvailable" -> result.success(isBiometricKeyAvailable())
                    "wrapKey" -> wrapKey(call, result)
                    "unwrapKey" -> unwrapKey(call, result)
                    "clearBiometricKey" -> clearBiometricKey(result)
                    else -> result.notImplemented()
                }
            }
    }

    // ----- developer-mode probes (unchanged) -----

    private fun isDeveloperModeEnabled(): Boolean = try {
        Settings.Global.getInt(
            contentResolver,
            Settings.Global.DEVELOPMENT_SETTINGS_ENABLED,
            0
        ) == 1
    } catch (_: Throwable) {
        false
    }

    private fun isAdbEnabled(): Boolean = try {
        Settings.Global.getInt(
            contentResolver,
            Settings.Global.ADB_ENABLED,
            0
        ) == 1
    } catch (_: Throwable) {
        false
    }

    // ----- hardware-backed biometric key wrapping -----

    private fun isBiometricKeyAvailable(): Boolean =
        BiometricManager.from(this)
            .canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS

    // Android Keystore's RSA-OAEP implementation always uses SHA-1 for MGF1
    // regardless of the digest you ask for. Pass an explicit OAEP spec with
    // MGF1-SHA1 so encrypt (here) and decrypt (in the keystore) agree, otherwise
    // doFinal throws on decrypt. This is a long-standing AndroidKeyStore quirk.
    private fun oaepSpec(): OAEPParameterSpec =
        OAEPParameterSpec(
            "SHA-256",
            "MGF1",
            MGF1ParameterSpec.SHA1,
            PSource.PSpecified.DEFAULT
        )

    private fun ensureKeyPair() {
        val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
        if (ks.containsAlias(keyAlias)) return
        val builder = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
            .setKeySize(2048)
            // Require a fresh biometric for every private-key (decrypt) use, and
            // invalidate the key entirely if biometrics are re-enrolled.
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(
                0,
                KeyProperties.AUTH_BIOMETRIC_STRONG
            )
        }
        val kpg = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_RSA,
            androidKeyStore
        )
        kpg.initialize(builder.build())
        kpg.generateKeyPair()
    }

    private fun wrapKey(call: MethodCall, result: MethodChannel.Result) {
        val keyBytes = call.argument<ByteArray>("key")
        if (keyBytes == null) {
            result.error("bad_args", "missing key", null)
            return
        }
        try {
            ensureKeyPair()
            val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
            val publicKey = ks.getCertificate(keyAlias).publicKey
            // Re-import the public key as an unrestricted key so that ENCRYPT
            // does not demand user authentication (only the private key is gated).
            val unrestricted = KeyFactory.getInstance(publicKey.algorithm)
                .generatePublic(X509EncodedKeySpec(publicKey.encoded))
            val cipher = Cipher.getInstance(rsaTransform)
            cipher.init(Cipher.ENCRYPT_MODE, unrestricted, oaepSpec())
            val ct = cipher.doFinal(keyBytes)
            result.success(Base64.encodeToString(ct, Base64.NO_WRAP))
        } catch (e: Exception) {
            result.error("wrap_failed", e.message, null)
        }
    }

    private fun unwrapKey(call: MethodCall, result: MethodChannel.Result) {
        val wrapped = call.argument<String>("wrapped")
        if (wrapped == null) {
            result.error("bad_args", "missing wrapped", null)
            return
        }
        val ct = Base64.decode(wrapped, Base64.NO_WRAP)
        val cipher: Cipher
        try {
            val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
            val privateKey = ks.getKey(keyAlias, null) as? PrivateKey
            if (privateKey == null) {
                result.error("no_key", "biometric key missing", null)
                return
            }
            cipher = Cipher.getInstance(rsaTransform)
            cipher.init(Cipher.DECRYPT_MODE, privateKey, oaepSpec())
        } catch (e: KeyPermanentlyInvalidatedException) {
            // Biometrics were re-enrolled — the key is gone for good.
            result.error("key_invalidated", e.message, null)
            return
        } catch (e: Exception) {
            result.error("unwrap_failed", e.message, null)
            return
        }

        val executor = ContextCompat.getMainExecutor(this)
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(
                authResult: BiometricPrompt.AuthenticationResult
            ) {
                try {
                    val authedCipher = authResult.cryptoObject?.cipher
                    if (authedCipher == null) {
                        result.error("no_cipher", "crypto object missing", null)
                        return
                    }
                    result.success(authedCipher.doFinal(ct))
                } catch (e: Exception) {
                    result.error("unwrap_failed", e.message, null)
                }
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                result.error("auth_error", errString.toString(), errorCode)
            }
            // onAuthenticationFailed (single non-match): prompt stays up; ignore.
        }

        val prompt = BiometricPrompt(this, executor, callback)
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Unlock GhostKey")
            .setSubtitle("Authenticate to decrypt your vault key")
            .setNegativeButtonText("Cancel")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private fun clearBiometricKey(result: MethodChannel.Result) {
        try {
            val ks = KeyStore.getInstance(androidKeyStore).apply { load(null) }
            if (ks.containsAlias(keyAlias)) ks.deleteEntry(keyAlias)
            result.success(null)
        } catch (e: Exception) {
            result.error("clear_failed", e.message, null)
        }
    }
}

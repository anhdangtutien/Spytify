package stream.spytify.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Khóa 32 byte để lõi mã hóa phiên đăng nhập. Chỉ bản đã bọc bằng Android
 * Keystore nằm trên đĩa. Trả về null khi máy không dùng được Keystore.
 */
internal object MasterKey {
    private const val ALIAS = "spytify-master-key"
    private const val PREFS = "secure"
    private const val WRAPPED = "wrapped_key"
    private const val CIPHER = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12

    fun load(context: Context): ByteArray? =
        try {
            // Khóa cũ hỏng thì tạo khóa mới, người dùng đăng nhập lại một lần.
            runCatching { unwrap(context) }.getOrNull() ?: create(context)
        } catch (e: Exception) {
            Log.w("Spytify", "Keystore is not available", e)
            null
        }

    private fun keystoreKey(): SecretKey? =
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.getKey(ALIAS, null) as? SecretKey

    private fun unwrap(context: Context): ByteArray? {
        val stored = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(WRAPPED, null)
        val wrapped = Base64.decode(stored ?: return null, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(
            Cipher.DECRYPT_MODE,
            keystoreKey() ?: return null,
            GCMParameterSpec(128, wrapped, 0, IV_BYTES),
        )
        return cipher.doFinal(wrapped, IV_BYTES, wrapped.size - IV_BYTES)
    }

    private fun create(context: Context): ByteArray? {
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, generator.generateKey())
        val key = ByteArray(32).also(SecureRandom()::nextBytes)
        val wrapped = cipher.iv + cipher.doFinal(key)
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(WRAPPED, Base64.encodeToString(wrapped, Base64.NO_WRAP))
            .commit()
        return key.takeIf { saved }
    }
}

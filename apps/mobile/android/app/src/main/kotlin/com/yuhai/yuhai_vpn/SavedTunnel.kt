package com.yuhai.yuhai_vpn

import android.content.Context
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 正连着哪条线路。连上时记下，用户断开就删。
 *
 * 手机自带的清理、内存不够、App 自己崩了，主进程都会一下子没了，VPN 跟着断。系统过一两秒会把 VPN 服务
 * 重新叫起来，可那时没有界面，登录凭证也不在手上，只能靠这一份连回去。
 * 配置里有线路的钥匙，用系统钥匙库里的密钥加密以后才存，那把密钥拿不出这台手机。
 */
internal class SavedTunnel(val identity: String, val line: String, val place: String, val since: Long, val config: String) {
    fun write(): String = JSONObject().put("v", 1).put("identity", identity).put("line", line).put("place", place)
        .put("since", since).put("config", config).toString()

    companion object {
        private const val PREFS = "yuhai.tunnel"
        private const val ALIAS = "yuhai.tunnel"
        /** 连着这么多次都没连回去，就不再试了，免得在后台反复折腾。 */
        private const val TRIES = 3

        fun read(text: String): SavedTunnel? = try {
            val o = JSONObject(text)
            val identity = o.getString("identity")
            val config = o.getString("config")
            if (o.getInt("v") != 1 || !WireGuardPolicy.identity(identity) || config.isEmpty()) null
            else SavedTunnel(identity, o.getString("line"), o.getString("place"), o.getLong("since"), config)
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t)
            null
        }

        private fun prefs(context: Context) = context.getSharedPreferences(PREFS, 0)
        /** 手机重启过、App 更新过，这个就变。 */
        private fun stamp(context: Context) = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)
            .toString() + "." + context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime

        fun save(context: Context, tunnel: SavedTunnel) {
            try {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key(true)) }
                val sealed = cipher.iv + cipher.doFinal(tunnel.write().toByteArray())
                prefs(context).edit().putString("sealed", Base64.encodeToString(sealed, Base64.NO_WRAP))
                    .putString("stamp", stamp(context)).putInt("tries", 0).commit()
            } catch (t: Throwable) {
                NativeFailures.rethrowIfFatal(t)
                clear(context) // 存不了新的，旧的也不能留着：不然会连回上一条
            }
        }

        fun clear(context: Context) {
            prefs(context).edit().remove("sealed").remove("stamp").remove("tries").commit()
        }

        fun exists(context: Context) = prefs(context).contains("sealed")

        /** 取出来去连。没有、打不开、试过几次都没连上，返回 null，并且不再留着。 */
        fun take(context: Context): SavedTunnel? {
            val prefs = prefs(context)
            val tries = prefs.getInt("tries", 0)
            val tunnel = if (tries < TRIES) prefs.getString("sealed", null)?.let { open(it) } else null
            if (tunnel == null) clear(context) else prefs.edit().putInt("tries", tries + 1).commit()
            return tunnel
        }

        /** 连回去了，确实通。 */
        fun settled(context: Context) {
            if (prefs(context).getInt("tries", 0) != 0) prefs(context).edit().putInt("tries", 0).apply()
        }

        /** 连着的时候进程没了，VPN 也没有自己回来。只报一次；手机重启过、App 刚更新过的不算，用户自己知道。 */
        fun lost(context: Context): Boolean {
            if (!exists(context)) return false
            val same = prefs(context).getString("stamp", null) == stamp(context)
            clear(context)
            return same
        }

        /** 断网保护开没开也记着：没有界面的时候，没有人来告诉我们。 */
        var Context.protect: Boolean
            get() = prefs(this).getBoolean("protect", true)
            set(value) { prefs(this).edit().putBoolean("protect", value).apply() }

        private fun open(sealed: String): SavedTunnel? = try {
            val bytes = Base64.decode(sealed, Base64.NO_WRAP)
            require(bytes.size > 28)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
            read(String(cipher.doFinal(bytes.copyOfRange(12, bytes.size))))
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t)
            null
        }

        private fun key(create: Boolean): SecretKey {
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
            check(create)
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            }.generateKey()
        }
    }
}

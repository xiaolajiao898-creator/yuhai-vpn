package com.yuhai.yuhai_vpn

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.VpnService
import android.provider.Settings
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.wireguard.crypto.Key
import com.wireguard.crypto.KeyPair
import com.yuhai.yuhai_vpn.SavedTunnel.Companion.protect
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.InetSocketAddress
import java.net.Socket
import java.security.KeyStore
import java.security.MessageDigest
import java.time.Instant
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 连接、断开、断网保护的总入口。WireGuard 线路（connect）和出口线路（connectXray）只是来的资料不同，
 * 校验完都变成一份内核配置，后面走同一条路：同一个接口、同一种「真的上得了网才算连上」的检查。
 * 共用一个代次计数与单线程执行器，不会同时存在两条隧道。
 * WireGuard 的私钥只交给内核，不出现在事件和日志里。
 *
 * 生命周期：通道按进程只有一个（[attach]），隧道状态不随 Activity 销毁而丢失。
 * Activity 销毁（例如从最近任务划掉）只调用 [detach] 解除界面绑定，不断开隧道；
 * 重新打开后由新的 Activity 再 [attach]，新界面调一次 adopt，把还在跑的隧道接过去：线路、时长、流量都接着显示。
 */
class WireGuardChannel private constructor(private val appContext: Context) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    companion object {
        const val PERMISSION_REQUEST = 23071
        private const val NOTICE_REQUEST = 23072
        private val LINE = Regex("^[A-Za-z0-9_-]{1,40}$")
        private val TELEGRAM_USER = Regex("^[A-Za-z][A-Za-z0-9_]{4,31}$")
        @Volatile private var shared: WireGuardChannel? = null

        private fun get(context: Context): WireGuardChannel = synchronized(this) {
            shared ?: WireGuardChannel(context.applicationContext).also { shared = it }
        }

        /** 取得进程内唯一的通道并绑定到当前 Activity（主线程调用）。 */
        fun attach(activity: Activity): WireGuardChannel = get(activity).also { it.bind(activity) }

        /** 通知栏上点了「断开」。界面不一定开着，所以这里自己断干净，再告诉界面一声。 */
        fun stopFromNotice(context: Context) { get(context).stopByUser() }

        /** 系统自己把 VPN 服务叫了起来，这时没有界面。[always]：「始终开启 VPN」是开着的。 */
        fun resume(service: XrayVpnService, always: Boolean) { get(service).let { it.later { it.resume(service, always) } } }
    }

    /** 哪条线路：编号给重新打开的界面认，地名写在通知栏上。 */
    private class Line(val id: String, val place: String)
    /** 界面说接下来要连的（只在主线程用），连的时候才变成 [line]。 */
    private var next: Line? = null
    private var line: Line? = null
    /** 内核现在用的配置，连上以后记进 [SavedTunnel]。 */
    private var config: String? = null
    /** 仅用于申请 VPN 权限（startActivityForResult）；界面不在时为 null。 */
    @Volatile private var activity: Activity? = null
    private var bound = false
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val probes = Executors.newFixedThreadPool(4)
    /** 经线路的检查单独用一组线程：线路死了，一次能卡十几秒，别把上面测延迟、查域名的也堵住。 */
    private val checks = Executors.newFixedThreadPool(4)
    private val generation = AtomicLong(0)
    @Volatile private var sink: EventChannel.EventSink? = null
    private var permission: MethodChannel.Result? = null
    private var permissionInFlight = false
    @Volatile private var identity: String? = null
    private var startedAt = 0L
    private var lastMono = 0L
    private var lastRx = 0L
    private var lastTx = 0L
    @Volatile private var connected = false
    @Volatile private var disposed = false
    /** 应该有一条隧道（内核在跑，或刚刚没了）。 */
    private var up = false
    private var samples = 0
    /** 经线路连着几次没有回应。界面来问的、这里自己查的都算，只在 executor 上用。 */
    private var silent = 0
    private val networkEpoch = AtomicLong(0)
    /** 手机现在用的物理网络（Wi-Fi 或移动数据），没有网时为 null。 */
    @Volatile private var physical: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    init {
        // 被系统或其他 VPN 应用接管：如实报告，不自动抢回。
        XrayTunnel.onRevoked = {
            if (!disposed) try {
                executor.execute {
                    val gen = generation.get(); val id = identity
                    // 黑洞接口（断网保护）也由 XrayVpnService 承载：它被系统收回时同样要如实报告，
                    // 否则界面还会说「已保护」。
                    if ((up || XrayTunnel.holding) && id != null) { try { stop() } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }; event(gen, id, mapOf("type" to "error", "code" to "VPN_REVOKED")) }
                }
            } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) } // 执行器已关闭（页面已销毁）：隧道已随之停止
        }
        watchNetwork()
    }

    /**
     * 只在「当前使用的物理网络」换了一个（Wi-Fi ↔ 移动数据、换了 Wi-Fi）时加一。
     * - 不数 VPN 网络：拿它计数会把自己的重连当成「网络变了」，重连完又触发重连。
     * - 不数后台网络：很多手机在 Wi-Fi 下仍保持移动数据在线，它的抖动不代表用户换了网络。
     * Android 12 起用 registerBestMatchingNetworkCallback（请求默认带 NOT_VPN，跟的是系统选中的
     * 物理网络）；更早的版本用本应用的默认网络回调并跳过 VPN（本应用不进自己的隧道，看到的就是
     * 物理网络）。回调都在主线程。
     */
    private fun watchNetwork() {
        try {
            val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                    if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return
                    if (network != physical) { physical = network; networkEpoch.incrementAndGet() }
                }
                override fun onLost(network: Network) {
                    if (network == physical) { physical = null; networkEpoch.incrementAndGet() }
                }
            }
            networkCallback = callback
            if (Build.VERSION.SDK_INT >= 31) {
                val request = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build()
                cm.registerBestMatchingNetworkCallback(request, callback, main)
            } else {
                cm.registerDefaultNetworkCallback(callback, main)
            }
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }
    /** 只在要取消的确实是当前监听者时才清空（旧界面的取消可能晚于新界面的监听）。 */
    fun cancelSink(events: EventChannel.EventSink?) { if (events != null && sink === events) sink = null }

    private fun bind(next: Activity) {
        if (bound && activity !== next) {
            // 新的界面（新的 Dart 引擎）从头计代次；旧引擎的在途结果因代次/身份不符而被丢弃。
            generation.set(0)
        }
        activity = next; bound = true
    }

    /**
     * Activity 销毁时只解除界面绑定：清掉事件监听、结束等待中的权限请求。
     * 不停止隧道，不关闭执行器——VPN 由系统 VpnService 承载，应当在界面关闭后继续工作。
     */
    fun detach(old: Activity) {
        if (activity !== old) return
        activity = null; sink = null
        permission?.success(false); permission = null; permissionInFlight = false
    }
    private fun success(result: MethodChannel.Result, value: Any?) = main.post { result.success(value) }
    private fun failure(result: MethodChannel.Result, code: String) = main.post { result.error(code, "VPN operation failed", null) }
    private fun event(gen: Long, id: String, values: Map<String, Any>) = main.post {
        if (!disposed && gen == generation.get() && id == identity) sink?.success(values + mapOf("generation" to gen, "identity" to id))
    }
    private fun validIdentity(id: String) = WireGuardPolicy.identity(id)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) { failure(result,"ENGINE_UNAVAILABLE"); return }
        when (call.method) {
            "prepare" -> {
                if (permissionInFlight) { failure(result,"PERMISSION_DENIED"); return }
                val host = activity
                val intent = VpnService.prepare(appContext)
                if (intent == null) result.success(true) else if (host == null) failure(result,"PERMISSION_DENIED") else {
                    permission = result; permissionInFlight = true
                    try { host.startActivityForResult(intent, PERMISSION_REQUEST) }
                    catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); permission = null; permissionInFlight = false; failure(result,"PERMISSION_DENIED") }
                }
            }
            "publicKey" -> {
                val id = call.argument<String>("identity") ?: ""
                if (!validIdentity(id)) { failure(result,"CONNECT_FAILED"); return }
                executor.execute { try { success(result,keyPair(id).publicKey.toBase64()) } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); failure(result, NativeFailures.code(t)) } }
            }
            "connect" -> {
                val gen = WireGuardPolicy.integer(call.argument<Any>("generation")) ?: -1
                if (gen <= generation.get()) { failure(result,"CONNECT_FAILED"); return }
                generation.set(gen)
                val to = next
                executor.execute { connect(call, result, gen, to) }
            }
            "connectXray" -> {
                val gen = WireGuardPolicy.integer(call.argument<Any>("generation")) ?: -1
                if (gen <= generation.get()) { failure(result,"CONNECT_FAILED"); return }
                generation.set(gen)
                val to = next
                executor.execute { connectXray(call, result, gen, to) }
            }
            // 接下来要连的是哪条线路，紧跟着就会来 connect。
            "describe" -> {
                val id = call.argument<String>("line") ?: ""
                val place = call.argument<String>("place") ?: ""
                next = if (LINE.matches(id) && place.length <= 40) Line(id, place) else null
                result.success(null)
            }
            "disconnect" -> {
                val gen = WireGuardPolicy.integer(call.argument<Any>("generation")) ?: -1
                if (gen <= generation.get()) { failure(result,"DISCONNECT_FAILED"); return }
                generation.set(gen) // invalidate an in-flight connection immediately
                permission?.success(false); permission = null
                executor.execute {
                    try { stop(); identity = null; success(result,null) } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); failure(result,"DISCONNECT_FAILED") }
                }
            }
            "probe" -> {
                val host=call.argument<String>("host") ?: ""
                val port=call.argument<Number>("port")?.toInt() ?: 0
                val timeout=call.argument<Number>("timeoutMs")?.toInt() ?: 2000
                if (!WireGuardPolicy.host(host) || port !in 1..65535 || timeout !in 1..5000) { result.success(null); return }
                probes.execute { val start=SystemClock.elapsedRealtime(); try { Socket().use { it.connect(InetSocketAddress(host,port),timeout) };success(result,SystemClock.elapsedRealtime()-start) } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); success(result,null) } }
            }
            "setLeakProtect" -> {
                XrayTunnel.leakProtect = call.argument<Boolean>("enabled") == true
                appContext.protect = XrayTunnel.leakProtect
                result.success(null)
            }
            "probeTunnel" -> {
                val gen = generation.get()
                checks.execute {
                    val ms = if (XrayTunnel.running) XrayTunnel.probe() else null
                    checked(gen, ms != null)
                    success(result, ms)
                }
            }
            "holdTraffic" -> executor.execute {
                try { success(result, holdNow()) }
                catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); success(result, false) }
            }
            // 界面重新打开（新的 Dart 引擎）时调一次：隧道或黑洞可能在界面关闭期间仍在。把它接到新界面的代次上，
            // 之后的流量、掉线、连上都照样报给新界面。
            "adopt" -> {
                val gen = WireGuardPolicy.integer(call.argument<Any>("generation")) ?: -1
                if (gen <= generation.get()) { result.success(null); return }
                generation.set(gen)
                executor.execute { adopt(result, gen) }
            }
            "activeState" -> executor.execute {
                try {
                    val running = up && XrayTunnel.running
                    success(result, mapOf(
                        "tunnel" to running,
                        "connected" to (running && connected),
                        "held" to (!running && XrayTunnel.holding)))
                } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); success(result, null) }
            }
            "releaseTraffic" -> executor.execute {
                try { stop(); identity = null; success(result, null) }
                catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); failure(result, "DISCONNECT_FAILED") }
            }
            "networkEpoch" -> result.success(networkEpoch.get())
            "lockdownState" -> {
                val svc = XrayTunnel.serviceOrNull()
                if (svc == null) {
                    result.success(mapOf("running" to false, "alwaysOn" to false, "lockdown" to false))
                } else {
                    // VpnService.isAlwaysOn / isLockdownEnabled 都是 API 29 才有；更早的系统读不到，按 false 报。
                    val alwaysOn = Build.VERSION.SDK_INT >= 29 && svc.isAlwaysOn
                    val lockdown = Build.VERSION.SDK_INT >= 29 && svc.isLockdownEnabled
                    result.success(mapOf("running" to true, "alwaysOn" to alwaysOn, "lockdown" to lockdown))
                }
            }
            "openVpnSettings" -> result.success(launch(Intent(Settings.ACTION_VPN_SETTINGS)))
            // 省电策略、自启动都在系统的应用信息页里。
            "openAppSettings" -> result.success(launch(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", appContext.packageName, null))))
            // 客服入口。只收用户名、自己拼地址，不接受任意链接，免得被拿来打开别的东西。
            "openTelegram" -> {
                val user = call.argument<String>("user") ?: ""
                result.success(TELEGRAM_USER.matches(user) &&
                    (view("tg://resolve?domain=$user") || view("https://t.me/$user")))
            }
            else -> result.notImplemented()
        }
    }
    /** 交给能打开这个地址的 App；一个都没有时返回 false。 */
    private fun view(address: String) = launch(Intent(Intent.ACTION_VIEW, Uri.parse(address)))
    private fun launch(intent: Intent): Boolean = try {
        val host = activity
        if (host != null) host.startActivity(intent)
        else appContext.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (t: Throwable) {
        NativeFailures.rethrowIfFatal(t)
        false
    }

    private fun adopt(result: MethodChannel.Result, gen: Long) {
        try {
            val running = up && XrayTunnel.running
            val id = identity
            success(result, mapOf(
                "tunnel" to running,
                "connected" to (running && connected),
                "held" to (!running && XrayTunnel.holding),
                "lost" to (!up && !XrayTunnel.holding && SavedTunnel.lost(appContext)),
                "identity" to id,
                "line" to line?.id,
                "since" to startedAt))
            if (!running || id == null) return
            if (!connected) confirm(gen, id)
            main.postDelayed({ sample(gen, id) }, 1000)
        } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); success(result, null) }
    }

    private fun stopByUser() {
        try {
            executor.execute {
                try { stop(); identity = null } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
                main.post { sink?.success(mapOf("type" to "stopped")) }
            }
        } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
    }

    /** 通知栏那一条写成现在的样子。没在连的时候服务也不在，不用管。 */
    private fun notice(state: Notice.State) {
        val service = XrayTunnel.serviceOrNull() ?: return
        Notice.show(service, state, line?.place ?: "", startedAt)
    }

    /** 经线路查过一次。连着两次没有回应，通知栏就不再说「已连接」；通了再改回来。重连由界面来做。 */
    private fun checked(gen: Long, ok: Boolean) = later {
        if (gen != generation.get() || !up || !connected) return@later
        val before = silent
        silent = if (ok) 0 else before + 1
        if (ok) SavedTunnel.settled(appContext)
        when {
            ok -> if (before >= 2) notice(Notice.State.CONNECTED)
            // 界面不在，没有人来重连。保护没开的话，不能让手机一直上不了网：放回自己的网络，并且说一声。
            silent >= 3 && sink == null && !XrayTunnel.leakProtect && physical != null -> {
                val place = line?.place ?: ""
                stop()
                Notice.gone(appContext, place)
            }
            silent >= 2 -> notice(if (physical == null) Notice.State.OFFLINE else Notice.State.SILENT)
        }
    }

    /** 安卓 13 起，发通知要用户同意。头一次连上以后问一次；不同意也照样连，只是通知栏里看不到。 */
    private fun askNotice() {
        if (Build.VERSION.SDK_INT < 33) return
        val host = activity ?: return
        if (host.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val prefs = appContext.getSharedPreferences("yuhai.notice", 0)
        if (prefs.getBoolean("asked", false)) return
        prefs.edit().putBoolean("asked", true).apply()
        host.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTICE_REQUEST)
    }

    /** 刚同意：同意之前挂上的那一条不会自己冒出来，再挂一次。 */
    fun onPermissionsResult(requestCode: Int) {
        if (requestCode == NOTICE_REQUEST) later { if (up) notice(if (connected) Notice.State.CONNECTED else Notice.State.CONNECTING) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        permission?.success(resultCode == Activity.RESULT_OK); permission = null; permissionInFlight = false; return true
    }
    private fun stop() {
        connected = false
        up = false
        line = null
        config = null
        SavedTunnel.clear(appContext) // 先删，再断：断到一半进程没了，也不会自己又连回去
        XrayTunnel.stop(appContext)
    }
    /** 拦住其他应用的流量：停内核，留下没人读的接口。 */
    private fun holdNow(): Boolean {
        connected = false
        up = false
        val held = XrayTunnel.hold(appContext)
        // 换线路、重连多半一两秒就好，拦得久了通知栏才改口。
        if (held) main.postDelayed({ later { if (XrayTunnel.holding) notice(Notice.State.HELD) } }, 1500)
        return held
    }
    /** 出了问题：保护开着就拦住，没开就放回手机自己的网络。用户点断开才一定走 stop。 */
    private fun giveUp() {
        try { if (XrayTunnel.leakProtect) holdNow() else stop() }
        catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
    }

    /**
     * 主进程没了（系统清后台、App 崩了），过一会儿系统又把服务叫起来：断之前连着的，自己连回去。
     * 没有界面，连不上也没有人来重连，所以不设期限：内核一直开着，网络和线路好了自然就通，通知栏照实写。
     */
    private fun resume(service: XrayVpnService, always: Boolean) {
        if (up || XrayTunnel.holding) return // 界面先打开了，已经在连
        val had = SavedTunnel.exists(appContext)
        val saved = SavedTunnel.take(appContext)
        if (saved == null) {
            // 连接资料要登录才拿得到，这里连不了。开着「始终开启 VPN」的话，手机这时可能上不了网，得告诉用户点开 App。
            if (always) Notice.show(service, Notice.State.IDLE, "", 0) else stop()
            if (had && !always) Notice.gone(appContext, "")
            return
        }
        if (VpnService.prepare(appContext) != null) { stop(); return } // 这会儿换成别家的 VPN 了，不去抢
        XrayTunnel.leakProtect = appContext.protect
        val gen = generation.get()
        begin(saved.identity, Line(saved.line, saved.place), saved.since)
        config = saved.config
        connected = true
        silent = 2 // 还没有查过，先不说「已连接」
        notice(Notice.State.CONNECTING)
        try {
            XrayTunnel.start(appContext, saved.config)
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t)
            giveUp()
            if (!XrayTunnel.leakProtect) Notice.gone(appContext, saved.place)
            return
        }
        checks.execute {
            var ok = false
            for (i in 1..5) {
                if (gen != generation.get()) return@execute
                ok = XrayTunnel.probe() != null
                if (ok) break
                SystemClock.sleep(1500)
            }
            checked(gen, ok)
        }
        main.postDelayed({ sample(gen, saved.identity) }, 1000)
    }

    /** 从头开始记一条新的隧道。 */
    private fun begin(id: String, to: Line?, since: Long) {
        identity = id; line = to; startedAt = since
        lastMono = SystemClock.elapsedRealtime(); lastRx = 0; lastTx = 0; samples = 0; silent = 0
        up = true
    }

    /** 一份校验过的连接资料。[config] 等旧隧道停下以后才算，里面要查服务器的域名。 */
    private class Ready(val identity: String, val expires: Long, val config: () -> String)

    private fun connect(call: MethodCall, result: MethodChannel.Result, gen: Long, to: Line?) = open(result, gen, to, "CONNECT_FAILED") {
        val profile = WireGuardPolicy.parse(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), System.currentTimeMillis())
        val server = Key.fromBase64(profile.publicKey)
        val pair = profile.issuedPrivateKey?.let { KeyPair(Key.fromBase64(it)) } ?: keyPair(profile.identity)
        require(server != pair.publicKey)
        Ready(profile.identity, profile.expires) {
            // 没有网的时候查域名会卡很久，最多等 8 秒，别让「断开」也跟着卡住。
            val address = probes.submit(Callable { WireGuardPolicy.resolve(profile.endpoint) }).get(8, TimeUnit.SECONDS)
            WireGuardPolicy.coreConfig(profile, pair.privateKey.toBase64(), address)
        }
    }

    private fun connectXray(call: MethodCall, result: MethodChannel.Result, gen: Long, to: Line?) = open(result, gen, to, "PROFILE_INVALID") {
        val profile = XrayPolicy.parse(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), System.currentTimeMillis())
        Ready(profile.identity, profile.expires) { profile.config }
    }

    private fun open(result: MethodChannel.Result, gen: Long, to: Line?, invalid: String, read: () -> Ready) {
        try {
            if (gen != generation.get()) { failure(result, "CONNECT_FAILED"); return }
            val ready = try { read() }
                catch (t: Throwable) { NativeFailures.rethrowIfFatal(t); failure(result, invalid); return }
            if (VpnService.prepare(appContext) != null) { failure(result, "PERMISSION_DENIED"); return }
            // 保护开着时先拦住流量再换：接口一直不关，中间没有空档。
            if (XrayTunnel.leakProtect) holdNow() else stop()
            if (gen != generation.get()) { failure(result, "CONNECT_FAILED"); return }
            if (ready.expires <= System.currentTimeMillis()) { failure(result, "PROFILE_EXPIRED"); return }
            val id = ready.identity
            begin(id, to, System.currentTimeMillis())
            event(gen, id, mapOf("type" to "status", "status" to "connecting"))
            config = ready.config()
            XrayTunnel.start(appContext, config!!)
            if (gen != generation.get()) { stop(); failure(result, "CONNECT_FAILED"); return }
            notice(Notice.State.CONNECTING)
            success(result, null)
            confirm(gen, id)
            main.postDelayed({ sample(gen, id) }, 1000)
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t)
            giveUp()
            failure(result, NativeFailures.code(t))
        }
    }

    /** 「已连通」只在经线路的真实 HTTPS 请求成功后才上报；25 秒内不成功即断开并报超时。 */
    private fun confirm(gen: Long, id: String) = try { checks.execute {
            val deadline = SystemClock.elapsedRealtime() + 25000
            var ok = false
            while (!disposed && gen == generation.get() && SystemClock.elapsedRealtime() < deadline) {
                if (XrayTunnel.probe() != null) {
                    // 内核通了，再等系统把别的应用切进来，这时说「已连接」才是真的。认不出来也不一直等。
                    SystemVpn.await(appContext, XrayTunnel.ADDRESS, 3000)
                    ok = true
                    break
                }
                SystemClock.sleep(1500)
            }
            later {
                if (disposed || gen != generation.get() || !up) return@later
                if (ok) {
                    connected = true
                    event(gen, id, mapOf("type" to "status", "status" to "connected", "handshakeConfirmed" to true,
                        "handshakeAt" to Instant.ofEpochMilli(System.currentTimeMillis()).toString()))
                    notice(Notice.State.CONNECTED)
                    main.post { askNotice() }
                    config?.let { SavedTunnel.save(appContext, SavedTunnel(id, line?.id ?: "", line?.place ?: "", startedAt, it)) }
                } else {
                    giveUp()
                    event(gen, id, mapOf("type" to "error", "code" to "HANDSHAKE_TIMEOUT"))
                }
            }
        }
    } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }

    /** 从探测线程回到执行器；页面已销毁、执行器已关闭时静默放弃（隧道已随销毁停止）。 */
    private fun later(block: () -> Unit) { try { executor.execute(block) } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) } }

    /** 每秒看一眼：内核还在不在，走了多少流量。 */
    private fun sample(gen: Long, id: String) {
        if (disposed || gen != generation.get()) return
        executor.execute {
            try {
                if (gen != generation.get() || !up) return@execute
                if (!XrayTunnel.running) {
                    giveUp()
                    event(gen, id, mapOf("type" to "error", "code" to "NETWORK_UNAVAILABLE")); return@execute
                }
                val (sent, received) = XrayTunnel.traffic()
                lastTx += sent; lastRx += received
                val mono = SystemClock.elapsedRealtime()
                if (connected) {
                    val delta = (mono - lastMono).coerceAtLeast(1)
                    event(gen, id, mapOf("type" to "stats", "upBytes" to lastTx, "downBytes" to lastRx,
                        "upSpeed" to sent * 1000 / delta, "downSpeed" to received * 1000 / delta, "since" to startedAt))
                    // 界面开着的时候由界面来查、来重连。划掉以后没有人来问，自己每 20 秒查一次；有一次没通，过几秒就再查。
                    if (++samples % (if (silent == 1) 4 else 20) == 0 && sink == null) checks.execute { checked(gen, XrayTunnel.probe() != null) }
                }
                lastMono = mono
                main.postDelayed({ sample(gen, id) }, 1000)
            } catch (t: Throwable) {
                NativeFailures.rethrowIfFatal(t)
                giveUp()
                val code = if (NativeFailures.code(t) == "ENGINE_NATIVE") "ENGINE_NATIVE" else "NETWORK_UNAVAILABLE"
                event(gen, id, mapOf("type" to "error", "code" to code))
            }
        }
    }
    private fun keyPair(id: String): KeyPair {
        val hash=MessageDigest.getInstance("SHA-256").digest(id.toByteArray()).joinToString("") { "%02x".format(it) }
        val alias="yuhai.wg.$hash";val prefs=appContext.getSharedPreferences("yuhai.wg",0)
        val ks=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if(!ks.containsAlias(alias)) {
            check(!prefs.contains(hash)) // missing wrapping key must not silently rotate a live peer
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());generateKey()
            }
        }
        val wrapping=ks.getKey(alias,null) as SecretKey
        check(wrapping.encoded == null) // Android Keystore wrapping material is non-exportable
        val existing=prefs.getString(hash,null)
        if(existing!=null) {
            val bytes=Base64.decode(existing,Base64.NO_WRAP);require(bytes.size>28)
            val cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.DECRYPT_MODE,wrapping,GCMParameterSpec(128,bytes.copyOfRange(0,12)));cipher.updateAAD(id.toByteArray())
            val plain=cipher.doFinal(bytes.copyOfRange(12,bytes.size))
            try { return KeyPair(Key.fromBytes(plain)) } finally { plain.fill(0) }
        }
        val pair=KeyPair();val plain=pair.privateKey.bytes
        try {
            val cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.ENCRYPT_MODE,wrapping);cipher.updateAAD(id.toByteArray());val sealed=cipher.iv+cipher.doFinal(plain)
            check(prefs.edit().putString(hash,Base64.encodeToString(sealed,Base64.NO_WRAP)).commit())
        } finally { plain.fill(0) }
        return pair
    }
    fun dispose() {
        disposed=true;generation.incrementAndGet();permission?.success(false);permission=null;sink=null
        XrayTunnel.onRevoked = null
        networkCallback?.let { callback ->
            try {
                val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                cm.unregisterNetworkCallback(callback)
            } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
        }
        networkCallback = null
        executor.execute { try { stop() } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) } };executor.shutdown();probes.shutdownNow();checks.shutdownNow()
    }
}

package com.yuhai.yuhai_vpn

import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import kotlin.concurrent.thread

/**
 * 系统现在用的 VPN 是不是我们这条。establish 返回时系统还没有真的切过去：路由由系统服务稍后再换，
 * 实测要 0.1～0.4 秒，手机忙的时候更久。
 */
internal object SystemVpn {
    /** 系统登记的 VPN 里，有没有接口地址是这个、而且已经连上的。读不到时当作没有。 */
    fun uses(context: Context, address: String): Boolean = try {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        @Suppress("DEPRECATION") // 新的回调接口不会把自己的 VPN 告诉被排除在外的本应用，只能这样问
        cm.allNetworks.any { net ->
            cm.getNetworkCapabilities(net)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true &&
                cm.getNetworkInfo(net)?.isConnected == true &&
                cm.getLinkProperties(net)?.linkAddresses?.any { it.address.hostAddress == address } == true
        }
    } catch (t: Throwable) {
        NativeFailures.rethrowIfFatal(t)
        false
    }

    /** 等到系统用上这条，最多等这么久。返回等到了没有。 */
    fun await(context: Context, address: String, timeoutMs: Long): Boolean {
        val end = SystemClock.elapsedRealtime() + timeoutMs
        while (!uses(context, address)) {
            if (SystemClock.elapsedRealtime() >= end) return false
            SystemClock.sleep(40)
        }
        return true
    }
}

/**
 * 系统 VPN 接口（TUN）+ Xray 内核的生命周期。所有线路都走这里：出口线路和 WireGuard 线路（自建节点、
 * WorldVPN 批发）只是给内核的配置不同。所有方法都只在 WireGuardChannel 的单线程执行器上调用。
 * 内核本身在 :core 进程里，见 XrayCore.kt。
 *
 * 路由：IPv4 与 IPv6 全部进入 TUN，IPv6 不能绕过；本应用自身排除在外，内核连服务器的流量因此走
 * 物理网络而不会回环。DNS 指向 [DNS]，进入 TUN 后被内核规则截获，经线路以 DoH 解析，不在本地网络明文泄露。
 *
 * 断网保护：从连上到用户断开，一直是同一个接口。重连、换线路只停内核、再启动内核；没人读的接口就是黑洞，
 * 系统继续把流量送进来，全程没有空档。
 *
 * 这一点是量过才这样写的。以前每次重连都换一个新接口、马上关掉旧的，WireGuard 线路又另用一套引擎
 * （GoBackend）和它自己的接口。系统换接口要零点几秒，两套接口的设置不一样时，安卓 13、15 上中间有
 * 0.6 秒根本没有 VPN，流量全从本地网络出去。
 *
 * 只有用户断开才 stopService。进程被杀死后这个接口会消失，系统过一两秒重新叫起服务，再自己连回去
 * （[SavedTunnel]）；要连这一两秒也不漏，得引导用户打开系统的「始终开启 VPN」和「无 VPN 时阻止连接」。
 */
internal object XrayTunnel {
    /** 接口在隧道里的地址。系统现在用的是不是这条，也靠它认。 */
    const val ADDRESS = "172.19.0.1"

    /**
     * 同一个小网段里的另一个地址，不是公网上的解析服务器。用 8.8.8.8 这类地址时，安卓 11 起系统会自己
     * 改用 HTTP/3 去问它（UDP 443）；VLESS Vision 线路不转发 UDP 443，每查一个域名都要先等它超时，
     * 显示已连接，网页却打不开。Windows 用的也是这个地址（windows_xray_config.dart）。
     */
    private const val DNS = "172.19.0.2"

    /** 接口只有一个，要照顾到最小的：WireGuard 线路里面只有 1280，应用发的大 UDP 包（QUIC）才不用再拆开。 */
    private const val MTU = 1280

    private val SITES = arrayOf("https://www.gstatic.com/generate_204", "https://cp.cloudflare.com/generate_204")
    /** 下一次先问哪个。 */
    @Volatile private var site = 0

    private val lock = Object()
    private var service: XrayVpnService? = null
    /** 内核正在跑的时候才不为空。 */
    @Volatile private var controller: XrayCore? = null
    /** :core 进程。重连时留着接着用，真的断开才放掉。 */
    private var process: XrayCore? = null
    @Volatile private var tun: ParcelFileDescriptor? = null
    @Volatile var onRevoked: (() -> Unit)? = null
    @Volatile var leakProtect: Boolean = true

    val running: Boolean get() = controller?.isRunning == true
    /** 只剩没人读的接口，由它拦着流量。 */
    val holding: Boolean get() = tun != null && controller == null

    fun attach(s: XrayVpnService) = synchronized(lock) { service = s; lock.notifyAll() }
    fun detach(s: XrayVpnService) = synchronized(lock) { if (service === s) service = null }
    fun serviceOrNull(): XrayVpnService? = synchronized(lock) { service }

    private fun awaitService(timeoutMs: Long): XrayVpnService? = synchronized(lock) {
        val end = SystemClock.elapsedRealtime() + timeoutMs
        while (service == null) {
            val left = end - SystemClock.elapsedRealtime()
            if (left <= 0) break
            lock.wait(left)
        }
        service
    }

    /** 用这份配置启动内核。手上有接口就接着用，没有才建。 */
    fun start(context: Context, config: String) {
        stopCoreOnly()
        val fd = tun ?: openInterface(context)
        if (fd == null) {
            if (!leakProtect) stop(context)
            error("vpn permission missing")
        }
        try {
            // 上次的 :core 要是已经没了（崩溃、被系统结束），重新开一个。
            if (process?.alive == false) releaseProcess()
            val core = process ?: XrayCore.open(context).also { process = it }
            core.start(config, fd)
            controller = core
        } catch (e: Throwable) {
            NativeFailures.rethrowIfFatal(e)
            controller = null
            releaseProcess()
            // 保护开着就留下接口：没人读，流量继续掉进黑洞。
            if (!leakProtect) stop(context)
            throw e
        }
    }

    /**
     * 停内核，让其他应用的流量掉进没人读的接口。本应用自身被排除在接口之外，重连时仍能向服务端取新的连接材料。
     * 返回 false 表示没有拦住（例如 VPN 权限已被别的应用拿走）。
     */
    fun hold(context: Context): Boolean {
        stopCoreOnly()
        // 界面会照这个结果说「已拦住流量」，所以要确认系统真的还在用它；认不出来就重新建一个。
        if (tun != null && SystemVpn.await(context, ADDRESS, 1000)) return true
        return openInterface(context) != null || tun != null
    }

    /**
     * 经线路发一个真实 HTTPS 请求；成功才算「已连通」。返回毫秒，失败返回 null。
     * 没回应的网址下次排到后面：连着两次没通，问的就不是同一个网站，不会把网站的毛病当成线路的。
     */
    fun probe(): Long? {
        val core = controller ?: return null
        val end = SystemClock.elapsedRealtime() + 4000
        repeat(SITES.size) {
            val at = site
            site = (at + 1) % SITES.size
            val ms = core.measureDelay(SITES[at])
            if (ms >= 0) { site = at; return ms }
            // 等了这么久才知道不通，再问一个也一样；过一会儿还会再来问。
            if (SystemClock.elapsedRealtime() > end) return null
        }
        return null
    }

    fun traffic(): Pair<Long, Long> = XrayPolicy.trafficDelta(controller?.traffic())

    private fun openInterface(context: Context): ParcelFileDescriptor? {
        if (synchronized(lock) { service } == null) {
            context.startService(Intent(context, XrayVpnService::class.java))
        }
        val svc = awaitService(5000) ?: return null
        val builder = svc.Builder()
            .setSession("宇海")
            .setMtu(MTU)
            .addAddress(ADDRESS, 30)
            .addAddress("fdfe:dcba:9876::1", 126)
            .addRoute("0.0.0.0", 0)
            .addRoute("::", 0)
            .addDnsServer(DNS)
            .addDisallowedApplication(context.packageName)
        if (Build.VERSION.SDK_INT >= 29) builder.setMetered(false)
        val fd = builder.establish() ?: return null
        val old = tun
        tun = fd
        // 平时走到这里手上没有接口。只有 hold 认不出系统在用哪个时才有旧的：系统切过去要一会儿，晚一点再关。
        if (old != null) thread(isDaemon = true, name = "yuhai-tun-old") { SystemClock.sleep(2000); close(old) }
        return fd
    }

    private fun stopCoreOnly() {
        val core = controller
        controller = null
        core?.stop()
    }

    private fun releaseProcess() {
        process?.close()
        process = null
    }

    private fun stopCore() {
        stopCoreOnly()
        releaseProcess()
        // 内核那边只有接口的一份副本，已经自己关掉；这一份关了，系统才会收回 VPN。
        close(tun)
        tun = null
    }

    private fun close(fd: ParcelFileDescriptor?) {
        try { fd?.close() } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
    }

    /** 完整断开：内核、VPN 接口、服务。没有在运行的也可安全调用。只有用户断开才走这里。 */
    fun stop(context: Context) {
        stopCore()
        stopService(context)
    }

    private fun stopService(context: Context) {
        // 先解除引用：旧实例的异步销毁不会被误当成新连接要用的服务。
        val old = synchronized(lock) { val s = service; service = null; s }
        if (old != null) {
            old.stopForeground(Service.STOP_FOREGROUND_REMOVE)
            old.stopSelf()
            context.stopService(Intent(context, XrayVpnService::class.java))
        }
    }
}

/** 只负责向系统申请 VPN 接口与接收撤销通知；内核与状态都在 XrayTunnel。 */
class XrayVpnService : VpnService() {
    companion object { const val STOP = "com.yuhai.vpn.STOP" }

    override fun onCreate() { super.onCreate(); XrayTunnel.attach(this) }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        XrayTunnel.attach(this)
        when {
            // 上一个进程没了（系统清后台、内存不够、App 崩了），系统把服务重新叫起来。
            intent == null -> WireGuardChannel.resume(this, Build.VERSION.SDK_INT >= 29 && isAlwaysOn)
            intent.action == STOP -> WireGuardChannel.stopFromNotice(this)
            // 系统的「始终开启 VPN」自己把服务叫起来：开机以后，或者刚打开那个开关。
            intent.action == SERVICE_INTERFACE -> WireGuardChannel.resume(this, true)
        }
        return START_STICKY // 断开时一定会 stopSelf；没有断开就没了的，请系统再叫起来
    }
    /**
     * 从最近任务里划掉。平时不用管，隧道照跑；有的手机顺手把进程也关了，重新叫起来以后来的是这一声，
     * 不是上面那个 null：系统会先补上没送到的，补了就不再另外送。
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        WireGuardChannel.resume(this, Build.VERSION.SDK_INT >= 29 && isAlwaysOn)
        super.onTaskRemoved(rootIntent)
    }
    // 被系统或其他 VPN 应用接管：如实通知上层，不自动重连。
    override fun onRevoke() { XrayTunnel.onRevoked?.invoke(); super.onRevoke() }
    override fun onDestroy() { XrayTunnel.detach(this); super.onDestroy() }
}

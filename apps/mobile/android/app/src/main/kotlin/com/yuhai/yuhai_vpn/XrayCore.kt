package com.yuhai.yuhai_vpn

import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.IBinder
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.RemoteException
import libv2ray.CoreCallbackHandler
import libv2ray.CoreController
import libv2ray.Libv2ray
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/*
 * Xray 内核单独放在 ":core" 进程里跑，这个文件是两头的全部代码。
 *
 * 安卓 10 起，一个进程里只放得下一份 Go 运行时：每份都把「当前协程」记在线程的同一个位置
 * （TLS_SLOT_APP，见 golang.org/issue/15956）。Xray（libgojni.so）和 WireGuard（libwg-go.so）各带一份，
 * 放在同一个进程里，连过 Xray 线路再换到 WireGuard 线路，整个 App 会崩溃。分开以后，
 * 主进程只加载 WireGuard，:core 只加载 Xray。主进程里不许再碰 libv2ray 的任何类。
 *
 * VPN 接口和断网保护都还在主进程，内核只拿到接口的一份副本：:core 崩溃或被系统结束时接口还在，
 * 流量掉进黑洞，不会从本地网络漏出去；主进程发现内核没了，按断线处理。
 */
private const val NAME = "com.yuhai.yuhai_vpn.XrayCore"
private const val START = IBinder.FIRST_CALL_TRANSACTION
private const val STOP = START + 1
private const val RUNNING = START + 2
private const val PROBE = START + 3
private const val TRAFFIC = START + 4

private const val OK = 0
private const val FAILED = 1
private const val NATIVE = 2 // 内核库加载不了，对应 ENGINE_NATIVE

class XrayCoreService : Service() {
    private val lock = Any()
    private var core: CoreController? = null
    private var tun: ParcelFileDescriptor? = null
    private var envReady = false

    // 服务不导出，只有本应用绑得上。每个调用都等做完才返回。
    private val binder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code !in START..TRAFFIC || reply == null) return super.onTransact(code, data, reply, flags)
            data.enforceInterface(NAME)
            try {
                val answer: Any? = when (code) {
                    START -> {
                        val config = String(data.createByteArray() ?: error("config"), Charsets.UTF_8)
                        start(config, data.readFileDescriptor() ?: error("tun"))
                    }
                    STOP -> stop()
                    RUNNING -> if (synchronized(lock) { core }?.isRunning == true) 1L else 0L
                    PROBE -> synchronized(lock) { core }?.measureDelay(data.readString() ?: "") ?: -1L
                    else -> synchronized(lock) { core }?.queryAllOutboundTrafficStats()
                }
                reply.writeInt(OK)
                if (answer is Long) reply.writeLong(answer) else reply.writeString(answer as? String)
            } catch (t: Throwable) {
                NativeFailures.rethrowIfFatal(t)
                reply.setDataSize(0)
                reply.writeInt(if (NativeFailures.code(t) == "ENGINE_NATIVE") NATIVE else FAILED)
                reply.writeString(t.message?.take(300))
            }
            return true
        }
    }

    override fun onBind(intent: Intent?): IBinder = binder

    /** 主进程不要了，或者主进程没了。 */
    override fun onDestroy() {
        try { stop() } catch (t: Throwable) { NativeFailures.rethrowIfFatal(t) }
        super.onDestroy()
    }

    private fun start(config: String, fd: ParcelFileDescriptor): String? = synchronized(lock) {
        stop()
        tun = fd
        try {
            if (!envReady) {
                Libv2ray.initCoreEnv(filesDir.absolutePath, "")
                envReady = true
            }
            val next = Libv2ray.newCoreController(object : CoreCallbackHandler {
                override fun startup(): Long = 0
                override fun shutdown(): Long = 0
                override fun onEmitStatus(p0: Long, p1: String?): Long = 0
            })
            next.startLoop(config, fd.fd)
            check(next.isRunning)
            core = next
        } catch (t: Throwable) {
            stop()
            throw t
        }
        null
    }

    private fun stop(): String? = synchronized(lock) {
        val old = core
        core = null
        try { old?.stopLoop() } finally {
            // 内核不关接口的描述符，停完由这里关。
            tun?.close()
            tun = null
        }
        null
    }
}

/** 主进程这一头。调用会等对方答完，只在后台线程上用；对方没了，一律当作内核没在跑。 */
internal class XrayCore private constructor(private val context: Context) : ServiceConnection {
    private val arrived = CountDownLatch(1)
    @Volatile private var remote: IBinder? = null

    override fun onServiceConnected(name: ComponentName?, service: IBinder?) { remote = service; arrived.countDown() }
    override fun onServiceDisconnected(name: ComponentName?) { remote = null }
    override fun onBindingDied(name: ComponentName?) { remote = null }
    override fun onNullBinding(name: ComponentName?) { arrived.countDown() }

    val alive: Boolean get() = remote?.isBinderAlive == true

    /** 内核没启动起来时抛出，原因和以前在同一个进程里时一样。 */
    fun start(config: String, tun: ParcelFileDescriptor) {
        val binder = remote ?: error("core process missing")
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(NAME)
            data.writeByteArray(config.toByteArray(Charsets.UTF_8))
            data.writeFileDescriptor(tun.fileDescriptor)
            binder.transact(START, data, reply, 0)
            when (reply.readInt()) {
                OK -> Unit
                NATIVE -> throw UnsatisfiedLinkError(reply.readString())
                else -> error(reply.readString() ?: "core")
            }
        } finally { data.recycle(); reply.recycle() }
    }

    fun stop() { ask(STOP) { } }
    val isRunning: Boolean get() = ask(RUNNING) { it.readLong() == 1L } ?: false
    fun measureDelay(url: String): Long = ask(PROBE, url) { it.readLong() } ?: -1L
    fun traffic(): String? = ask(TRAFFIC) { it.readString() }

    fun close() {
        remote = null
        try { context.unbindService(this) } catch (t: IllegalArgumentException) { /* 已经解绑 */ }
    }

    private fun <T> ask(code: Int, text: String? = null, read: (Parcel) -> T): T? {
        val binder = remote ?: return null
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(NAME)
            data.writeString(text)
            if (binder.transact(code, data, reply, 0) && reply.readInt() == OK) read(reply) else null
        } catch (e: RemoteException) {
            null
        } finally { data.recycle(); reply.recycle() }
    }

    companion object {
        /** 开 :core 进程并等它就绪，最多 8 秒。重要性跟着主进程走：VPN 连着时不会先被系统清掉。 */
        fun open(context: Context): XrayCore {
            val core = XrayCore(context.applicationContext)
            val bound = core.context.bindService(Intent(core.context, XrayCoreService::class.java), core,
                Context.BIND_AUTO_CREATE or Context.BIND_IMPORTANT)
            if (!bound || !core.arrived.await(8, TimeUnit.SECONDS) || core.remote == null) {
                core.close()
                error("core process missing")
            }
            return core
        }
    }
}

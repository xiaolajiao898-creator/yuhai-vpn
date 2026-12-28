package com.yuhai.yuhai_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build

/**
 * 通知栏里常驻的一条：连着哪里、连了多久，还有一个「断开」。
 *
 * 不只是给人看的。挂着它，系统才把 VPN 当成正在用的前台服务；没有的话，从最近任务划掉 App、或者手机
 * 自带的清理一扫，进程说关就关，VPN 一断，流量就从本地网络出去了。
 */
internal object Notice {
    enum class State { CONNECTING, CONNECTED, HELD }

    private const val CHANNEL = "vpn"
    private const val ID = 1

    /** 挂上，或者改成新的内容。[since] 是连上的时间，已连接时由系统自己走秒，不用一直更新。 */
    fun show(service: Service, state: State, place: String, since: Long) {
        try {
            val notice = build(service, state, place, since)
            if (Build.VERSION.SDK_INT >= 34) service.startForeground(ID, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
            else service.startForeground(ID, notice)
        } catch (t: Throwable) {
            NativeFailures.rethrowIfFatal(t) // 挂不上也照样连，只是少了这一条
        }
    }

    private fun build(context: Context, state: State, place: String, since: Long): Notification {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "VPN 连接", NotificationManager.IMPORTANCE_LOW).apply {
                description = "写着现在连到哪里，可以直接断开"
                setShowBadge(false)
            })
        }
        val where = if (place.isEmpty()) "" else " · $place"
        val (title, text) = when (state) {
            State.CONNECTING -> "正在连接$where" to "正在建立加密隧道"
            State.CONNECTED -> "已连接$where" to "上网都走加密隧道"
            State.HELD -> "网络先拦住了" to "断网保护开着，连上或断开以后才恢复"
        }
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        val stop = PendingIntent.getService(context, 1,
            Intent(context, XrayVpnService::class.java).setAction(XrayVpnService.STOP), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_vpn)
            .setColor(0xFF6FA51E.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setWhen(since)
            .setShowWhen(state == State.CONNECTED)
            .setUsesChronometer(state == State.CONNECTED)
            .addAction(Notification.Action.Builder(null, if (state == State.HELD) "断开并恢复网络" else "断开", stop).build())
            .apply { if (Build.VERSION.SDK_INT >= 31) setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE) }
            .build()
    }
}

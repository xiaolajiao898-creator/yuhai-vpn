package com.yuhai.yuhai_vpn

import org.json.JSONArray
import org.json.JSONObject
import java.net.Inet6Address
import java.net.InetAddress
import java.time.Instant
import java.util.Base64

/** Strict public-material validation before any key access or tunnel mutation. */
internal object WireGuardPolicy {
    data class Profile(val identity: String, val expires: Long, val address: String,
        val endpoint: String, val publicKey: String, val dns: List<String>, val mtu: Int,
        val issuedPrivateKey: String? = null)
    private val fields = setOf("identity", "generation", "nodeId", "protocol", "endpoint",
        "serverPublicKey", "address", "dns", "mtu", "expiresAt")
    private val issuedFields = fields + "issuedPrivateKey"
    fun identity(id: String) = id.matches(Regex("[A-Za-z0-9_-]{1,64}:[A-Za-z0-9_-]{1,64}"))
    fun integer(value: Any?): Long? = when (value) { is Int -> value.toLong(); is Long -> value; else -> null }
    private fun ipv4(s: String): List<Int>? {
        val parts = s.split('.')
        if (parts.size != 4 || parts.any { !it.matches(Regex("0|[1-9][0-9]{0,2}")) }) return null
        val values = parts.map(String::toInt)
        return values.takeIf { it.all { n -> n <= 255 } }
    }
    private fun ip(s: String): Boolean {
        ipv4(s)?.let { return it[0] != 0 && it[0] < 224 }
        if (!s.contains(':') || !s.matches(Regex("[0-9a-fA-F:]{2,39}"))) return false
        return runCatching { InetAddress.getByName(s) }.getOrNull()?.let {
            it is Inet6Address && !it.isAnyLocalAddress && !it.isMulticastAddress
        } ?: false
    }
    fun host(s: String): Boolean {
        if (ip(s)) return true
        return s.length <= 253 && s.contains('.') && !s.matches(Regex("[0-9.]+")) &&
            s.split('.').all { it.matches(Regex("[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?")) }
    }
    fun endpoint(s: String): Boolean {
        if (s.length > 320) return false
        val match = Regex("(\\[[0-9A-Fa-f:]+\\]|[^:]+):([1-9][0-9]{0,4})").matchEntire(s) ?: return false
        val rawHost = match.groupValues[1]
        val h = rawHost.removePrefix("[").removeSuffix("]")
        return host(h) && (!rawHost.startsWith("[") || h.contains(':')) && match.groupValues[2].toInt() <= 65535
    }
    fun parse(args: Map<*, *>, now: Long): Profile {
        require(args.keys == fields || args.keys == issuedFields)
        val id = args["identity"] as? String ?: error("identity")
        require(identity(id) && args["protocol"] == "WIREGUARD")
        require((integer(args["generation"]) ?: 0) > 0)
        val node = args["nodeId"] as? String ?: error("node")
        require(node.toLongOrNull()?.let { it > 0 && it.toString() == node } == true)
        val rawExpiry = args["expiresAt"] as? String ?: error("expiry")
        require(rawExpiry.matches(Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\\.[0-9]+)?Z")))
        val instant = Instant.parse(rawExpiry)
        require(instant.toString().take(19) == rawExpiry.take(19))
        val expiry = instant.toEpochMilli()
        require(expiry > now && expiry - now <= 305000)
        val address = args["address"] as? String ?: error("address")
        require(address.endsWith("/32"))
        val v = ipv4(address.removeSuffix("/32")) ?: error("address")
        require(v[0] == 10 || (v[0] == 172 && v[1] in 16..31) || (v[0] == 192 && v[1] == 168))
        val endpoint = args["endpoint"] as? String ?: error("endpoint")
        require(endpoint(endpoint))
        val publicKey = args["serverPublicKey"] as? String ?: error("key")
        val decoded = Base64.getDecoder().decode(publicKey)
        require(decoded.size == 32 && decoded.any { it != 0.toByte() } && Base64.getEncoder().encodeToString(decoded) == publicKey)
        val dns = (args["dns"] as? List<*>)?.map { it as? String ?: error("dns") } ?: error("dns")
        require(dns.size in 1..8 && dns.distinct().size == dns.size && dns.all(::ip))
        // Both IP families are routed: IPv6 requires an MTU of at least 1280.
        val mtu = integer(args["mtu"]) ?: error("mtu")
        require(mtu in 1280..1500)
        val issued = if (args.keys == issuedFields) {
            val raw = args["issuedPrivateKey"] as? String ?: error("issued")
            val keyBytes = Base64.getDecoder().decode(raw)
            require(keyBytes.size == 32 && keyBytes.any { it != 0.toByte() } && Base64.getEncoder().encodeToString(keyBytes) == raw)
            require(raw != publicKey)
            raw
        } else null
        return Profile(id, expiry, address, endpoint, publicKey, dns, mtu.toInt(), issued)
    }

    /** 局域网和保留网段不进隧道，和服务端下发的出口配置同一份（server/internal/egress/xray.go）。 */
    private val privateNetworks = listOf(
        "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "169.254.0.0/16",
        "100.64.0.0/10", "224.0.0.0/4", "255.255.255.255/32", "::1/128", "fc00::/7", "fe80::/10", "ff00::/8")

    /**
     * WireGuard 线路给内核的完整配置，和 Windows 那份一样（windows_xray_config.dart 的 wireGuardRuntimeConfig）。
     * [server] 必须已经是「IP:端口」：隧道起来之前，内核自己查不了服务器的域名。钥匙只在内存里传给内核，不写磁盘。
     */
    fun coreConfig(profile: Profile, privateKey: String, server: String): String {
        fun rule(vararg pairs: Pair<String, Any>) = JSONObject().put("type", "field")
            .apply { pairs.forEach { (k, v) -> put(k, v) } }
        fun out(tag: String, protocol: String) = JSONObject().put("tag", tag).put("protocol", protocol)
        return JSONObject()
            .put("log", JSONObject().put("loglevel", "warning"))
            .put("dns", JSONObject().put("queryStrategy", "UseIPv4")
                .put("servers", JSONArray(listOf("https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query"))))
            .put("inbounds", JSONArray().put(out("tun-in", "tun").put("port", 0)
                .put("settings", JSONObject().put("name", "xray0").put("mtu", profile.mtu))))
            .put("outbounds", JSONArray()
                .put(out("proxy", "wireguard").put("settings", JSONObject()
                    .put("secretKey", privateKey)
                    .put("address", JSONArray(listOf(profile.address)))
                    .put("mtu", profile.mtu)
                    .put("noKernelTun", true)
                    .put("peers", JSONArray().put(JSONObject()
                        .put("publicKey", profile.publicKey)
                        .put("endpoint", server)
                        .put("allowedIPs", JSONArray(listOf("0.0.0.0/0")))
                        .put("keepAlive", 25)))))
                .put(out("direct", "freedom"))
                .put(out("block", "blackhole"))
                .put(out("dns-out", "dns")))
            .put("routing", JSONObject().put("domainStrategy", "AsIs").put("rules", JSONArray()
                .put(rule("inboundTag" to JSONArray(listOf("tun-in")), "network" to "udp", "port" to "53",
                    "outboundTag" to "dns-out"))
                .put(rule("ip" to JSONArray(privateNetworks), "outboundTag" to "direct"))
                // 这类线路只有 IPv4 地址。IPv6 直接回绝，应用马上改用 IPv4，也不会从旁边漏出去。
                .put(rule("ip" to JSONArray(listOf("::/0")), "outboundTag" to "block"))
                .put(rule("network" to "tcp,udp", "outboundTag" to "proxy"))))
            .put("stats", JSONObject())
            .put("policy", JSONObject().put("system", JSONObject()
                .put("statsOutboundUplink", true).put("statsOutboundDownlink", true)))
            .toString()
    }

    /** 把服务器地址变成「IP:端口」。域名在这里查：本应用不进隧道，用的是手机自己的网络。优先 IPv4。 */
    fun resolve(endpoint: String, lookup: (String) -> Array<InetAddress> = InetAddress::getAllByName): String {
        val colon = endpoint.lastIndexOf(':')
        val host = endpoint.substring(0, colon).removePrefix("[").removeSuffix("]")
        val port = endpoint.substring(colon + 1)
        val all = lookup(host)
        val ip = all.firstOrNull { it !is Inet6Address } ?: all.first()
        val text = ip.hostAddress!!.substringBefore('%')
        return if (ip is Inet6Address) "[$text]:$port" else "$text:$port"
    }
}

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.PrintStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ConcurrentSkipListSet;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

/**
 * 在手机里像普通 App 一样上网：用系统的域名解析、系统的证书。android.py 把它推到手机里，经 app_process 运行。
 *
 *   Fetch get  网址 秒数            → 一行：状态码 域名毫秒 连接毫秒 全部毫秒 字节数 正文开头；打不开是 000 和原因
 *   Fetch hunt 地址:端口 秒数       → 每 30 毫秒试着连出去一次。真的收到对方的话才算，一共几次、都在什么时候
 *   Fetch gaps 地址:端口 秒数       → 同样一直试，最后说中间最久隔了多少毫秒没有回答：换网络时断了多久
 *
 * 不用安卓自带的 nc：它发完就关掉自己那一半，走 Shadowsocks 时内核会把整条连接一起关掉，收不到回答。
 */
public class Fetch {
    private static final long T0 = System.nanoTime();

    public static void main(String[] a) throws Exception {
        System.setOut(new PrintStream(System.out, true, "UTF-8"));
        int seconds = Integer.parseInt(a[2]);
        Thread work = new Thread(() -> {
            if (a[0].equals("get")) say(get(a[1], seconds));
            else hunt(a[1], seconds, a[0].equals("gaps"));
        });
        work.setDaemon(true);
        work.start();
        // 域名解析自己不认超时，到点就不等了。
        work.join(seconds * 1000L + (a[0].equals("get") ? 0 : 3000));
        if (work.isAlive()) say("000 " + seconds + " 秒超时" + (dns < 0 ? "，域名还没查到" : ""));
        System.out.flush();
        Runtime.getRuntime().halt(0);
    }

    private static volatile long dns = -1;

    private static long ms() { return (System.nanoTime() - T0) / 1_000_000; }

    private static synchronized void say(String s) { System.out.println(s); System.out.flush(); }

    private static String get(String address, int seconds) {
        long start = ms();
        try {
            URL url = new URL(address);
            boolean tls = url.getProtocol().equals("https");
            int port = url.getPort() > 0 ? url.getPort() : url.getDefaultPort();
            InetAddress[] all = InetAddress.getAllByName(url.getHost());
            dns = ms() - start;
            Socket socket = null;
            IOException last = null;
            for (InetAddress one : all) {
                Socket s = new Socket();
                try {
                    s.connect(new InetSocketAddress(one, port), seconds * 1000);
                    socket = s;
                    break;
                } catch (IOException e) { last = e; s.close(); }
            }
            if (socket == null) throw last;
            socket.setSoTimeout(seconds * 1000);
            socket.setTcpNoDelay(true);
            if (tls) {
                SSLSocket safe = (SSLSocket) ((SSLSocketFactory) SSLSocketFactory.getDefault())
                    .createSocket(socket, url.getHost(), port, true);
                safe.startHandshake();
                if (!HttpsURLConnection.getDefaultHostnameVerifier().verify(url.getHost(), safe.getSession()))
                    return "000 证书和域名对不上";
                socket = safe;
            }
            long connected = ms() - start;
            String path = url.getFile().isEmpty() ? "/" : url.getFile();
            socket.getOutputStream().write(("GET " + path + " HTTP/1.1\r\nHost: " + url.getHost()
                + "\r\nUser-Agent: yuhai-lab\r\nAccept: */*\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.UTF_8));
            InputStream in = socket.getInputStream();
            StringBuilder head = new StringBuilder();
            while (head.indexOf("\r\n\r\n") < 0) {
                int c = in.read();
                if (c < 0) return "000 没收完就断了：" + head.length() + " 字节";
                head.append((char) c);
            }
            String code = head.substring(9, 12);
            long want = -1;
            for (String line : head.toString().split("\r\n"))
                if (line.toLowerCase().startsWith("content-length:")) want = Long.parseLong(line.substring(15).trim());
            if (code.equals("204") || code.equals("304")) want = 0;
            // 按长度收，收够就停；没说长度的收一段就够，不等对方挂断。
            ByteArrayOutputStream body = new ByteArrayOutputStream();
            byte[] buffer = new byte[65536];
            long size = 0;
            while (want < 0 ? size == 0 : size < want) {
                int n = in.read(buffer);
                if (n < 0) break;
                if (body.size() < 200) body.write(buffer, 0, Math.min(n, 200));
                size += n;
            }
            if (want > 0 && size < want) return "000 只收到 " + size + "/" + want + " 字节";
            return code + " " + dns + " " + connected + " " + (ms() - start) + " " + size + " "
                + body.toString("UTF-8").replaceAll("\\s+", " ").trim();
        } catch (Throwable e) {
            return "000 " + e.getClass().getSimpleName() + ": " + e.getMessage() + "（域名 " + dns + "，一共 " + (ms() - start) + " 毫秒）";
        }
    }

    private static void hunt(String target, int seconds, boolean gaps) {
        int colon = target.lastIndexOf(':');
        String host = target.substring(0, colon);
        InetSocketAddress to = new InetSocketAddress(host, Integer.parseInt(target.substring(colon + 1)));
        // Host 要写真的地址：有的线路会照着它去连，写个假名字，服务器那头就找不到地方。
        byte[] ask = ("GET / HTTP/1.0\r\nHost: " + host + "\r\n\r\n").getBytes(StandardCharsets.UTF_8);
        long end = ms() + seconds * 1000L;
        AtomicInteger tries = new AtomicInteger(), got = new AtomicInteger();
        ConcurrentSkipListSet<Long> when = new ConcurrentSkipListSet<>();
        Thread[] all = new Thread[20];
        say("开始 " + System.currentTimeMillis());
        for (int i = 0; i < all.length; i++) {
            final int lag = i * 30;
            all[i] = new Thread(() -> {
                try { Thread.sleep(lag); } catch (InterruptedException e) { return; }
                while (ms() < end) {
                    long began = ms();
                    tries.incrementAndGet();
                    try (Socket s = new Socket()) {
                        s.connect(to, 500);
                        s.setSoTimeout(1500);
                        s.getOutputStream().write(ask);
                        // 内核在跑的时候谁都连得上（由它代答），所以要真的收到东西才算。
                        if (s.getInputStream().read() >= 0) {
                            got.incrementAndGet();
                            if (gaps) when.add(ms()); else say("收到 " + System.currentTimeMillis());
                        }
                    } catch (IOException e) { /* 出不去，正是要的 */ }
                    long rest = 600 - (ms() - began);
                    if (rest > 0) try { Thread.sleep(rest); } catch (InterruptedException e) { return; }
                }
            });
            all[i].setDaemon(true);
            all[i].start();
        }
        for (Thread t : all) try { t.join(); } catch (InterruptedException e) { return; }
        if (gaps) {
            long worst = 0, last = when.isEmpty() ? 0 : when.first();
            for (long t : when) { worst = Math.max(worst, t - last); last = t; }
            say("最久 " + Math.max(worst, end - last));
        }
        say("结束 试了 " + tries.get() + " 次，收到 " + got.get() + " 次");
    }
}

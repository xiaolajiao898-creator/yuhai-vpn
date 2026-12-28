import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.UiAutomation;
import android.graphics.Rect;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;
import java.io.PrintStream;
import java.util.List;

/**
 * 屏幕上现在有哪些控件。一行一个，用制表符隔开：编号、文字、说明、左、上、右、下。
 *
 * 系统自带的 uiautomator dump 要等画面一秒钟不动才肯给。通知栏里的计时每秒都在走，它永远等不到。
 * 怎么连上系统，借它自己的那一份（uiautomator.jar），各个安卓版本的差别就不用我们管。
 */
public class Screen {
    public static void main(String[] a) throws Exception {
        PrintStream out = new PrintStream(System.out, true, "UTF-8");
        Class<?> type = Class.forName("com.android.uiautomator.core.UiAutomationShellWrapper");
        Object shell = type.getDeclaredConstructor().newInstance();
        type.getMethod("connect").invoke(shell);
        UiAutomation ui = (UiAutomation) type.getMethod("getUiAutomation").invoke(shell);
        AccessibilityServiceInfo info = ui.getServiceInfo();
        info.flags |= AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS | AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS;
        ui.setServiceInfo(info);
        // 刚接上时，窗口的名单过一会儿才送到。安卓 9 上画面一直没变的话，可能一直不送，那就只看最前面这个窗口。
        List<AccessibilityWindowInfo> windows = ui.getWindows();
        for (int i = 0; i < 60 && windows.isEmpty(); i++) { Thread.sleep(50); windows = ui.getWindows(); }
        for (AccessibilityWindowInfo w : windows) walk(w.getRoot(), out, 0);
        if (windows.isEmpty()) walk(ui.getRootInActiveWindow(), out, 0);
        out.flush();
        type.getMethod("disconnect").invoke(shell); // 不说一声就走，下一次马上再来时系统会说已经有人接着
        Runtime.getRuntime().halt(0);
    }

    private static void walk(AccessibilityNodeInfo n, PrintStream out, int depth) {
        if (n == null || depth > 60) return;
        Rect r = new Rect();
        n.getBoundsInScreen(r);
        if (n.isVisibleToUser()) {
            out.println(line(n.getViewIdResourceName()) + "\t" + line(n.getText()) + "\t" + line(n.getContentDescription())
                + "\t" + r.left + "\t" + r.top + "\t" + r.right + "\t" + r.bottom);
        }
        for (int i = 0; i < n.getChildCount(); i++) walk(n.getChild(i), out, depth + 1);
    }

    private static String line(CharSequence s) { return s == null ? "" : s.toString().replaceAll("\\s+", " "); }
}

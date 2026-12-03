import java.io.File;
import java.lang.reflect.Method;
import java.util.jar.JarFile;

/** Starts the bundled Suwayomi-Server inside the embedded JVM (called from Swift via JNI). */
public class RoxyLauncher {
    private static volatile String state = "idle";

    public static String startServer() {
        if (!state.equals("idle")) return "already " + state;
        try {
            String home = System.getProperty("user.home");
            String P = "suwayomi.tachidesk.config.server.";
            System.setProperty("java.awt.headless", "true");
            System.setProperty("java.util.prefs.PreferencesFactory", "RoxyPrefsFactory");
            System.setProperty(P + "rootDir", home + "/suwayomi");
            System.setProperty(P + "systemTrayEnabled", "false");
            System.setProperty(P + "initialOpenInBrowserEnabled", "false");
            System.setProperty(P + "webUIEnabled", "false");
            System.setProperty(P + "kcefEnabled", "false");
            System.setProperty(P + "flareSolverrEnabled", "false");
            System.setProperty(P + "ip", "127.0.0.1");
            System.setProperty(P + "port", "4567");
            // no background chores while the app is just starting up
            System.setProperty(P + "globalUpdateInterval", "0");
            System.setProperty(P + "backupInterval", "0");
            System.setProperty(P + "webUIUpdateCheckInterval", "0");
            System.setProperty(P + "debugLogsEnabled", new File(home, "debug-logs").exists() ? "true" : "false");

            String jarPath = null;
            for (String e : System.getProperty("java.class.path").split(File.pathSeparator))
                if (e.endsWith("suwayomi-server.jar")) jarPath = e;
            if (jarPath == null) return "suwayomi-server.jar not on classpath";
            String mainClass;
            try (JarFile jf = new JarFile(jarPath)) {
                mainClass = jf.getManifest().getMainAttributes().getValue("Main-Class");
            }
            final Method m = Class.forName(mainClass).getMethod("main", String[].class);
            Thread t = new Thread(null, () -> {
                try { state = "running"; m.invoke(null, (Object) new String[0]); }
                catch (Throwable e) { state = "failed"; e.printStackTrace(); }
            }, "suwayomi-main", 64L * 1024 * 1024);
            t.start();
            return "started " + mainClass;
        } catch (Throwable e) {
            state = "failed";
            return "start failed: " + e;
        }
    }

    /** Diagnostic: plain HTTPS from inside the embedded JVM (DNS, TLS, redirects), independent of Suwayomi. */
    public static String netTest() {
        StringBuilder sb = new StringBuilder();
        String[] urls = {
            "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json",
            "https://example.com",
            "https://3asq.online/",
            "https://goonscans.org/"
        };
        for (String u : urls) {
            sb.append(u.replaceFirst("https://", "")).append(" -> ");
            try {
                String host = new java.net.URL(u).getHost();
                sb.append("dns=").append(java.net.InetAddress.getByName(host).getHostAddress()).append(' ');
                java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(u).openConnection();
                c.setConnectTimeout(20000); c.setReadTimeout(40000);
                c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36");
                c.setRequestProperty("Accept-Language", "en-US,en;q=0.9");
                int code = c.getResponseCode();
                byte[] b = c.getInputStream().readNBytes(4000);
                sb.append("http=").append(code).append(" bytes>=").append(b.length)
                  .append(" type=").append(c.getContentType()).append(" server=").append(c.getHeaderField("Server"))
                  .append(" head=").append(new String(b, 0, Math.min(90, b.length)).replace('\n', ' '));
            } catch (Throwable e) {
                sb.append("FAIL ").append(e);
                for (Throwable t = e.getCause(); t != null; t = t.getCause()) sb.append(" <- ").append(t);
            }
            sb.append('\n');
        }
        return sb.toString();
    }
}

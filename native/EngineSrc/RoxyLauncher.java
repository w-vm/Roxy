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

    /** Diagnostic: how do the two silent sources' pages look from inside the JVM (plain, gzip, brotli)? */
    public static String netTest() {
        StringBuilder sb = new StringBuilder();
        String[] urls = { "https://goonscans.org/title/?orderby=top_rated", "https://3asq.online/" };
        for (String u : urls) {
            sb.append(probe(u, null)).append('\n');
            sb.append(probe(u, "gzip, br")).append('\n');
        }
        // can Jsoup (the HTML parser nearly all scraping extensions use) find the manga cards on those pages?
        sb.append(jsoupTest("https://goonscans.org/title/?orderby=top_rated", ".listupd .bs .bsx", ".utao .uta .imgu", ".bsx", "img", "a[href]")).append('\n');
        sb.append(jsoupTest("https://3asq.online/", "div.page-item-detail", ".c-tabs-item__content", "img", "a[href]")).append('\n');
        return sb.toString();
    }

    private static String probe(String u, String acceptEncoding) {
        StringBuilder sb = new StringBuilder(u.replaceFirst("https://", "")).append(" [").append(acceptEncoding == null ? "plain" : acceptEncoding).append("] ");
        try {
            java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(u).openConnection();
            c.setConnectTimeout(20000); c.setReadTimeout(40000);
            c.setRequestProperty("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36");
            c.setRequestProperty("Accept-Language", "en-US,en;q=0.9");
            if (acceptEncoding != null) c.setRequestProperty("Accept-Encoding", acceptEncoding);
            int code = c.getResponseCode();
            String ce = c.getHeaderField("Content-Encoding");
            java.io.InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
            if ("gzip".equalsIgnoreCase(ce)) in = new java.util.zip.GZIPInputStream(in);
            else if ("br".equalsIgnoreCase(ce)) in = new org.brotli.dec.BrotliInputStream(in);
            String body = new String(in.readNBytes(400000), java.nio.charset.StandardCharsets.UTF_8);
            java.util.regex.Matcher m = java.util.regex.Pattern.compile("<title>(.*?)</title>", java.util.regex.Pattern.DOTALL).matcher(body);
            int links = 0; for (int i = body.indexOf("<a "); i >= 0; i = body.indexOf("<a ", i + 3)) links++;
            boolean cf = body.contains("Just a moment") || body.contains("challenge-platform") || body.contains("cf-chl");
            sb.append("http=").append(code).append(" ce=").append(ce).append(" len=").append(body.length())
              .append(" title=").append(m.find() ? m.group(1).trim() : "-").append(" cfChallenge=").append(cf).append(" links=").append(links);
        } catch (Throwable e) {
            sb.append("FAIL ").append(e);
            for (Throwable t = e.getCause(); t != null; t = t.getCause()) sb.append(" <- ").append(t);
        }
        return sb.toString();
    }

    private static String jsoupTest(String u, String... selectors) {
        StringBuilder sb = new StringBuilder("JSOUP ").append(u.replaceFirst("https://", "")).append(": ");
        try {
            java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(u).openConnection();
            c.setConnectTimeout(20000); c.setReadTimeout(40000);
            c.setRequestProperty("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36");
            String body = new String(c.getInputStream().readNBytes(600000), java.nio.charset.StandardCharsets.UTF_8);
            long t0 = System.currentTimeMillis();
            org.jsoup.nodes.Document d = org.jsoup.Jsoup.parse(body, u);
            sb.append("parsed in ").append(System.currentTimeMillis() - t0).append("ms, title=").append(d.title());
            for (String sel : selectors) sb.append(" | ").append(sel).append("=").append(d.select(sel).size());
        } catch (Throwable e) {
            sb.append("FAIL ").append(e);
            for (Throwable t = e.getCause(); t != null; t = t.getCause()) sb.append(" <- ").append(t);
        }
        return sb.toString();
    }
}

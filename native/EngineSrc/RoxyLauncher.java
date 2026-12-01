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
}

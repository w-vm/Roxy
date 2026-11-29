public class Hello {
    public static String run() {
        return "JVM OK | " + System.getProperty("java.vm.name") + " " + System.getProperty("java.version")
            + " | " + System.getProperty("os.name") + " " + System.getProperty("os.arch")
            + " | cpus=" + Runtime.getRuntime().availableProcessors() + " | " + java.time.Instant.now();
    }
}

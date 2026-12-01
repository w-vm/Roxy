import java.util.HashMap;
import java.util.Map;
import java.util.prefs.AbstractPreferences;
import java.util.prefs.BackingStoreException;
import java.util.prefs.Preferences;
import java.util.prefs.PreferencesFactory;

/** In-memory java.util.prefs backend: the JDK's file/mac backends need natives that the iOS static build lacks. */
public class RoxyPrefsFactory implements PreferencesFactory {
    private final Preferences user = new Mem(null, "");
    private final Preferences system = new Mem(null, "");
    public Preferences userRoot() { return user; }
    public Preferences systemRoot() { return system; }

    static class Mem extends AbstractPreferences {
        private final Map<String, String> values = new HashMap<>();
        private final Map<String, Mem> kids = new HashMap<>();
        Mem(Mem parent, String name) { super(parent, name); newNode = true; }
        protected void putSpi(String k, String v) { values.put(k, v); }
        protected String getSpi(String k) { return values.get(k); }
        protected void removeSpi(String k) { values.remove(k); }
        protected void removeNodeSpi() throws BackingStoreException { Mem p = (Mem) parent(); if (p != null) p.kids.remove(name()); }
        protected String[] keysSpi() { return values.keySet().toArray(new String[0]); }
        protected String[] childrenNamesSpi() { return kids.keySet().toArray(new String[0]); }
        protected AbstractPreferences childSpi(String n) { return kids.computeIfAbsent(n, x -> new Mem(this, x)); }
        protected void syncSpi() {}
        protected void flushSpi() {}
    }
}

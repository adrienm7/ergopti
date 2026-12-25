package fr.ergopti.clavier;

import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** One file of assets/layouts: four levels per physical key, and the dead keys. A value starting with \1 is a dead key. */
final class Layout {
    String id, name;
    final Map<String, String[]> rows = new LinkedHashMap<String, String[]>();
    final Map<String, Map<String, String>> dead = new HashMap<String, Map<String, String>>();
    boolean altgr;
    /** The user hides the keys that are dead on their own: ^ and ¨ stay behind AltGr, Shift or a long press. */
    boolean hideDead;
    /** Whether a small keyboard must find room for this key. */
    boolean wanted(String code) { String v = rows.get(code)[0]; return letter(v) && !(hideDead && isDead(v)); }

    static Layout parse(String id, String json) throws JSONException {
        JSONObject o = new JSONObject(json), r = o.getJSONObject("rows"), d = o.getJSONObject("dead");
        Layout l = new Layout();
        l.id = id; l.name = o.getString("name");
        for (Iterator<String> i = r.keys(); i.hasNext(); ) {
            String k = i.next(); JSONArray a = r.getJSONArray(k); String[] v = new String[4];
            for (int j = 0; j < a.length() && j < 4; j++) v[j] = a.isNull(j) ? null : a.getString(j);
            if (v[2] != null && !k.equals("Space")) l.altgr = true;
            l.rows.put(k, v);
        }
        for (Iterator<String> i = d.keys(); i.hasNext(); ) {
            String k = i.next(); JSONObject t = d.getJSONObject(k); Map<String, String> m = new HashMap<String, String>();
            for (Iterator<String> j = t.keys(); j.hasNext(); ) { String c = j.next(); m.put(c, t.getString(c)); }
            l.dead.put(k, m);
        }
        return l;
    }

    static boolean isDead(String v) { return v != null && v.length() > 0 && v.charAt(0) == 1; }
    static boolean letter(String v) { return v != null && v.length() > 0 && (isDead(v) || Character.isLetter(v.codePointAt(0))); }

    /** What a key gives. Level: +1 Shift, +2 AltGr. */
    String at(String code, int level) {
        String[] a = rows.get(code);
        if (a == null) return null;
        if (level == 1 && a[1] == null && a[0] != null && !isDead(a[0])) return Hotstrings.upper(a[0]);
        return a[level];
    }

    /** How a value is drawn. */
    String show(String v) {
        if (v == null) return "";
        if (isDead(v)) {
            Map<String, String> t = dead.get(v.substring(1)); String s = t == null ? null : t.get(" ");
            return s == null || s.trim().isEmpty() || isDead(s) ? "◌" : s.trim();
        }
        if (v.equals(" ")) return "␣";
        String s = v.replace('\u00a0', ' ').replace('\u202f', ' ').trim();
        return s.isEmpty() ? "⍽" : s;
    }
}

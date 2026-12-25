package fr.ergopti.clavier;

import java.util.ArrayList;
import java.util.List;

/** Where every key goes. Positions are in key units; the view scales them. */
final class Board {
    static final int CHAR = 0, TEXT = 1, SHIFT = 2, ALT = 3, PAGE = 4, SPACE = 5, BACK = 6, ENTER = 7, STAR = 8, GLOBE = 9, LEFT = 10, RIGHT = 11, HIDE = 12, TAB = 13, WORD = 14, EMOJI = 15, VOICE = 16, SPEAK = 17, CLIPS = 18;
    static final class Key {
        int kind; String code; float x, y, w, h = 1;
        Key(int kind, String code, float x, float y, float w) { this.kind = kind; this.code = code; this.x = x; this.y = y; this.w = w; }
    }
    final List<Key> keys = new ArrayList<Key>();
    float width; int rows;
    /** The height in key units; 0 means `rows`. Column keyboards end between two rows. */
    float deep;
    float height() { return deep > 0 ? deep : rows; }

    private static final String[] R0 = "Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal".split(" ");
    private static final String[] R1 = "KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight".split(" ");
    private static final String[] R2 = "KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backslash".split(" ");
    private static final String[] R3 = "IntlBackslash KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash".split(" ");
    private static final String[][] SYM = { "1 2 3 4 5 6 7 8 9 0".split(" "), "@ # € % & - + ( ) /".split(" "), "* \" ' : ; ! ? « » …".split(" "),
        "_ = < > [ ] { } \\ |".split(" "), "~ ° ^ ` $ £ § · – —".split(" ") };

    private Key put(int kind, String code, float x, float w) { Key k = new Key(kind, code, x, rows, w); keys.add(k); width = Math.max(width, x + w); return k; }

    /** A whole ISO keyboard, cut in two halves `gap` units apart (0: not cut). */
    static Board iso(Layout l, float gap, boolean digits, String bottom, boolean ansi) {
        Board b = new Board();
        float x = 0;
        if (digits) {
            for (int i = 0; i < 13; i++) { if (i == 6) x += gap; b.put(CHAR, R0[i], x++, 1); }
            b.put(BACK, null, x, 2); b.rows++;
        }
        b.put(TAB, null, 0, 1.5f); x = 1.5f;
        for (int i = 0; i < 12; i++) { if (i == 5) x += gap; b.put(CHAR, R1[i], x++, 1); }
        if (ansi) { if (digits) b.put(CHAR, "Backslash", 13.5f + gap, 1.5f); else b.put(BACK, null, 13.5f + gap, 1.5f); }
        else if (digits) b.put(ENTER, null, 13.75f + gap, 1.25f).h = 2; else b.put(BACK, null, 13.5f + gap, 1.5f);
        b.rows++;
        b.put(STAR, null, 0, 1.75f); x = 1.75f;
        for (int i = 0; i < (ansi ? 11 : 12); i++) { if (i == 5) x += gap; b.put(CHAR, R2[i], x++, 1); }
        if (ansi) b.put(ENTER, null, x, 2.25f); else if (!digits) b.put(ENTER, null, x, 1.25f);
        b.rows++;
        b.put(SHIFT, null, 0, ansi ? 2.25f : 1.25f); x = ansi ? 2.25f : 1.25f;
        for (int i = ansi ? 1 : 0; i < 11; i++) { if (i == 6) x += gap; b.put(CHAR, R3[i], x++, 1); }
        b.put(SHIFT, null, x, 2.75f); b.rows++;
        b.extra(l, 15 + gap, true);
        List<Bottom.Cell> all = b.last(bottom, l, digits); int cutAt = -1;
        for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals("|")) cutAt = i;
        if (gap > 0 && cutAt > 0 && cutAt < all.size() - 1) { b.bottom(all.subList(0, cutAt), 0, 7.25f); b.bottom(all.subList(cutAt + 1, all.size()), 7.25f + gap, 7.75f); }
        else b.bottom(all, 0, 15 + gap);
        b.rows++;
        return b;
    }

    /**
     * A column keyboard of data/boards.json: « code x y » per key, the thumb keys left out since the user's row
     * replaces them. The two halves stand `gap` units apart whatever the real keyboard leaves between them.
     */
    static Board columns(Layout l, String[][] keys, float gap, boolean digits, String bottom) {
        Board b = new Board(); float left = 1e9f, top = 1e9f, end = 0, start = 1e9f, low = 0, middle = 0; boolean own = false;
        for (String[] k : keys) { if (k[0].startsWith("Digit")) own = true; if (k[0].equals("KeyT") || k[0].equals("KeyY")) middle += Float.parseFloat(k[1]) / 2; }
        List<String[]> use = new ArrayList<String[]>();
        for (String[] k : keys) {
            boolean number = k[0].startsWith("Digit") || k[0].equals("Backquote") || k[0].equals("Minus") || k[0].equals("Equal");
            if (own && number && Float.parseFloat(k[3]) < 2 && !digits) continue;
            if (function(k[0]) < 0 && !l.rows.containsKey(k[0])) continue;
            boolean taken = false; // Where a layout uses an outer key, it replaces the Shift drawn at its place.
            for (int i = 0; i < use.size(); i++) if (use.get(i)[1].equals(k[1]) && use.get(i)[2].equals(k[2])) { if (function(k[0]) < 0) use.set(i, k); taken = true; }
            if (taken) continue;
            use.add(k); float x = Float.parseFloat(k[1]), y = Float.parseFloat(k[2]);
            left = Math.min(left, x); top = Math.min(top, y); low = Math.max(low, y + 1);
            if (x < middle) end = Math.max(end, x + 1); else start = Math.min(start, x);
        }
        float down = digits && !own ? 1 : 0, close = start - end - gap;
        if (down > 0) {
            float w = end - left; for (int i = 0; i < 10; i++) { float u = w / 5; Key k = b.put(TEXT, SYM[0][i], i < 5 ? i * u : w + gap + (i - 5) * u, u); k.y = 0; }
        }
        for (String[] k : use) {
            float x = Float.parseFloat(k[1]), y = Float.parseFloat(k[2]) - top + down; int f = function(k[0]);
            Key q = b.put(f < 0 ? CHAR : f, f < 0 ? k[0] : null, x - left - (x < middle ? 0 : close), 1); q.y = y;
        }
        b.deep = low - top + down; b.rows = (int) Math.ceil(b.deep);
        List<Bottom.Cell> all = b.last(bottom, l, digits); int cutAt = -1; float half = end - left, w = b.width;
        for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals("|")) cutAt = i;
        int from = b.keys.size(), rows = b.rows;
        b.extra(l, w, true);
        if (gap > 0 && cutAt > 0 && cutAt < all.size() - 1) { b.bottom(all.subList(0, cutAt), 0, half); b.bottom(all.subList(cutAt + 1, all.size()), half + gap, w - half - gap); }
        else b.bottom(all, 0, w);
        for (int i = from; i < b.keys.size(); i++) b.keys.get(i).y -= rows - b.deep;
        b.deep += b.rows - rows + 1; b.rows++;
        return b;
    }
    private static int function(String code) {
        return code.startsWith("Shift") ? SHIFT : code.equals("Tab") ? TAB : code.equals("CapsLock") ? STAR : code.equals("Enter") ? ENTER : code.equals("Backspace") ? BACK : -1;
    }

    /** The letters only, for a narrow screen; `sym` is the page of digits and signs. */
    static Board compact(Layout l, boolean digits, boolean sym, String bottom) {
        Board b = new Board();
        List<String[]> lines = new ArrayList<String[]>();
        if (sym) for (String[] r : SYM) lines.add(r);
        else {
            if (digits) lines.add(SYM[0]);
            String[][] all = { R1, R2, R3 };
            for (int r = 0; r < 3; r++) {
                List<String> k = new ArrayList<String>();
                for (int i = 0; i < all[r].length; i++) {
                    boolean core = r == 2 ? i > 0 : i < 10;
                    if (l.rows.containsKey(all[r][i]) && (core || Layout.letter(l.rows.get(all[r][i])[0]))) k.add(all[r][i]);
                }
                lines.add(k.toArray(new String[0]));
            }
        }
        float w = 10;
        for (String[] r : lines) w = Math.max(w, r.length);
        for (int n = 0; n < lines.size(); n++) {
            String[] r = lines.get(n);
            boolean text = sym || (digits && n == 0);
            float u = text ? w / r.length : 1, x = (w - r.length * u) / 2;
            for (String c : r) { b.put(text ? TEXT : CHAR, c, x, u); x += u; }
            b.rows++;
        }
        if (!sym) b.extra(l, w, false);
        if (sym) { b.bottom(Bottom.parse("page:1.6,emoji:1.2,space:4,word:1.2,back:1.5,enter:1.5"), 0, w); }
        else b.bottom(b.last(bottom, l, digits), 0, w);
        b.rows++;
        return b;
    }

    /** The user's row, kept usable: ★ and Enter are always somewhere, digits stay in reach when their row is hidden, and a layout without AltGr gets the page of signs. */
    private List<Bottom.Cell> last(String bottom, Layout l, boolean digits) {
        List<Bottom.Cell> r = Bottom.parse(bottom); boolean page = false, any = false;
        for (Bottom.Cell c : r) { if (c.id.equals("alt") && !l.altgr) { c.id = page ? "tab" : "page"; } page |= c.id.equals("page"); any |= !c.id.equals("|"); }
        if (!any) { r.clear(); r.add(new Bottom.Cell("space", 4)); r.add(new Bottom.Cell("back", 1)); }
        boolean star = false, enter = false;
        for (Bottom.Cell c : r) { star |= c.id.equals("star"); enter |= c.id.equals("enter"); }
        for (Key k : keys) { star |= k.kind == STAR; enter |= k.kind == ENTER; }
        if (!star) r.add(Math.min(1, r.size()), new Bottom.Cell("star", 1.2f));
        if (!enter) r.add(new Bottom.Cell("enter", 1.4f));
        if (!digits && !page) r.add(0, new Bottom.Cell("page", 1.2f));
        return r;
    }
    private void bottom(List<Bottom.Cell> l, float from, float w) {
        float sum = 0, x = from; for (Bottom.Cell c : l) if (!c.id.equals("|")) sum += c.w;
        for (Bottom.Cell c : l) if (!c.id.equals("|")) { put(Bottom.kind(c.id), null, x, c.w * w / sum); x += c.w * w / sum; }
    }

    /** The letters whose key the drawn keyboard lacks: under the thumbs of a split one, or beyond its columns. */
    private void extra(Layout l, float w, boolean whole) {
        List<String> k = new ArrayList<String>();
        for (String c : l.rows.keySet()) {
            boolean known = c.equals("Space");
            if (!whole) for (String[] r : new String[][] { R0, R1, R2, R3 }) for (String x : r) known |= x.equals(c);
            for (Key q : keys) known |= c.equals(q.code);
            if (!known && Layout.letter(l.rows.get(c)[0])) k.add(c);
        }
        if (k.isEmpty()) return;
        float u = Math.min(2, w / k.size()), x = (w - u * k.size()) / 2;
        for (String c : k) { put(CHAR, c, x, u); x += u; }
        rows++;
    }
}

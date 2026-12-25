package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.SystemClock;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Draws the keyboard and turns touches into keys. It never touches the text itself: Host does. */
final class KeyboardView extends View {
    static final int HOLD_MS = 320;
    interface Host {
        void value(String v); void enter(); void back(); void move(int by); void tab(); void nextKeyboard(); void hide(); void word(); void emojis(); void list(); void settings();
        void tool(int i); void voice(); void speak(); void clips(); void paste(String text);
        /** A key was tapped in the preview. */
        void edit(String code);
    }
    private static final class Finger { Board.Key key; float x, y; boolean done, moved, inside; int typed, swipe; List<String> pick; int at; Runnable hold; RectF pop; }

    final Host host; private final Handler hand = new Handler(); private final float dp;
    private Layout layout; private Board board; private boolean sym, compact; String state = ""; private boolean bubble, still; private float unit, rowH, side, gap, shiftX; float bar;
    int shift, alt; private long shiftAt, altAt; String dead; List<Tip> tips = new ArrayList<Tip>(); boolean listening;
    private final List<RectF> tipBoxes = new ArrayList<RectF>(), toolBoxes = new ArrayList<RectF>(); static final String[] TOOLS = { Icons.UNDO, Icons.ALL, Icons.COPY, Icons.PASTE, Icons.CLIPS, Icons.SPEAK, Icons.VOICE }, TOOL_NAMES = { "Annuler", "Tout sélectionner", "Copier", "Coller", "Presse-papiers", "Lire à voix haute", "Dictée" }; private final List<Integer> tools = new ArrayList<Integer>(); private final RectF nameBox = new RectF(), gearBox = new RectF();
    private final Map<Integer, Finger> fingers = new HashMap<Integer, Finger>(); private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    int cBack, cInk; int cKey, cFn, cEnter, HOT = 0xffff7a59; private int cDim, cHit, cEnterInk, HOTINK = 0xff2b0d04; private Runnable repeat;
    /** How the keys are drawn. */
    static final String[] LOOKS = { "relief", "flat", "outline", "bare" }, LOOK_NAMES = { "En relief", "Plates", "Contour seul", "Lettres sans touche" };
    static final String[] FONTS = { "sans-serif", "sans-serif-condensed", "serif", "monospace", "casual" }, FONT_NAMES = { "Simple", "Étroite", "Avec empattements", "Machine à écrire", "Manuscrite" };
    private String look; private Typeface face, bold; private boolean capitals, bumps, named, geared; private float round, space, lines, scale, below; private boolean second; private int solid;
    private static final String[] ACCENTS = { "aàâäæáãå", "eéèêë", "iîïíì", "oôöœóòõ", "uùûüú", "cç", "nñ", "yÿý", "sß" };

    KeyboardView(Context c, Host h) { super(c); host = h; dp = getResources().getDisplayMetrics().density; setClickable(true); setHapticFeedbackEnabled(true); }

    private SharedPreferences prefs() { return Store.prefs(getContext()); }

    void setLayout(Layout l) { layout = l; sym = false; dead = null; shift = alt = 0; build(getWidth()); requestLayout(); invalidate(); }
    void rebuild() { build(getWidth()); }
    int level() { return (shift > 0 ? 1 : 0) + (alt > 0 ? 2 : 0); }
    void used() {
        boolean s = false, a = false;
        for (Finger f : fingers.values()) if (f.inside) { f.typed++; s |= f.key.kind == Board.SHIFT; a |= f.key.kind == Board.ALT; }
        if (shift == 1 && !s) shift = 0; if (alt == 1 && !a) alt = 0;
    }
    /** Whether a finger is keeping a layer open. */
    boolean kept() { for (Finger f : fingers.values()) if (f.inside) return true; return false; }

    private void build(int w) {
        SharedPreferences s = prefs(); colors(s); if (layout == null || w == 0) return;
        boolean open = state.isEmpty() ? w / dp >= Store.WIDE : state.equals("open"); String e = open ? "Open" : "Fold", shape = s.getString("shape" + e, open ? "iso" : "compact");
        compact = shape.equals("compact"); bubble = s.getBoolean("bubble", true); boolean digits = s.getBoolean("digits" + e, true); String last = s.getString("last" + e, s.getBoolean("dead" + e, true) ? "show" : "hide"); boolean hidden = last.equals("hide");
        side = s.getInt("side" + e, open ? 8 : 3) * dp;
        float cut = compact ? 0 : s.getInt("gap" + e, open ? 14 : 0) / 100f, size = s.getInt("width" + e, 100) / 100f; int hand = s.getInt("hand" + e, 0);
        gap = cut * 15 / (1 - cut); String row = s.getString("row" + e, open ? Bottom.ISO : Bottom.COMPACT);
        board = sym ? Board.signs() : compact ? Board.compact(layout, digits, row, last, s.getString("middle" + e, "right")) : shape.equals("iso") || shape.equals("ansi") ? Board.iso(layout, gap, digits, row, shape.equals("ansi"), hidden) : Board.columns(layout, Store.board(getContext(), shape), cut * 12 / (1 - cut), digits, row, hidden);
        float all = w - 2 * side, used = all * size; shiftX = hand == 1 ? 0 : hand == 2 ? all - used : (all - used) / 2; side += shiftX;
        unit = used / board.width; bar = s.getBoolean("bar", true) ? s.getInt("barHeight", 48) * dp : 0; below = s.getInt("below" + e, 4) * dp; named = s.getBoolean("barName", true); geared = s.getBoolean("barGear", true);
        look = s.getString("look", LOOKS[0]); capitals = s.getBoolean("capitals", false); bumps = s.getBoolean("bumps", false); String font = s.getString("font", FONTS[0]); face = Typeface.create(font, s.getBoolean("heavy", false) ? Typeface.BOLD : Typeface.NORMAL); bold = Typeface.create(font, Typeface.BOLD);
        float screen = getResources().getDisplayMetrics().heightPixels;
        rowH = Math.min(s.getInt("height" + e, 54) * dp, (Math.max(screen * .55f, 260 * dp) - bar) / board.height());
        round = s.getInt("round", 9) * dp; space = s.getInt("space", 5) * dp / 2; lines = s.getInt("lines", s.getInt("space", 7)) * dp / 2; scale = s.getInt("text", 100) / 100f; second = s.getBoolean("second", true); solid = s.getInt("solid", 100) * 255 / 100;
    }
    /** The colors of the theme; they need no size, so what stands behind the keys can ask for them first. */
    private void colors(SharedPreferences s) {
        boolean night = night(getContext());
        cBack = night ? 0xff1d1f22 : 0xffe4e7ec; cKey = night ? 0xff393b3e : 0xffffffff; cFn = night ? 0xff474a4c : 0xffcbd2dc; cInk = night ? 0xfff0f1f3 : 0xff17191c;
        HOT = 0xffff7a59; HOTINK = 0xff2b0d04;
        cDim = night ? 0xffb9bec5 : 0xff565d67; cHit = night ? 0xff6b7076 : 0xffb3bfd1; cEnter = night ? 0xffaec6f8 : 0xff2b5fc4; cEnterInk = night ? 0xff10284f : 0xffffffff;
        if (s.getString("theme", "system").equals("custom")) {
            cBack = s.getInt("cBack", 0xff0d3338); cKey = s.getInt("cKey", 0xff1f4d53); cFn = s.getInt("cFn", mix(cKey, cBack, .45f)); HOT = s.getInt("cHot", 0xffff7a59); cEnter = s.getInt("cEnter", HOT);
            cInk = s.getInt("cText", ink(cKey)); cDim = mix(cInk, cKey, .3f); cHit = mix(cKey, cInk, .35f); HOTINK = ink(HOT); cEnterInk = ink(cEnter);
        } else if (s.getString("theme", "system").equals("dynamic") && android.os.Build.VERSION.SDK_INT >= 31) {
            Context c = getContext(); cBack = c.getColor(night ? android.R.color.system_neutral1_900 : android.R.color.system_neutral2_100); cKey = c.getColor(night ? android.R.color.system_neutral2_800 : android.R.color.system_neutral1_10); cFn = c.getColor(night ? android.R.color.system_accent2_700 : android.R.color.system_accent2_200);
            HOT = c.getColor(night ? android.R.color.system_accent3_200 : android.R.color.system_accent3_600); cEnter = c.getColor(night ? android.R.color.system_accent1_200 : android.R.color.system_accent1_600); cInk = ink(cKey); cDim = mix(cInk, cKey, .3f); cHit = mix(cKey, cInk, .35f); HOTINK = ink(HOT); cEnterInk = ink(cEnter);
        }
    }
    static boolean night(Context c) {
        String t = Store.prefs(c).getString("theme", "system");
        return t.equals("dark") || (!t.equals("light") && (c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES);
    }
    private static int mix(int a, int b, float t) { int r = 0xff000000; for (int i = 0; i < 24; i += 8) r |= Math.round((a >> i & 255) * (1 - t) + (b >> i & 255) * t) << i; return r; }
    private static double lum(int c) { double l = 0; double[] w = { .0722, .7152, .2126 }; for (int i = 0; i < 3; i++) { double v = (c >> i * 8 & 255) / 255.0; l += w[i] * (v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4)); } return l; }
    /** Black or white, whichever reads best on a colour. */
    static int ink(int c) { return lum(c) > .18 ? 0xff101214 : 0xffffffff; }
    private int see(int c) { return (c & 0xffffff) | ((c >>> 24) * solid / 255) << 24; }
    @Override protected void onMeasure(int ws, int hs) {
        int w = MeasureSpec.getSize(ws); build(w);
        setMeasuredDimension(w, board == null ? (int) bar : (int) (bar + board.height() * rowH + below + 4 * dp));
    }
    @Override protected void onSizeChanged(int w, int h, int ow, int oh) { build(w); }

    private void box(Board.Key k, RectF r) {
        float in = space;
        r.set(side + k.x * unit + in, bar + k.y * rowH + lines, side + (k.x + k.w) * unit - in, bar + (k.y + k.h) * rowH - lines);
    }
    private String value(Board.Key k, int level) { return k.kind == Board.TEXT ? k.code : k.kind == Board.CHAR ? layout.at(k.code, level) : null; }

    private void text(Canvas c, String s, float x, float y, float size, float max, int color, boolean bold) {
        p.setTypeface(bold ? this.bold : face); p.setTextSize(size); p.setColor(color); p.setTextAlign(Paint.Align.CENTER);
        float w = p.measureText(s); if (w > max) p.setTextSize(size * max / w);
        c.drawText(s, x, y - (p.descent() + p.ascent()) / 2, p);
    }
    private int groundInk;
    /** The body of a key; `strong` ones keep their color in every look. */
    private void key(Canvas c, RectF r, int fill, boolean on, boolean strong) {
        float x = Math.min(round, r.height() / 2); groundInk = solid > 0 && prefs().getString("back", "").isEmpty() ? cInk : 0xffffffff; if (prefs().getString("back", "").isEmpty() && prefs().getString("theme", "system").equals("custom") && !prefs().contains("cText")) groundInk = ink(cBack);
        if (look.equals("bare") && !on && !strong) return;
        if (look.equals("outline") && !on && !strong) { p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(1.2f * dp); p.setColor((groundInk & 0xffffff) | 0x70000000); c.drawRoundRect(r, x, x, p); p.setStyle(Paint.Style.FILL); return; }
        if (look.equals("relief") && (fill >>> 24) > 100) { p.setColor((mix(cBack, 0xff000000, night(getContext()) ? .55f : .28f) & 0xffffff) | (fill & 0xff000000)); c.drawRoundRect(new RectF(r.left, r.top + 1.5f * dp, r.right, r.bottom + 1.5f * dp), x, x, p); }
        p.setColor(fill); c.drawRoundRect(r, x, x, p);
    }
    private String cut(String s, float max) { int n = s.length(); if (p.measureText(s) <= max) return s; while (n > 1 && p.measureText(s.substring(0, n) + "…") > max) n--; return s.substring(0, n) + "…"; }

    @Override protected void onDraw(Canvas c) {
        if (board == null) return;
        drawBar(c);
        RectF r = new RectF(); int lv = level();
        for (Board.Key k : board.keys) {
            box(k, r);
            boolean hit = false; for (Finger f : fingers.values()) hit |= f.key == k && !f.done;
            String v = value(k, lv); boolean isDead = Layout.isDead(v);
            boolean on = (k.kind == Board.VOICE && listening) || (k.kind == Board.SHIFT && shift > 0) || (k.kind == Board.ALT && alt > 0) || (isDead && v.substring(1).equals(dead));
            int fill = k.kind == Board.STAR ? HOT : k.kind == Board.ENTER ? cEnter : k.kind == Board.CHAR || k.kind == Board.TEXT || k.kind == Board.SPACE ? cKey : cFn;
            int ink = k.kind == Board.STAR ? HOTINK : k.kind == Board.ENTER ? cEnterInk : cInk;
            if (on) { fill = cInk; ink = cBack; }
            if (hit && !still) fill = k.kind == Board.STAR ? 0xffffb39f : cHit;
            if (k.kind == Board.CHAR && v == null) fill = (fill & 0xffffff) | 0x55000000;
            key(c, r, on || hit ? fill : see(fill), on || hit, k.kind == Board.STAR || k.kind == Board.ENTER);
            if (look.equals("bare") || look.equals("outline")) { if (!on && k.kind != Board.STAR && k.kind != Board.ENTER) ink = groundInk; }
            float x = r.centerX(), y = r.centerY(), w = r.width() - 4 * dp, big = Math.min(r.height() * .46f, 25 * dp) * scale;
            if (k.kind == Board.CHAR || k.kind == Board.TEXT) {
                String s = k.label != null && !k.label.isEmpty() ? k.label : layout.show(v), a = second && alt == 0 && k.kind == Board.CHAR ? layout.show(layout.at(k.code, 2)) : "", u = "";
                String b0 = layout.at(k.code == null ? "" : k.code, 0), b1 = k.kind == Board.CHAR ? layout.at(k.code, 1) : null;
                if (second && lv == 0 && b1 != null && !Layout.letter(b0) && !layout.show(b1).equals(s)) u = layout.show(b1);
                if (a.equals(s)) a = "";
                boolean small = r.width() < 30 * dp; if (capitals && Layout.letter(v)) s = Hotstrings.upper(s);
                if (bumps && (code(k, "KeyF") || code(k, "KeyJ"))) { p.setColor(cDim); c.drawRoundRect(new RectF(x - 6 * dp, r.bottom - 6 * dp, x + 6 * dp, r.bottom - 4 * dp), dp, dp, p); }
                text(c, s, x, y, big, w, isDead && !on ? HOT : ink, false);
                float t = Math.max(11 * dp, r.height() * .24f);
                if (!a.isEmpty() && !small) text(c, a, r.right - 8 * dp, r.bottom - 9 * dp, t, 14 * dp, cDim, false);
                if (!u.isEmpty() && !small) text(c, u, r.left + 8 * dp, r.top + 9 * dp, t, 14 * dp, cDim, false);
            } else if (k.kind == Board.SPACE) text(c, layout.name, x, y, 13 * dp, w, cDim, false);
            else if (k.kind == Board.ALT || k.kind == Board.PAGE || k.kind == Board.STAR) text(c, k.kind == Board.ALT ? "AltGr" : k.kind == Board.STAR ? "★" : sym ? "abc" : "?123", x, y, k.kind == Board.STAR ? Math.min(big, 22 * dp) : 14 * dp, w, ink, false);
            else if (k.kind == Board.WORD) { Icons.draw(c, Icons.BACK, x, y - 6 * dp, Math.min(w, 20 * dp), ink, false); text(c, "mot", x, y + 11 * dp, 12 * dp, w, ink, false); }
            else Icons.draw(c, icon(k.kind), x, y, Math.min(w, Math.min(r.height() * .5f, 24 * dp)), ink, k.kind == Board.SHIFT && shift > 0);
            if ((k.kind == Board.SHIFT && shift == 2) || (k.kind == Board.ALT && alt == 2)) { p.setColor(HOT); c.drawRect(r.left + 9 * dp, r.bottom - 7 * dp, r.right - 9 * dp, r.bottom - 4 * dp, p); }
        }
        for (Finger f : fingers.values()) if (f.pick != null) drawPick(c, f);
            else if (bubble && !f.done && f.key.kind == Board.CHAR && value(f.key, lv) != null) {
                box(f.key, r); float w = Math.max(r.width(), 50 * dp), x = Math.max(w / 2 + 2 * dp, Math.min(getWidth() - w / 2 - 2 * dp, r.centerX())), y = Math.max(0, r.top - 62 * dp);
                RectF b = new RectF(x - w / 2, y, x + w / 2, y + 58 * dp); p.setColor(cInk); c.drawRoundRect(b, 12 * dp, 12 * dp, p); text(c, layout.show(value(f.key, lv)), x, b.centerY(), 30 * dp, w - 8 * dp, cBack, false);
            }
    }
    private static boolean code(Board.Key k, String code) { return code.equals(k.code); }
    private static String icon(int k) {
        switch (k) {
            case Board.SHIFT: return Icons.SHIFT; case Board.BACK: return Icons.BACK; case Board.ENTER: return Icons.ENTER; case Board.GLOBE: return Icons.GLOBE; case Board.LEFT: return Icons.LEFT; case Board.RIGHT: return Icons.RIGHT;
            case Board.HIDE: return Icons.HIDE; case Board.TAB: return Icons.TAB; case Board.EMOJI: return Icons.EMOJI; case Board.VOICE: return Icons.VOICE; case Board.SPEAK: return Icons.SPEAK; case Board.CLIPS: return Icons.CLIPS; case Board.SETTINGS: return Icons.SETTINGS;
            case Board.LAYOUTS: return Icons.GRID; case Board.UNDO: return Icons.UNDO; case Board.ALL: return Icons.ALL; case Board.COPY: return Icons.COPY; case Board.PASTE: return Icons.PASTE;
            default: throw new IllegalArgumentException("key " + k);
        }
    }
    private void drawBar(Canvas c) {
        tipBoxes.clear(); toolBoxes.clear(); tools.clear(); nameBox.setEmpty(); gearBox.setEmpty(); if (bar == 0) return;
        float top = 5 * dp, bottom = bar - 3 * dp, w = getWidth(), round = Math.min(this.round, (bottom - top) / 2);
        gearBox.set(geared ? w - 48 * dp : w - 4 * dp, top, w - 4 * dp, bottom); if (geared) Icons.draw(c, Icons.SETTINGS, gearBox.centerX(), gearBox.centerY(), 24 * dp, cInk, false);
        if (named) {
            p.setTypeface(bold); p.setTextSize(14 * dp); String n = cut(layout.name, w * .32f) + "  ▾"; float nw = p.measureText(n) + 22 * dp;
            nameBox.set(4 * dp, top, 4 * dp + nw, bottom); p.setColor(see(cFn)); c.drawRoundRect(nameBox, round, round, p); text(c, n, nameBox.centerX(), nameBox.centerY(), 14 * dp, nw, cInk, true);
        }
        float x = named ? nameBox.right + 6 * dp : 4 * dp;
        for (Tip e : tips) {
            p.setTypeface(face); p.setTextSize(14 * dp); float pic = e.picture == null ? 0 : bottom - top - 8 * dp;
            boolean copied = e.hint.equals(Icons.CLIPS); if (copied) pic = 24 * dp;
            String s = cut((e.hint.isEmpty() || copied ? "" : e.hint + "  ") + e.label, 210 * dp); float sw = p.measureText(s) + 22 * dp + pic;
            if (x + sw > gearBox.left) break;
            RectF r = new RectF(x, top, x + sw, bottom); p.setColor(see(cKey)); c.drawRoundRect(r, round, round, p);
            if (e.picture != null) c.drawBitmap(e.picture, null, new RectF(x + 4 * dp, top + 4 * dp, x + 4 * dp + pic, bottom - 4 * dp), p);
            if (copied) Icons.draw(c, Icons.CLIPS, x + 20 * dp, r.centerY(), 20 * dp, cInk, false);
            text(c, s, r.centerX() + pic / 2, r.centerY(), 14 * dp, sw, cInk, false); tipBoxes.add(r); x = r.right + 5 * dp;
        }
        if (!tips.isEmpty()) return;
        for (int i = 0; i < TOOLS.length; i++) if (prefs().getBoolean("tool" + i, true)) tools.add(i);
        // On a narrow screen the last ones stay: copy and paste are in the page of copied texts and in every application.
        while (!tools.isEmpty() && (gearBox.left - x) / tools.size() < 40 * dp) tools.remove(0);
        for (int t : tools) { float tw = Math.min((gearBox.left - x) / (tools.size() - toolBoxes.size()), 80 * dp); RectF r = new RectF(x, top, x + tw, bottom); Icons.draw(c, TOOLS[t], r.centerX(), r.centerY(), 23 * dp, look.equals("bare") || look.equals("outline") ? groundInk : cInk, false); toolBoxes.add(r); x += tw; }
    }
    private void drawPick(Canvas c, Finger f) {
        float cell = 46 * dp, round = 10 * dp; RectF b = f.pop; p.setColor(cInk); c.drawRoundRect(b, round, round, p);
        for (int i = 0; i < f.pick.size(); i++) {
            RectF r = new RectF(b.left + i * cell + 3 * dp, b.top + 3 * dp, b.left + (i + 1) * cell - 3 * dp, b.bottom - 3 * dp);
            if (i == f.at) { p.setColor(HOT); c.drawRoundRect(r, round, round, p); }
            text(c, layout.show(f.pick.get(i)), r.centerX(), r.centerY(), 23 * dp, cell - 8 * dp, i == f.at ? HOTINK : cBack, false);
        }
    }

    private Board.Key find(float x, float y) {
        Board.Key best = null; float d = 1e9f; RectF r = new RectF();
        for (Board.Key k : board.keys) {
            box(k, r);
            float dx = Math.max(0, Math.max(r.left - x, x - r.right)), dy = Math.max(0, Math.max(r.top - y, y - r.bottom)), q = dx * dx + dy * dy * 4;
            if (q < d) { d = q; best = k; }
        }
        return d < 26 * dp * 26 * dp ? best : null;
    }
    private void buzz(int kind) {
        if (prefs().getBoolean("sound", false)) ((android.media.AudioManager) getContext().getSystemService(Context.AUDIO_SERVICE)).playSoundEffect(android.media.AudioManager.FX_KEYPRESS_STANDARD);
        if (prefs().getBoolean("vibrate", true)) performHapticFeedback(kind, HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING); }

    /** A picture of the keyboard for the app's page: a tap on a key asks to change it. */
    void preview(String state) { this.state = state; still = true; }
    @Override public boolean onTouchEvent(MotionEvent e) {
        if (still) {
            if (e.getActionMasked() == MotionEvent.ACTION_UP && board != null) { Board.Key k = find(e.getX(), e.getY()); if (k != null && k.kind == Board.CHAR) host.edit(k.code); else if (e.getY() < bar) host.list(); }
            return true;
        }
        int i = e.getActionIndex(), id = e.getPointerId(i);
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN: case MotionEvent.ACTION_POINTER_DOWN: down(id, e.getX(i), e.getY(i)); break;
            case MotionEvent.ACTION_MOVE: for (int j = 0; j < e.getPointerCount(); j++) slide(fingers.get(e.getPointerId(j)), e.getX(j), e.getY(j)); break;
            case MotionEvent.ACTION_UP: case MotionEvent.ACTION_POINTER_UP: up(id); break;
            case MotionEvent.ACTION_CANCEL: stop(); break;
            default: break;
        }
        invalidate();
        return true;
    }
    void stop() { for (Finger f : fingers.values()) if (f.hold != null) hand.removeCallbacks(f.hold); fingers.clear(); if (repeat != null) hand.removeCallbacks(repeat); invalidate(); }

    private void down(int id, float x, float y) {
        if (board == null) return;
        // Fast typing: a second finger ends the key the first one still holds.
        for (Finger o : fingers.values()) if (!o.done && o.pick == null && (o.key.kind == Board.CHAR || o.key.kind == Board.TEXT || o.key.kind == Board.SPACE)) fire(o);
        if (y < bar) {
            buzz(HapticFeedbackConstants.KEYBOARD_TAP);
            if (nameBox.contains(x, y)) host.list(); else if (gearBox.contains(x, y)) host.settings();
            else for (int i = 0; i < tipBoxes.size(); i++) if (tipBoxes.get(i).contains(x, y)) { tips.get(i).run(); return; }
            for (int i = 0; i < toolBoxes.size(); i++) if (toolBoxes.get(i).contains(x, y)) { host.tool(tools.get(i)); return; }
            return;
        }
        final Finger f = new Finger(); f.key = find(x, y); f.x = x; f.y = y;
        if (f.key == null) return;
        fingers.put(id, f); buzz(HapticFeedbackConstants.KEYBOARD_TAP);
        final int kind = f.key.kind;
        if ((kind == Board.SHIFT || kind == Board.ALT) && prefs().getBoolean("momentary", false) && (kind == Board.SHIFT ? shift : alt) != 2) { f.inside = true; f.typed = 0; if (kind == Board.SHIFT) { f.y = shift; shift = 1; } else { f.y = alt; alt = 1; } return; }
        if (kind == Board.BACK || kind == Board.WORD || kind == Board.LEFT || kind == Board.RIGHT) {
            f.done = true; again(kind);
            repeat = new Runnable() { int n; public void run() { again(kind); hand.postDelayed(this, ++n > 12 ? 35 : 75); } };
            hand.postDelayed(repeat, 400);
        } else if (kind == Board.CHAR || kind == Board.TEXT || kind == Board.GLOBE) {
            f.hold = new Runnable() { public void run() { hold(f); invalidate(); } };
            hand.postDelayed(f.hold, prefs().getInt("hold", HOLD_MS));
        }
    }
    private void again(int kind) { if (kind == Board.WORD) { dead = null; host.word(); } else if (kind == Board.BACK) { if (dead != null) dead = null; else host.back(); } else host.move(kind == Board.LEFT ? -1 : 1); invalidate(); }

    private void hold(Finger f) {
        if (f.done) return;
        Set<String> s = new LinkedHashSet<String>(); int lv = level(); String now = value(f.key, lv);
        if (now != null) s.add(now);
        if (f.key.kind == Board.CHAR) for (int l : new int[] { 1, 2, 3, 0 }) if (layout.at(f.key.code, l) != null) s.add(layout.at(f.key.code, l));
        if (now != null) for (String a : ACCENTS) if (a.startsWith(Hotstrings.lower(now))) for (int i = 1; i < a.length(); i++) { String q = a.substring(i, i + 1); s.add(now.equals(a.substring(0, 1)) ? q : Hotstrings.upper(q)); }
        if (s.size() < 2) return;
        f.pick = new ArrayList<String>(s); f.at = 1;
        float cell = 46 * dp, w = cell * f.pick.size(), max = getWidth() - 4 * dp;
        while (w > max) { f.pick.remove(f.pick.size() - 1); w -= cell; }
        RectF r = new RectF(); box(f.key, r);
        float x = Math.max(2 * dp, Math.min(getWidth() - 2 * dp - w, r.centerX() - cell * 1.5f)), y = Math.max(0, r.top - 58 * dp);
        f.pop = new RectF(x, y, x + w, y + 54 * dp); f.x = f.pop.left + cell * 1.5f - r.centerX();
        buzz(HapticFeedbackConstants.LONG_PRESS);
    }
    private void slide(Finger f, float x, float y) {
        if (f == null) return;
        if (f.pick != null) f.at = Math.max(0, Math.min(f.pick.size() - 1, (int) ((x + f.x - f.pop.left) / (46 * dp))));
        else if (f.key.kind == Board.CHAR && !f.done && prefs().getBoolean("swipe", false)) { f.swipe = y - f.y < -rowH * .55f ? 1 : y - f.y > rowH * .55f ? 2 : 0; if (f.swipe != 0 && f.hold != null) hand.removeCallbacks(f.hold); }
        else if (f.key.kind == Board.SPACE && prefs().getBoolean("glide", true)) { int n = (int) ((x - f.x) / (11 * dp)); if (n != 0 && (f.moved || Math.abs(x - f.x) > 22 * dp)) { f.moved = true; f.x += n * 11 * dp; host.move(n); } }
    }
    private void up(int id) { Finger f = fingers.remove(id); if (repeat != null) { hand.removeCallbacks(repeat); repeat = null; } if (f != null) fire(f); }

    private void fire(Finger f) {
        if (f.done) return;
        f.done = true; if (f.hold != null) hand.removeCallbacks(f.hold);
        if (f.pick != null) { String v = f.pick.get(f.at); f.pick = null; host.value(v); return; }
        long t = SystemClock.uptimeMillis();
        if (f.inside) { // Held as a layer: leaving it. Not used: an ordinary tap.
            f.inside = false; if (f.typed > 0) { if (f.key.kind == Board.SHIFT) shift = 0; else alt = 0; return; }
            if (f.key.kind == Board.SHIFT) shift = (int) f.y; else alt = (int) f.y;
        }
        switch (f.key.kind) {
            case Board.TEXT: if (f.key.label != null) { host.paste(f.key.code); break; }
            case Board.CHAR: { String v = value(f.key, f.swipe > 0 ? f.swipe : level()); if (v == null) v = value(f.key, level()); if (v != null) host.value(v); break; }
            case Board.SPACE: if (!f.moved) { String v = level() > 1 ? layout.at("Space", level()) : null; host.value(v == null ? " " : v); } break;
            case Board.STAR: host.value(Hotstrings.MAGIC); break;
            case Board.SHIFT: shift = shift == 0 ? 1 : shift == 1 && t - shiftAt < 400 ? 2 : 0; shiftAt = t; break;
            case Board.ALT: alt = alt == 0 ? 1 : alt == 1 && t - altAt < 400 ? 2 : 0; altAt = t; break;
            case Board.PAGE: sym = !sym; alt = 0; build(getWidth()); requestLayout(); break;
            case Board.ENTER: host.enter(); break;
            case Board.TAB: host.tab(); break;
            case Board.GLOBE: host.nextKeyboard(); break;
            case Board.HIDE: host.hide(); break;
            case Board.EMOJI: host.emojis(); break;
            case Board.VOICE: host.voice(); break; case Board.SPEAK: host.speak(); break; case Board.CLIPS: host.clips(); break;
            case Board.SETTINGS: host.settings(); break; case Board.LAYOUTS: host.list(); break; case Board.UNDO: host.tool(0); break; case Board.ALL: host.tool(1); break; case Board.COPY: host.tool(2); break; case Board.PASTE: host.tool(3); break;
            default: break;
        }
    }
}

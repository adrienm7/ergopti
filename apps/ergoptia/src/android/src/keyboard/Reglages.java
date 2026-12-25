package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.InputMethodInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;

/** The page of the app, in tabs: turn the keyboard on, choose a layout, shape it, color it, set how it types. */
public final class Reglages extends Activity implements SharedPreferences.OnSharedPreferenceChangeListener, KeyboardView.Host {
    static final String[] TABS = { "Accueil", "Disposition", "Clavier", "Thème", "Frappe", "Hotstrings", "Outils" };
    private static final String[] TAB_ICONS = { Icons.HOME, Icons.GLOBE, Icons.GRID, Icons.COLORS, Icons.TYPE, Icons.BOLT, Icons.SETTINGS };
    private static final int HOME = 0, LAYOUTS = 1, KEYS = 2, THEME = 3, TYPING = 4, HOTSTRINGS = 5, EXTRAS = 6;
    private static final int GROUND = 1, PHOTOS = 2, MICRO = 3, LAYOUT = 4, SAVE = 5, RESTORE = 6; private static final String VIDEO = "video"; private static final long GROUND_MAX = 60L << 20; private static final int FILE_MAX = 8 << 20;
    private static final int[][] PRESETS = { { 0xff0d3338, 0xff1f4d53, 0xffff7a59 }, { 0xff000000, 0xff1c1c1e, 0xff8ab4f8 }, { 0xfff7f3ea, 0xffffffff, 0xffb8451f }, { 0xff2b1b3d, 0xff47305f, 0xffffc857 }, { 0xffdcefe3, 0xffffffff, 0xff1b7f4b }, { 0xff3a0d18, 0xff61202f, 0xffffa3b1 }, { 0xff10233f, 0xff20406b, 0xff7fd8ff }, { 0xffffe3ec, 0xffffffff, 0xffc2185b }, { 0xff1a1a1a, 0xff2d2d2d, 0xffffd400 }, { 0xff282a36, 0xff44475a, 0xffbd93f9 }, { 0xff2e3440, 0xff4c566a, 0xff88c0d0 }, { 0xfffdf6e3, 0xffeee8d5, 0xff268bd2 } };

    private Ui ui; private Dialogues ask; private SharedPreferences prefs; private int tab; private boolean open, seen;
    private LinearLayout strip, body; private ScrollView scroll; private HorizontalScrollView strips; private Clavier.Frame frame; private KeyboardView picture; private Fond ground; private Switch captures;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b); prefs = Store.prefs(this); ui = new Ui(this); ask = new Dialogues(ui); tab = b == null ? HOME : b.getInt("tab"); open = b == null ? wide() : b.getBoolean("open");
        LinearLayout all = new LinearLayout(this); all.setOrientation(LinearLayout.VERTICAL); all.setBackgroundColor(ui.page); all.setFitsSystemWindows(true);
        TextView t = ui.text(label(), 24, ui.ink, true); t.setPadding(ui.px(20), ui.px(14), ui.px(20), ui.px(8)); all.addView(t);
        strips = new HorizontalScrollView(this); strips.setHorizontalScrollBarEnabled(false); strips.setFillViewport(true); strip = new LinearLayout(this); strip.setPadding(ui.px(12), 0, ui.px(12), ui.px(8)); strips.addView(strip); all.addView(strips, new LinearLayout.LayoutParams(-1, -2));
        for (int i = 0; i < TABS.length; i++) strip.addView(tab(i), new LinearLayout.LayoutParams(-2, -2));
        frame = new Clavier.Frame(this); ground = new Fond(this); picture = new KeyboardView(this, this); picture.preview(open ? "open" : "fold"); picture.setLayout(Store.layout(this));
        frame.addView(ground, new ViewGroup.LayoutParams(-1, -1)); frame.addView(picture, new ViewGroup.LayoutParams(-1, -2)); all.addView(frame, new LinearLayout.LayoutParams(-1, -2));
        scroll = new ScrollView(this); body = new LinearLayout(this); body.setOrientation(LinearLayout.VERTICAL); int side = Math.max(ui.px(16), (getResources().getDisplayMetrics().widthPixels - ui.px(680)) / 2); body.setPadding(side, 0, side, ui.px(40)); scroll.addView(body);
        all.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1)); setContentView(all); show(tab);
    }
    @Override protected void onSaveInstanceState(Bundle b) { super.onSaveInstanceState(b); b.putInt("tab", tab); b.putBoolean("open", open); }
    private boolean wide() { return getResources().getDisplayMetrics().widthPixels / ui.dp >= Store.WIDE; }
    private String label() { return getApplicationInfo().loadLabel(getPackageManager()).toString(); }

    private View tab(final int i) {
        LinearLayout l = new LinearLayout(this); l.setOrientation(LinearLayout.VERTICAL); l.setGravity(Gravity.CENTER); l.setMinimumWidth(ui.px(76)); l.setMinimumHeight(ui.px(58)); l.setPadding(ui.px(10), ui.px(6), ui.px(10), ui.px(6));
        l.addView(new Ui.Picture(this, TAB_ICONS[i], ui.dim, ui.px(24))); TextView t = ui.text(TABS[i], 13, ui.dim, true); t.setPadding(0, ui.px(3), 0, 0); t.setGravity(Gravity.CENTER); l.addView(t); l.setContentDescription(TABS[i]);
        l.setOnClickListener(new Act() { void run() { show(i); } }); return l;
    }
    /** Opens a tab. Its content is made again each time, so it always tells the current settings. */
    void show(int i) {
        final boolean same = i == tab && body.getChildCount() > 0; final int at = scroll.getScrollY(); tab = i; captures = null;
        for (int k = 0; k < TABS.length; k++) { LinearLayout l = (LinearLayout) strip.getChildAt(k); boolean on = k == i; ui.press(l, on ? ui.soft : 0, ui.px(16)); ((Ui.Picture) l.getChildAt(0)).tint(on ? ui.hot : ui.dim); ((TextView) l.getChildAt(1)).setTextColor(on ? ui.hot : ui.dim); l.setSelected(on); }
        body.removeAllViews(); ui.begin(body); frame.setVisibility(i == LAYOUTS || i == KEYS || i == THEME ? View.VISIBLE : View.GONE);
        if (i != KEYS && open != wide()) state(wide());
        switch (i) { case HOME: home(); break; case LAYOUTS: layouts(); break; case KEYS: keys(); break; case THEME: theme(); break; case TYPING: typing(); break; case HOTSTRINGS: hotstrings(); break; default: extras(); break; }
        scroll.post(new Runnable() { public void run() { scroll.scrollTo(0, same ? at : 0); View v = strip.getChildAt(tab); strips.smoothScrollTo(v.getLeft() - (strips.getWidth() - v.getWidth()) / 2, 0); } });
    }
    private final Act again = new Act() { void run() { show(tab); } };
    private void state(boolean open) { this.open = open; picture.preview(open ? "open" : "fold"); redraw(); }
    private void redraw() { picture.rebuild(); picture.requestLayout(); picture.invalidate(); ground.refresh(picture.cBack); }

    // ----- Home -----

    private InputMethodManager ime() { return (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE); }
    private void home() {
        boolean on = false; for (InputMethodInfo i : ime().getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
        String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD); boolean mine = on && now != null && now.startsWith(getPackageName() + "/");
        ui.card(mine ? "Le clavier est prêt" : "Mise en route");
        if (mine) ui.note("✓ Activé et utilisé dans toutes les applications.");
        else {
            ui.note(on ? "✓ Clavier activé. Il reste à le choisir." : "Deux étapes : l’activer dans Android, puis le choisir.");
            if (!on) ui.button("1. Activer « " + label() + " »", true, new Act() { void run() { system(); } });
            else ui.button("2. Choisir « " + label() + " »", true, new Act() { void run() { ime().showInputMethodPicker(); } });
        }
        ui.link("Claviers d’Android", "Activer ou retirer un clavier", "", new Act() { void run() { system(); } });
        if (mine) ui.link("Changer de clavier", "", "", new Act() { void run() { ime().showInputMethodPicker(); } });
        ui.card("Essai"); EditText t = ui.field("Écrire ici : bjr★, etait, mel…", true); t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES); t.setMinLines(3);
        ui.note("bjr★ donne bonjour, etait donne était. Effacer juste après rend le texte tapé.");
        ui.card("Raccourcis"); ui.link("Disposition", "", Store.layout(this).name, go(LAYOUTS)); ui.link("Forme et rangées", "", "", go(KEYS)); ui.link("Couleurs et fond", "", "", go(THEME)); ui.link("Mes hotstrings", "", "" + mine().size(), go(HOTSTRINGS));
        ui.card("Vie privée"); ui.note("L’application n’a pas la permission d’aller sur Internet et n’enregistre rien de ce qui est tapé. Hotstrings et suggestions sont coupées dans les champs de mot de passe. La dictée et la lecture passent par le moteur choisi : celui d’Android et ceux des autres applications peuvent utiliser Internet.");
    }
    private Act go(final int i) { return new Act() { void run() { show(i); } }; }
    private void system() { startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)); }

    // ----- Layout -----

    private void layouts() {
        final String id = prefs.getString("layout", Store.LAYOUT);
        ui.card("Disposition"); ui.link("Disposition utilisée", "Plus de 800 au choix, avec recherche", Store.layout(this).name, new Act() { void run() { list(); } });
        ui.link("Importer une disposition", "Un fichier .keylayout, ou .json de cette application", "", new Act() { void run() { startActivityForResult(document("*/*"), LAYOUT); } });
        String[] last = prefs.getString("last", "").split(","); List<Store.Item> all = Store.items(this); boolean head = false;
        for (String l : last) for (final Store.Item t : all) if (t.id.equals(l) && !l.equals(id)) { if (!head) { ui.card("Utilisées récemment"); head = true; } ui.link(t.name, Rows.language(t.lang) + " · " + t.source, "", new Act() { void run() { Store.choose(Reglages.this, t.id); show(tab); } }); }
        ui.card("Changer une touche"); ui.note("Un appui sur une touche du dessin permet de changer ce qu’elle écrit, seule, avec Majuscule, avec AltGr et avec les deux.");
        int n = Store.own(this, id).length(); if (n > 0) ui.link("Remettre les touches d’origine", n == 1 ? "1 touche changée" : n + " touches changées", "", new Act() { void run() { prefs.edit().remove("own_" + id).apply(); show(tab); } });
    }
    @Override public void edit(String code) { ask.key(code); }
    @Override public void list() { ask.layouts(again); }

    // ----- Shape of the keyboard, for each state of a foldable -----

    private void keys() {
        final String e = open ? "Open" : "Fold", line = "row" + e, row = open ? Bottom.ISO : Bottom.COMPACT; LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2); p.topMargin = ui.px(16);
        body.addView(ui.segments(new String[] { "Écran plié ou étroit", "Écran ouvert" }, open ? 1 : 0, new DialogInterface.OnClickListener() { public void onClick(DialogInterface d, int i) { state(i == 1); show(tab); } }), p);
        ui.card("Format"); String shape = prefs.getString("shape" + e, open ? "iso" : "compact"); boolean compact = shape.equals("compact");
        ui.choice("Géométrie", "ISO, ANSI, colonnes, ErgoDox…", "shape" + e, Store.SHAPES, Store.SHAPE_NAMES, open ? "iso" : "compact", again);
        ui.toggle("Rangée des chiffres", "Masquée, les chiffres restent sur la touche ?⁠123", "digits" + e, true);
        String[] ids = compact ? Board.LAST : new String[] { "show", "hide" }, names = compact ? Board.LAST_NAMES : new String[] { "Affichée", "Masquée" };
        ui.choice("Dernière colonne à droite", "^ et ¨ sur Ergopti", "last" + e, ids, names, prefs.getBoolean("dead" + e, true) ? "show" : "hide", null);
        if (compact) ui.choice("Touche du milieu", "Entre les deux mains, K sur Ergopti", "middle" + e, Board.MIDDLE, Board.MIDDLE_NAMES, "right", null);
        ui.card("Rangée du bas"); ui.link("Modèles", "Quatre rangées toutes prêtes", "", new Act() { void run() { ask.models(line, again); } });
        ui.link("Échanger Majuscule et Entrée", "", "", new Act() { void run() { String s = Bottom.swap(prefs.getString(line, row), "shift", "enter"); if (s != null) prefs.edit().putString(line, s).apply(); else ui.say("Entrée n’est pas dans la rangée du bas : il faut d’abord l’ajouter"); } });
        ui.link("Remettre la rangée d’origine", "", "", new Act() { void run() { prefs.edit().remove(line).apply(); show(tab); } });
        ui.card("Ses touches, de gauche à droite", "− et + changent la largeur, les flèches déplacent. Dictée, emojis, copier, réglages ou un texte au choix : tout peut s’ajouter."); LinearLayout l = new LinearLayout(this); l.setOrientation(LinearLayout.VERTICAL); ui.put(l); ask.lines(l, Bottom.parse(prefs.getString(line, row)), line); ui.begin(body);
        ui.card("Barre du haut"); boolean bar = prefs.getBoolean("bar", true); ui.toggle("Afficher la barre", "Sans elle, plus de suggestions ; les réglages s’ouvrent par l’icône de l’application sur l’écran d’accueil", "bar", true, again);
        if (bar) { ui.toggle("Bouton de la disposition", "", "barName", true); ui.toggle("Bouton des réglages", "", "barGear", true); for (int i = 0; i < KeyboardView.TOOLS.length; i++) ui.toggle(KeyboardView.TOOL_NAMES[i], "", "tool" + i, true); ui.slider("Hauteur de la barre", "", "barHeight", 48, 36, 64, 1); }
        ui.card("Taille et place"); ui.slider("Hauteur des touches", "", "height" + e, 54, 34, 80, 1); ui.slider("Largeur du clavier", " %", "width" + e, 100, 55, 100, 1);
        ui.numbers("Position", "Quand il n’occupe pas toute la largeur", "hand" + e, new int[] { 0, 1, 2 }, new String[] { "Au centre", "À gauche", "À droite" }, 0);
        if (!compact) ui.slider("Écart entre les deux moitiés", " %", "gap" + e, open ? 14 : 0, 0, 35, 1); ui.slider("Marge sur les côtés", "", "side" + e, open ? 8 : 3, 2, 80, 1); ui.slider("Marge sous le clavier", "", "below" + e, 4, 0, 80, 1);
        ui.button("Remettre ce format d’origine", false, new Act() { void run() { SharedPreferences.Editor x = prefs.edit(); for (String k : new String[] { "shape", "digits", "last", "dead", "middle", "row", "height", "width", "hand", "gap", "side", "below" }) x.remove(k + e); x.apply(); show(tab); } });
    }

    // ----- Theme -----

    private void theme() {
        ui.card("Couleurs"); boolean own = android.os.Build.VERSION.SDK_INT >= 31; ui.choice("Thème", "", "theme", own ? new String[] { "system", "light", "dark", "custom", "dynamic" } : new String[] { "system", "light", "dark", "custom" }, own ? new String[] { "Comme le système", "Clair", "Sombre", "Mes couleurs", "Couleurs du fond d’écran" } : new String[] { "Comme le système", "Clair", "Sombre", "Mes couleurs" }, "system", again);
        if (prefs.getString("theme", "system").equals("custom")) { presets(); color("Fond", "cBack", PRESETS[0][0]); color("Touches", "cKey", PRESETS[0][1]); color("Touches spéciales", "cFn", picture.cFn); color("Lettres", "cText", picture.cInk); color("Touche ★", "cHot", PRESETS[0][2]); color("Entrée", "cEnter", picture.cEnter); }
        ui.card("Image de fond"); boolean back = !prefs.getString("back", "").isEmpty();
        ui.link(back ? "Changer le fond" : "Choisir un fond", "Image, GIF ou vidéo du téléphone", "", new Act() { void run() { startActivityForResult(document("*/*").putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", VIDEO + "/*" }), GROUND); } });
        if (back) { ui.link("Retirer le fond", "", "", new Act() { void run() { prefs.edit().remove("back").apply(); Fond.file(Reglages.this).delete(); show(tab); } }); ui.slider("Assombrir le fond", " %", "veil", 25, 0, 90, 1); }
        ui.slider("Opacité des touches", " %", "solid", 100, 0, 100, 1);
        ui.card("Touches"); ui.choice("Style", "", "look", KeyboardView.LOOKS, KeyboardView.LOOK_NAMES, KeyboardView.LOOKS[0], null); ui.slider("Arrondi", "", "round", 9, 0, 30, 1); ui.slider("Espace entre les touches", "", "space", 5, 0, 16, 1); ui.slider("Espace entre les lignes", "", "lines", prefs.getInt("space", 7), 0, 20, 1);
        ui.card("Lettres"); ui.choice("Police", "", "font", KeyboardView.FONTS, KeyboardView.FONT_NAMES, KeyboardView.FONTS[0], null); ui.toggle("Lettres grasses", "", "heavy", false); ui.toggle("Toujours en capitales", "Sur le dessin seulement", "capitals", false); ui.slider("Taille des lettres", " %", "text", 100, 70, 140, 5);
        ui.toggle("Symboles dans les coins", "AltGr en bas à droite, Majuscule en haut à gauche", "second", true); ui.toggle("Grossir la touche appuyée", "", "bubble", true); ui.toggle("Repères sous les index", "Le petit trait des claviers d’ordinateur", "bumps", false);
    }
    private void presets() {
        HorizontalScrollView h = new HorizontalScrollView(this); h.setHorizontalScrollBarEnabled(false); LinearLayout l = new LinearLayout(this); l.setPadding(0, ui.px(12), 0, ui.px(12)); h.addView(l); ui.put(h);
        for (int i = 0; i < PRESETS.length; i++) {
            final int[] c = PRESETS[i]; TextView b = ui.text("Aa", 20, KeyboardView.ink(c[1]), true); b.setGravity(Gravity.CENTER); b.setContentDescription("Palette " + (i + 1)); GradientDrawable g = Ui.shape(c[1], ui.px(14)); g.setStroke(ui.px(5), c[2]); b.setBackground(g);
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(ui.px(64), ui.px(56)); p.rightMargin = ui.px(8); l.addView(b, p);
            b.setOnClickListener(new Act() { void run() { prefs.edit().putInt("cBack", c[0]).putInt("cKey", c[1]).putInt("cHot", c[2]).remove("cFn").remove("cText").remove("cEnter").apply(); show(tab); } });
        }
    }
    private void color(final String name, final String key, final int def) {
        View dot = new View(this); GradientDrawable g = Ui.shape(prefs.getInt(key, def), ui.px(16)); g.setStroke(ui.px(1), ui.dim); dot.setBackground(g); dot.setMinimumWidth(ui.px(32)); dot.setMinimumHeight(ui.px(32));
        LinearLayout r = ui.row(name, "", dot); dot.setLayoutParams(new LinearLayout.LayoutParams(ui.px(32), ui.px(32))); r.setOnClickListener(new Act() { void run() { ask.color(name, key, def, again); } });
    }

    // ----- Typing -----

    private void typing() {
        ui.card("Majuscule et AltGr", "Un appui vaut pour la touche suivante, deux appuis rapides gardent la couche."); ui.toggle("Couche tant que la touche est maintenue", "Relâcher Majuscule ou AltGr en sort", "momentary", false); ui.toggle("Majuscule en début de phrase", "", "caps", true);
        ui.card("Gestes"); ui.slider("Durée de l’appui long", " ms", "hold", KeyboardView.HOLD_MS, 150, 800, 10); ui.toggle("Glisser sur une touche", "Vers le haut : majuscule. Vers le bas : AltGr", "swipe", false); ui.toggle("Glisser sur Espace", "Déplace le curseur", "glide", true);
        ui.card("Corrections"); ui.toggle("Deux espaces font un point", "", "point", true); ui.toggle("Effacer annule un remplacement", "Juste après une hotstring", "undo", true);
        ui.card("Suggestions"); ui.toggle("Mots français", "", "words_fr", true); ui.toggle("Mots anglais", "", "words_en", false); ui.numbers("Nombre de suggestions", "De chaque sorte", "tips", new int[] { 0, 1, 2, 3, 4, 5 }, new String[] { "Aucune", "1", "2", "3", "4", "5" }, 3); ui.toggle("Espace après une suggestion", "", "tipSpace", true);
        ui.card("Retour"); ui.toggle("Vibration", "", "vibrate", true); ui.toggle("Son des touches", "", "sound", false);
        ui.card("Clavier Bluetooth ou USB"); ui.toggle("Même disposition sur ses touches", "", "physical", true);
    }

    // ----- Hotstrings -----

    private List<String[]> mine() { List<String[]> r = new ArrayList<String[]>(); for (String s : Store.mine(this).split("\n")) { int i = s.indexOf('='); if (i > 0) r.add(new String[] { s.substring(0, i).trim(), s.substring(i + 1).trim() }); } return r; }
    private void keep(List<String[]> l) { StringBuilder b = new StringBuilder(); for (String[] h : l) b.append(h[0]).append(" = ").append(h[1]).append('\n'); prefs.edit().putString("mine", b.toString()).apply(); show(tab); }
    private void hotstrings() {
        ui.card("Mes hotstrings", "Une abréviation, puis Espace ou une ponctuation, écrit le texte complet. Finie par ★, elle part tout de suite."); List<String[]> l = mine();
        for (int i = 0; i < l.size(); i++) { final int n = i; ui.link(l.get(i)[0], l.get(i)[1].replace("\\n", " ⏎ "), "", new Act() { void run() { one(n); } }); }
        ui.button("Ajouter une hotstring", true, new Act() { void run() { one(-1); } });
        ui.card("Hotstrings fournies"); for (Store.Family f : Store.FAMILIES) ui.toggle(f.name, f.hint, "family_" + f.id, Store.family(this, f.id));
        ui.link("Chercher dans les hotstrings actives", "Par abréviation ou par texte", "", new Act() { void run() { search(); } });
    }
    /** Adds a hotstring, or changes the one at `n`. */
    private void one(final int n) {
        final List<String[]> l = mine(); LinearLayout v = new LinearLayout(this); v.setOrientation(LinearLayout.VERTICAL); v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0); ui.begin(v);
        final EditText a = ui.field("Abréviation, par exemple adr", false), t = ui.field("Texte complet", true); a.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); if (n >= 0) { a.setText(l.get(n)[0]); t.setText(l.get(n)[1].replace("\\n", "\n")); }
        AlertDialog.Builder d = new AlertDialog.Builder(this).setTitle(n < 0 ? "Nouvelle hotstring" : "Changer la hotstring").setView(v).setNegativeButton("Annuler", null).setPositiveButton("Enregistrer", new DialogInterface.OnClickListener() { public void onClick(DialogInterface x, int w) {
            String k = a.getText().toString().trim(), s = t.getText().toString().trim(); if (k.isEmpty() || s.isEmpty() || k.contains("=")) { ui.say(k.contains("=") ? "Une abréviation ne peut pas contenir =" : "Il faut une abréviation et un texte"); return; }
            String[] h = { k, s.replace("\n", "\\n") }; if (n < 0) l.add(h); else l.set(n, h); keep(l); } });
        if (n >= 0) d.setNeutralButton("Supprimer", new DialogInterface.OnClickListener() { public void onClick(DialogInterface x, int w) { l.remove(n); keep(l); } });
        d.show();
    }
    private static final int FOUND = 100;
    private void search() {
        final List<Hotstrings.Entry> all = Store.hotstrings(this).all; LinearLayout v = new LinearLayout(this); v.setOrientation(LinearLayout.VERTICAL); v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0); ui.begin(v); EditText q = ui.field("Chercher", false);
        final TextView r = ui.text("", 16, ui.ink, false); r.setLineSpacing(ui.px(6), 1); r.setPadding(0, ui.px(8), 0, ui.px(8)); r.setTextIsSelectable(true); ScrollView s = new ScrollView(this); s.addView(r); v.addView(s);
        Dialogues.Typed w = new Dialogues.Typed() { void typed(String t) {
            String k = Words.fold(t.trim()); StringBuilder b = new StringBuilder(); int n = 0; for (Hotstrings.Entry e : all) if (Words.fold(e.trigger).contains(k) || Words.fold(e.output).contains(k)) { if (n++ < FOUND) b.append(e.trigger).append("  →  ").append(e.output.replace("\n", " ⏎ ")).append('\n'); }
            r.setText(n == 0 ? "Aucune hotstring" : n > FOUND ? b + "… et " + (n - FOUND) + " autres" : b.toString()); } };
        w.typed(""); q.addTextChangedListener(w); new AlertDialog.Builder(this).setTitle(all.size() + " hotstrings actives").setView(v).setPositiveButton("Fermer", null).show();
    }

    // ----- Extras -----

    private void extras() {
        ui.card("Captures et presse-papiers"); captures = ui.toggle("Proposer la dernière capture", "Pendant 3 minutes, un appui l’insère. Android demande l’accès aux photos : choisir « Toujours autoriser »", "captures", false, new Act() { void run() { if (prefs.getBoolean("captures", false)) requestPermissions(new String[] { Captures.PERMISSION }, PHOTOS); } });
        ui.numbers("Garder les textes copiés", "Dans l’application seulement, sans les mots de passe signalés", "clipDays", Clips.DAYS, Clips.NAMES, Clips.MONTH);
        ui.card("Dictée"); boolean micro = checkSelfPermission(Dictee.PERMISSION) == PackageManager.PERMISSION_GRANTED; ui.link("Micro", "", micro ? "Autorisé" : "À autoriser", new Act() { void run() { requestPermissions(new String[] { Dictee.PERMISSION }, MICRO); } });
        List<String[]> e = Dictee.engines(this); String[] who = new String[e.size()], say = new String[e.size()]; for (int i = 0; i < who.length; i++) { who[i] = e.get(i)[0]; say[i] = e.get(i)[1]; } ui.choice("Moteur", "", "dictation", who, say, Dictee.engine(this), null);
        ui.choice("Langue", "Aussi pour la lecture", "dictationLanguage", new String[] { "fr-FR", "en-US", "en-GB", "es-ES", "de-DE", "it-IT", "pt-PT" }, new String[] { "Français", "Anglais (États-Unis)", "Anglais (Royaume-Uni)", "Espagnol", "Allemand", "Italien", "Portugais" }, "fr-FR", null);
        ui.card("Lecture à voix haute"); List<ResolveInfo> v = getPackageManager().queryIntentServices(new Intent("android.intent.action.TTS_SERVICE"), 0); who = new String[v.size() + 1]; say = new String[who.length]; who[0] = ""; say[0] = "Celui d’Android";
        for (int i = 0; i < v.size(); i++) { who[i + 1] = v.get(i).serviceInfo.packageName; say[i + 1] = v.get(i).loadLabel(getPackageManager()).toString(); } ui.choice("Moteur", "", "voiceEngine", who, say, "", null);
        ui.toggle("Voix par Internet", "Sinon, seules les voix du téléphone lisent", "voiceNetwork", false); ui.slider("Vitesse", " %", "voiceRate", 100, 50, 250, 10);
        ui.card("Sauvegarde"); ui.link("Exporter les réglages", "Réglages, hotstrings et dispositions importées ; ni textes copiés, ni image de fond", "", new Act() { void run() { startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/json").putExtra(Intent.EXTRA_TITLE, "reglages-clavier.json"), SAVE); } });
        ui.link("Importer des réglages", "Remplace ceux d’aujourd’hui", "", new Act() { void run() { startActivityForResult(document("*/*"), RESTORE); } });
        ui.link("Tout remettre d’origine", "", "", new Act() { void run() { new AlertDialog.Builder(Reglages.this).setTitle("Tout remettre d’origine ?").setMessage("Les réglages, les touches changées et les hotstrings personnelles seront effacés.").setNegativeButton("Annuler", null).setPositiveButton("Effacer", new DialogInterface.OnClickListener() { public void onClick(DialogInterface d, int w) { prefs.edit().clear().apply(); Fond.file(Reglages.this).delete(); recreate(); } }).show(); } });
        try { ui.card("Version"); ui.note(label() + " " + getPackageManager().getPackageInfo(getPackageName(), 0).versionName); } catch (PackageManager.NameNotFoundException x) { throw new IllegalStateException("own package", x); }
    }

    // ----- Files and permissions -----

    private static Intent document(String type) { return new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type); }
    private byte[] read(Uri u) throws IOException {
        InputStream in = getContentResolver().openInputStream(u); ByteArrayOutputStream o = new ByteArrayOutputStream(); byte[] b = new byte[65536]; int n;
        try { while ((n = in.read(b)) > 0) { o.write(b, 0, n); if (o.size() > FILE_MAX) throw new IOException("fichier trop gros"); } } finally { in.close(); }
        return o.toByteArray();
    }
    private void ground(Uri u) throws IOException {
        String m = getContentResolver().getType(u); if (m == null) m = "image/*"; File part = new File(getFilesDir(), "fond.part"); InputStream in = getContentResolver().openInputStream(u); OutputStream out = new FileOutputStream(part); byte[] b = new byte[65536]; int n; long all = 0;
        try { while ((n = in.read(b)) > 0) { all += n; if (all > GROUND_MAX) throw new IOException("fichier de plus de 60 Mo"); out.write(b, 0, n); } } finally { in.close(); out.close(); }
        if (!part.renameTo(Fond.file(this))) throw new IOException("copie impossible");
        SharedPreferences.Editor e = prefs.edit().putString("back", m.startsWith(VIDEO + "/") ? "video" : m.equals("image/gif") ? "gif" : "image").putLong("backAt", System.currentTimeMillis()); if (prefs.getInt("solid", 100) == 100) e.putInt("solid", 60); e.apply();
    }
    @Override protected void onActivityResult(int q, int r, Intent d) {
        super.onActivityResult(q, r, d); if (r != RESULT_OK || d == null || d.getData() == null) return;
        try {
            if (q == LAYOUT) Store.choose(this, Store.importLayout(this, "", read(d.getData())));
            else if (q == GROUND) ground(d.getData());
            else if (q == RESTORE) { Backup.read(this, new String(read(d.getData()), "UTF-8")); ui.say("Réglages importés"); }
            else if (q == SAVE) { OutputStream o = getContentResolver().openOutputStream(d.getData()); try { o.write(Backup.write(this).getBytes("UTF-8")); } finally { o.close(); } ui.say("Réglages exportés"); }
            show(tab);
        } catch (IOException e) { ui.say("Rien n’a changé : " + e.getMessage()); } catch (JSONException e) { ui.say("Fichier refusé : " + e.getMessage()); }
    }
    @Override public void onRequestPermissionsResult(int q, String[] p, int[] r) {
        if (r.length == 0) return; boolean ok = r[0] == PackageManager.PERMISSION_GRANTED;
        if (q == PHOTOS && !ok) { prefs.edit().putBoolean("captures", false).apply(); if (captures != null) captures.setChecked(false); ui.say("Sans l’accès à toutes les photos, la capture ne peut pas être proposée"); }
        if (q == MICRO) { ui.say(ok ? "Micro autorisé" : "Micro refusé : la dictée ne marchera pas"); show(tab); }
    }

    @Override protected void onResume() { super.onResume(); prefs.registerOnSharedPreferenceChangeListener(this); picture.setLayout(Store.layout(this)); redraw(); ground.live(true); if (tab == HOME) show(HOME); }
    @Override protected void onPause() { prefs.unregisterOnSharedPreferenceChangeListener(this); ground.live(false); super.onPause(); }
    @Override public void onWindowFocusChanged(boolean f) { super.onWindowFocusChanged(f); if (f && !seen && tab == HOME) show(HOME); seen = f; }
    @Override public void onSharedPreferenceChanged(SharedPreferences p, String key) { if (key == null || key.equals("layout") || key.startsWith("own_")) picture.setLayout(Store.layout(this)); redraw(); }

    // A picture types nothing.
    @Override public void value(String v) { } @Override public void enter() { } @Override public void back() { } @Override public void move(int by) { } @Override public void tab() { } @Override public void nextKeyboard() { }
    @Override public void hide() { } @Override public void word() { } @Override public void emojis() { } @Override public void settings() { } @Override public void tool(int i) { } @Override public void voice() { } @Override public void speak() { } @Override public void clips() { } @Override public void paste(String text) { }
}

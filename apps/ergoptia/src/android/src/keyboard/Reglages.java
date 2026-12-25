package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.os.Bundle;
import android.provider.Settings;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.InputMethodInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CompoundButton;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Spinner;
import android.widget.Switch;
import android.widget.TextView;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The page of the app: turn the keyboard on, choose a layout, try it, set it. */
public final class Reglages extends Activity implements SharedPreferences.OnSharedPreferenceChangeListener, KeyboardView.Host {
    private LinearLayout box; private float dp; private Button enable, use, layout; private KeyboardView picture; private final List<KeyboardView> pictures = new ArrayList<KeyboardView>(); private final List<Fond> grounds = new ArrayList<Fond>(); private SharedPreferences prefs;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b); prefs = Store.prefs(this); dp = getResources().getDisplayMetrics().density;
        ScrollView s = new ScrollView(this); box = new LinearLayout(this); box.setOrientation(LinearLayout.VERTICAL);
        int side = (int) Math.max(20 * dp, (getResources().getDisplayMetrics().widthPixels - 640 * dp) / 2); box.setPadding(side, (int) (20 * dp), side, (int) (40 * dp));
        s.addView(box); setContentView(s);
        head("Mise en route");
        enable = button("", new View.OnClickListener() { public void onClick(View v) { startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)); } });
        use = button("", new View.OnClickListener() { public void onClick(View v) { ime().showInputMethodPicker(); } });
        head("Disposition");
        layout = button("", new View.OnClickListener() { public void onClick(View v) { choose(); } });
        button("Importer une disposition (.keylayout)…", new View.OnClickListener() { public void onClick(View v) { startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), LAYOUT); } });
        note("Touche une touche du dessin pour changer ce qu’elle écrit."); picture = preview(getResources().getDisplayMetrics().widthPixels / dp >= Store.WIDE ? "open" : "fold");
        button("Annuler mes changements de touches", new View.OnClickListener() { public void onClick(View v) { prefs.edit().remove("own_" + prefs.getString("layout", "ergopti")).apply(); } });
        head("Essai");
        EditText t = new EditText(this); t.setHint("Écris ici : bjr★, etait, mel…"); t.setMinLines(3); t.setGravity(android.view.Gravity.TOP);
        t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES); box.addView(t);
        head("Thème"); theme();
        head("Forme des touches");
        slider("Arrondi des touches", "round", 8, 0, 30); slider("Espace entre les touches", "space", 5, 0, 16); slider("Taille des lettres", "text", 100, 70, 140);
        toggle("Symboles dans les coins des touches", "", "second", true); toggle("Grossir la touche appuyée", "", "bubble", true);
        state("Écran ouvert", "Open", "iso", 14, 8, Bottom.ISO); state("Écran plié ou étroit", "Fold", "compact", 0, 3, Bottom.COMPACT);
        head("Frappe");
        note("Majuscule et AltGr : un appui vaut pour la touche suivante, deux appuis rapides gardent la couche.");
        toggle("Couche tant que la touche est maintenue", "Relâcher Majuscule ou AltGr en sort", "momentary", false);
        toggle("Majuscule en début de phrase", "", "caps", true); toggle("Vibration", "", "vibrate", true); toggle("Son des touches", "", "sound", false);
        toggle("Clavier Bluetooth ou USB", "Applique la même disposition à ses touches", "physical", true);
        toggle("Glisser sur une touche", "Vers le haut : majuscule. Vers le bas : AltGr", "swipe", false);
        head("Suggestions de mots"); toggle("Français", "", "words_fr", true); toggle("Anglais", "", "words_en", false);
        head("Captures d’écran et presse-papiers");
        captures = toggle("Proposer la dernière capture", "Pendant 3 minutes, un appui l’insère. Android demande l’accès aux photos : choisis « Toujours autoriser »", "captures", false);
        numbers("Garder les textes copiés", "clipDays", Clips.DAYS, Clips.NAMES, Clips.MONTH); note("Ils restent dans l’application. Les mots de passe signalés par Android ne sont pas gardés.");
        head("Dictée et lecture");
        button("Autoriser le micro…", new View.OnClickListener() { public void onClick(View v) { requestPermissions(new String[] { Dictee.PERMISSION }, MICRO); } });
        List<String[]> e = Dictee.engines(this); String[] who = new String[e.size()], say = new String[e.size()]; for (int i = 0; i < who.length; i++) { who[i] = e.get(i)[0]; say[i] = e.get(i)[1]; } choice("Moteur de dictée", "dictation", who, say, Dictee.engine(this));
        choice("Langue", "dictationLanguage", new String[] { "fr-FR", "en-US", "en-GB", "es-ES", "de-DE", "it-IT", "pt-PT" }, new String[] { "Français", "Anglais (États-Unis)", "Anglais (Royaume-Uni)", "Espagnol", "Allemand", "Italien", "Portugais" }, "fr-FR");
        List<android.content.pm.ResolveInfo> v = getPackageManager().queryIntentServices(new Intent("android.intent.action.TTS_SERVICE"), 0); who = new String[v.size() + 1]; say = new String[who.length]; who[0] = ""; say[0] = "Moteur par défaut d’Android";
        for (int i = 0; i < v.size(); i++) { who[i + 1] = v.get(i).serviceInfo.packageName; say[i + 1] = v.get(i).loadLabel(getPackageManager()).toString(); } choice("Moteur de lecture", "voiceEngine", who, say, "");
        toggle("Autoriser les voix par Internet", "Sinon, seules les voix du téléphone lisent", "voiceNetwork", false); slider("Vitesse de lecture (%)", "voiceRate", 100, 50, 250);
        head("Mes hotstrings"); note("Une par ligne : abréviation = texte complet");
        final EditText m = new EditText(this); m.setText(Store.mine(this)); m.setMinLines(3); m.setGravity(android.view.Gravity.TOP); m.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); box.addView(m);
        button("Enregistrer mes hotstrings", new View.OnClickListener() { public void onClick(View v) { prefs.edit().putString("mine", m.getText().toString()).apply(); android.widget.Toast.makeText(Reglages.this, "Enregistré", 0).show(); } });
        head("Hotstrings fournies");
        for (Store.Family f : Store.FAMILIES) toggle(f.name, f.hint, "family_" + f.id, Store.family(this, f.id));
        head("Vie privée"); note("L’application n’a pas la permission d’aller sur Internet et n’enregistre rien de ce qui est tapé. Hotstrings et suggestions sont coupées dans les champs de mot de passe. La dictée et la lecture passent par le moteur choisi : le moteur par défaut d’Android et les autres applications peuvent utiliser Internet.");
    }
    @Override protected void onResume() { super.onResume(); state(); prefs.registerOnSharedPreferenceChangeListener(this); for (Fond f : grounds) f.live(true); }
    @Override protected void onPause() { prefs.unregisterOnSharedPreferenceChangeListener(this); for (Fond f : grounds) f.live(false); super.onPause(); }
    @Override public void onSharedPreferenceChanged(SharedPreferences p, String key) {
        boolean keys = key == null || key.equals("layout") || key.startsWith("own_"); Layout l = keys ? Store.layout(this) : null;
        for (int i = 0; i < pictures.size(); i++) { KeyboardView k = pictures.get(i); if (keys) k.setLayout(l); else { k.rebuild(); k.requestLayout(); k.invalidate(); } grounds.get(i).refresh(k.cBack); }
    }

    // ----- The pictures of the keyboard -----

    private KeyboardView preview(String state) {
        Clavier.Frame f = new Clavier.Frame(this); final Fond g = new Fond(this); final KeyboardView k = new KeyboardView(this, this); k.preview(state);
        f.addView(g, new ViewGroup.LayoutParams(-1, -1)); f.addView(k, new ViewGroup.LayoutParams(-1, -2)); k.setLayout(Store.layout(this)); pictures.add(k); grounds.add(g);
        k.post(new Runnable() { public void run() { g.refresh(k.cBack); } });
        box.addView(f, new LinearLayout.LayoutParams(-1, -2)); return k;
    }
    private static final String VIDEO = "video"; private static final int PHOTOS = 2, MICRO = 3, LAYOUT = 4; private Switch captures;
    @Override public void onRequestPermissionsResult(int q, String[] p, int[] r) {
        boolean ok = r.length > 0 && r[0] == android.content.pm.PackageManager.PERMISSION_GRANTED;
        if (q == PHOTOS && !ok && r.length > 0) { captures.setChecked(false); android.widget.Toast.makeText(this, "Sans l’accès à toutes les photos, la capture ne peut pas être proposée", 1).show(); }
        if (q == MICRO) android.widget.Toast.makeText(this, ok ? "Micro autorisé" : "Micro refusé : la dictée ne marchera pas", 0).show();
    }
    private void numbers(String s, final String key, final int[] values, String[] names, final int def) {
        note(s); Spinner sp = new Spinner(this); sp.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, names)); int at = 0; for (int i = 0; i < values.length; i++) if (values[i] == prefs.getInt(key, def)) at = i; sp.setSelection(at); sp.setMinimumHeight((int) (48 * dp)); box.addView(sp);
        sp.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() { public void onItemSelected(AdapterView<?> p, View v, int i, long id) { if (values[i] != prefs.getInt(key, def)) prefs.edit().putInt(key, values[i]).apply(); } public void onNothingSelected(AdapterView<?> p) { } });
    }
    private void state(String name, String e, String shape, int gap, int side, final String row) {
        head(name); preview(e.toLowerCase(java.util.Locale.ROOT));
        choice("Géométrie", "shape" + e, Store.SHAPES, Store.SHAPE_NAMES, shape);
        slider("Largeur du clavier (%)", "width" + e, 100, 55, 100);
        final String key = "hand" + e; note("Position");
        Spinner sp = new Spinner(this); sp.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, new String[] { "Au centre", "À gauche", "À droite" })); sp.setSelection(prefs.getInt(key, 0)); sp.setMinimumHeight((int) (48 * dp)); box.addView(sp);
        sp.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() { public void onItemSelected(AdapterView<?> p, View v, int i, long id) { if (i != prefs.getInt(key, 0)) prefs.edit().putInt(key, i).apply(); } public void onNothingSelected(AdapterView<?> p) { } });
        slider("Écart entre les deux moitiés", "gap" + e, gap, 0, 35); slider("Hauteur des touches", "height" + e, 54, 34, 80); slider("Marge sur les côtés", "side" + e, side, 2, 80);
        toggle("Rangée des chiffres", "Masquée, les chiffres restent sur la touche ?123", "digits" + e, true);
        toggle("Touches mortes seules (^ et ¨)", "Masquées, elles restent sur AltGr ou l’appui long", "dead" + e, true);
        final String line = "row" + e;
        button("Choisir un modèle de rangée du bas…", new View.OnClickListener() { public void onClick(View v) {
            String[] n = new String[Bottom.MODELS.length]; for (int i = 0; i < n.length; i++) n[i] = Bottom.MODELS[i][0] + "\n" + Bottom.MODELS[i][1];
            new AlertDialog.Builder(Reglages.this).setItems(n, new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int i) { prefs.edit().putString(line, Bottom.MODELS[i][2]).apply(); } }).show(); } });
        button("Échanger Majuscule et Entrée", new View.OnClickListener() { public void onClick(View v) {
            String s = Bottom.swap(prefs.getString(line, row), "shift", "enter"); if (s != null) prefs.edit().putString(line, s).apply(); else android.widget.Toast.makeText(Reglages.this, "Entrée n’est pas dans la rangée du bas : ajoute-la d’abord", 1).show(); } });
        button("Rangée du bas…", new View.OnClickListener() { public void onClick(View v) { row(line, row); } });
    }
    private void choice(String s, final String key, final String[] ids, String[] names, final String def) {
        note(s); Spinner sp = new Spinner(this); sp.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, names)); sp.setSelection(Math.max(0, Arrays.asList(ids).indexOf(prefs.getString(key, def)))); sp.setMinimumHeight((int) (48 * dp)); box.addView(sp);
        sp.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() { public void onItemSelected(AdapterView<?> p, View v, int i, long id) { if (!ids[i].equals(prefs.getString(key, def))) prefs.edit().putString(key, ids[i]).apply(); } public void onNothingSelected(AdapterView<?> p) { } });
    }

    // ----- One key, changed by the user -----

    @Override public void edit(final String code) {
        final String id = prefs.getString("layout", "ergopti"); final Layout l = Store.layout(this); final EditText[] t = new EditText[4]; final String[] was = l.rows.containsKey(code) ? l.rows.get(code) : new String[4];
        LinearLayout v = new LinearLayout(this); v.setOrientation(LinearLayout.VERTICAL); int p = (int) (20 * dp); v.setPadding(p, p / 2, p, 0); String[] names = { "Seule", "Avec Majuscule", "Avec AltGr", "Avec AltGr et Majuscule" };
        for (int i = 0; i < 4; i++) {
            TextView n = new TextView(this); n.setText(names[i] + (Layout.isDead(was[i]) ? " : touche morte, gardée si rien n’est écrit" : "")); v.addView(n);
            t[i] = new EditText(this); t[i].setSingleLine(); t[i].setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); t[i].setText(was[i] == null || Layout.isDead(was[i]) ? "" : was[i]); t[i].setContentDescription(names[i]); v.addView(t[i]);
        }
        ScrollView s = new ScrollView(this); s.addView(v);
        new AlertDialog.Builder(this).setTitle("Touche « " + l.show(l.at(code, 0)) + " »").setView(s).setNegativeButton("Annuler", null)
            .setNeutralButton("D’origine", new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int w) { JSONObject o = Store.own(Reglages.this, id); o.remove(code); prefs.edit().putString("own_" + id, o.toString()).apply(); } })
            .setPositiveButton("Enregistrer", new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int w) {
                try {
                    JSONArray a = new JSONArray(); for (int i = 0; i < 4; i++) { String x = t[i].getText().toString(); a.put(!x.isEmpty() ? x : Layout.isDead(was[i]) ? was[i] : JSONObject.NULL); }
                    JSONObject o = Store.own(Reglages.this, id); o.put(code, a); prefs.edit().putString("own_" + id, o.toString()).apply();
                } catch (JSONException e) { throw new IllegalStateException("own key", e); }
            } }).show();
    }
    @Override public void list() { choose(); }
    // A picture types nothing.
    @Override public void value(String v) { } @Override public void enter() { } @Override public void back() { } @Override public void move(int by) { } @Override public void tab() { } @Override public void nextKeyboard() { }
    @Override public void hide() { } @Override public void word() { } @Override public void emojis() { } @Override public void settings() { } @Override public void tool(int i) { } @Override public void voice() { } @Override public void speak() { } @Override public void clips() { }
    @Override public void onWindowFocusChanged(boolean f) { super.onWindowFocusChanged(f); if (f) state(); }

    private InputMethodManager ime() { return (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE); }
    private void state() {
        boolean on = false; for (InputMethodInfo i : ime().getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
        String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD); boolean mine = now != null && now.startsWith(getPackageName() + "/");
        enable.setText(on ? "✓ Clavier activé" : "1. Activer « " + label() + " »"); use.setText(mine ? "✓ Clavier utilisé" : "2. Choisir « " + label() + " »"); use.setEnabled(on);
        if (picture != null) picture.requestLayout();
        layout.setText(Store.layout(this).name + "  ▾");
    }
    private String label() { return getApplicationInfo().loadLabel(getPackageManager()).toString(); }
    private static String plain(String s) { return Normalizer.normalize(s.toLowerCase(), Normalizer.Form.NFD).replaceAll("\\p{M}", ""); }
    private void choose() {
        final List<Store.Item> all = Store.items(this), shown = new ArrayList<Store.Item>(all);
        LinearLayout v = new LinearLayout(this); v.setOrientation(LinearLayout.VERTICAL); int p = (int) (16 * dp); v.setPadding(p, p, p, 0);
        EditText q = new EditText(this); q.setHint("Chercher"); q.setSingleLine(); v.addView(q);
        ListView l = new ListView(this); l.setFastScrollEnabled(true); final Rows r = new Rows(this, shown, prefs.getString("layout", "ergopti"), Rows.night(this)); l.setAdapter(r);
        v.addView(l, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        final AlertDialog d = new AlertDialog.Builder(this).setTitle(all.size() + " dispositions").setView(v).setNegativeButton("Fermer", null).create();
        q.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            public void onTextChanged(CharSequence s, int a, int b, int c) { }
            public void afterTextChanged(Editable e) { String w = plain(e.toString().trim()); shown.clear(); for (Store.Item t : all) if (plain(t.name + " " + t.source).contains(w)) shown.add(t); r.notifyDataSetChanged(); }
        });
        l.setOnItemClickListener(new AdapterView.OnItemClickListener() { public void onItemClick(AdapterView<?> a, View x, int i, long id) { Store.choose(Reglages.this, shown.get(i).id); d.dismiss(); state(); } });
        d.show();
    }

    // ----- The last row -----

    private void row(final String key, final String def) {
        final List<Bottom.Cell> cells = Bottom.parse(prefs.getString(key, def)); final LinearLayout l = new LinearLayout(this); l.setOrientation(LinearLayout.VERTICAL); int p = (int) (12 * dp); l.setPadding(p, p, p, 0);
        ScrollView s = new ScrollView(this); s.addView(l); rowLines(l, cells, key);
        new AlertDialog.Builder(this).setTitle("Rangée du bas, de gauche à droite").setView(s).setPositiveButton("Fermer", null)
            .setNeutralButton("Remettre d’origine", new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int w) { prefs.edit().remove(key).apply(); } }).show();
    }
    private void rowLines(final LinearLayout l, final List<Bottom.Cell> cells, final String key) {
        l.removeAllViews();
        for (int i = 0; i < cells.size(); i++) {
            final int n = i; final Bottom.Cell c = cells.get(i); LinearLayout r = new LinearLayout(this); r.setGravity(android.view.Gravity.CENTER_VERTICAL);
            TextView t = new TextView(this); t.setText(Bottom.name(c.id)); t.setTextSize(16); r.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
            String[] marks = { "−", "+", "↑", "↓", "✕" }, says = { "Moins large", "Plus large", "Vers la gauche", "Vers la droite", "Retirer" };
            for (int k = 0; k < 5; k++) {
                final int what = k; Button b = new Button(this); b.setText(marks[k]); b.setContentDescription(says[k] + " : " + Bottom.name(c.id)); b.setMinWidth(0); b.setMinimumWidth(0); r.addView(b, new LinearLayout.LayoutParams((int) (46 * dp), (int) (50 * dp)));
                b.setOnClickListener(new View.OnClickListener() { public void onClick(View v) {
                    if (what == 0) c.w = Math.max(.6f, c.w - .2f); else if (what == 1) c.w = Math.min(9, c.w + .2f); else if (what == 4) cells.remove(n);
                    else { int to = n + (what == 2 ? -1 : 1); if (to >= 0 && to < cells.size()) java.util.Collections.swap(cells, n, to); }
                    prefs.edit().putString(key, Bottom.write(cells)).apply(); rowLines(l, cells, key);
                } });
            }
            l.addView(r);
        }
        Button add = new Button(this); add.setText("Ajouter une touche…"); add.setAllCaps(false); l.addView(add);
        add.setOnClickListener(new View.OnClickListener() { public void onClick(View v) {
            new AlertDialog.Builder(Reglages.this).setItems(Bottom.NAMES, new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int i) { cells.add(new Bottom.Cell(Bottom.IDS[i], 1.2f)); prefs.edit().putString(key, Bottom.write(cells)).apply(); rowLines(l, cells, key); } }).show();
        } });
    }

    // ----- Theme -----

    private void theme() {
        final String[] ids = { "system", "light", "dark", "custom" }; final LinearLayout own = new LinearLayout(this); own.setOrientation(LinearLayout.VERTICAL);
        Spinner sp = new Spinner(this); sp.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, new String[] { "Comme le système", "Clair", "Sombre", "Mes couleurs" }));
        sp.setSelection(Arrays.asList(ids).indexOf(prefs.getString("theme", "system"))); sp.setMinimumHeight((int) (48 * dp)); box.addView(sp);
        sp.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            public void onItemSelected(AdapterView<?> p, View v, int i, long id) { own.setVisibility(i == 3 ? View.VISIBLE : View.GONE); if (!ids[i].equals(prefs.getString("theme", "system"))) prefs.edit().putString("theme", ids[i]).apply(); }
            public void onNothingSelected(AdapterView<?> p) { }
        });
        box.addView(own); LinearLayout page = box; box = own;
        presets(); color("Couleur du fond", "cBack", 0xff0d3338); color("Couleur des touches", "cKey", 0xff1f4d53); color("Couleur d’accent", "cHot", 0xffff7a59); box = page;
        button("Image, GIF ou vidéo en fond…", new View.OnClickListener() { public void onClick(View v) {
            startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", VIDEO + "/*" }), 1); } });
        button("Retirer le fond", new View.OnClickListener() { public void onClick(View v) { prefs.edit().remove("back").apply(); Fond.file(Reglages.this).delete(); } });
        slider("Assombrir le fond", "veil", 25, 0, 90); slider("Opacité des touches", "solid", 100, 0, 100);
    }
    @Override protected void onActivityResult(int q, int r, Intent d) {
        super.onActivityResult(q, r, d);
        if (r != RESULT_OK || d == null || d.getData() == null) return;
        if (q == LAYOUT) {
            try {
                java.io.InputStream in = getContentResolver().openInputStream(d.getData()); java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream(); byte[] b = new byte[65536]; int n;
                try { while ((n = in.read(b)) > 0) { o.write(b, 0, n); if (o.size() > 8 << 20) throw new java.io.IOException("Fichier trop gros"); } } finally { in.close(); }
                Store.choose(this, Store.importLayout(this, "", o.toByteArray())); state();
            } catch (java.io.IOException e) { android.widget.Toast.makeText(this, "Non importée : " + e.getMessage(), 1).show(); } catch (JSONException e) { android.widget.Toast.makeText(this, "Non importée : " + e.getMessage(), 1).show(); }
            return;
        }
        String m = getContentResolver().getType(d.getData()); if (m == null) m = "image/*";
        final long max = 60L << 20;
        try {
            java.io.InputStream in = getContentResolver().openInputStream(d.getData()); java.io.File part = new java.io.File(getFilesDir(), "fond.part");
            java.io.OutputStream out = new java.io.FileOutputStream(part); byte[] b = new byte[65536]; int n; long all = 0;
            try { while ((n = in.read(b)) > 0) { all += n; if (all > max) throw new java.io.IOException("Fichier de plus de 60 Mo"); out.write(b, 0, n); } } finally { in.close(); out.close(); }
            if (!part.renameTo(Fond.file(this))) throw new java.io.IOException("Copie impossible");
            SharedPreferences.Editor e = prefs.edit().putString("back", m.startsWith(VIDEO + "/") ? "video" : m.equals("image/gif") ? "gif" : "image").putLong("backAt", System.currentTimeMillis());
            if (prefs.getInt("solid", 100) == 100) e.putInt("solid", 60);
            e.apply(); recreate();
        } catch (java.io.IOException e) { android.widget.Toast.makeText(this, "Fond non changé : " + e.getMessage(), 1).show(); }
    }
    private static final int[][] PRESETS = { { 0xff0d3338, 0xff1f4d53, 0xffff7a59 }, { 0xff000000, 0xff1c1c1e, 0xff8ab4f8 }, { 0xfff7f3ea, 0xffffffff, 0xffb8451f }, { 0xff2b1b3d, 0xff47305f, 0xffffc857 }, { 0xffdcefe3, 0xffffffff, 0xff1b7f4b }, { 0xff3a0d18, 0xff61202f, 0xffffa3b1 }, { 0xff10233f, 0xff20406b, 0xff7fd8ff } };
    private void presets() {
        android.widget.HorizontalScrollView h = new android.widget.HorizontalScrollView(this); LinearLayout l = new LinearLayout(this); h.addView(l); box.addView(h);
        for (int i = 0; i < PRESETS.length; i++) {
            final int[] c = PRESETS[i]; Button b = new Button(this); b.setText("Aa"); b.setTextSize(20); b.setContentDescription("Palette " + (i + 1)); paint(b, c[1]); b.setTextColor(KeyboardView.ink(c[1]));
            android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable(); g.setColor(c[1]); g.setStroke((int) (6 * dp), c[2]); g.setCornerRadius(14 * dp); b.setBackgroundTintList(null); b.setBackground(g);
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams((int) (68 * dp), (int) (60 * dp)); p.rightMargin = (int) (8 * dp); l.addView(b, p);
            b.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { prefs.edit().putInt("cBack", c[0]).putInt("cKey", c[1]).putInt("cHot", c[2]).apply(); recreate(); } });
        }
    }
    private void color(String s, final String key, final int def) {
        final Button[] b = new Button[1];
        b[0] = button(s, new View.OnClickListener() { public void onClick(View v) {
            final float[] h = new float[3]; android.graphics.Color.colorToHSV(prefs.getInt(key, def), h);
            LinearLayout l = new LinearLayout(Reglages.this); l.setOrientation(LinearLayout.VERTICAL); int p = (int) (20 * dp); l.setPadding(p, p, p, 0);
            final View show = new View(Reglages.this); show.setBackgroundColor(prefs.getInt(key, def)); l.addView(show, new LinearLayout.LayoutParams(-1, (int) (60 * dp)));
            String[] names = { "Teinte", "Intensité", "Clarté" };
            for (int i = 0; i < 3; i++) {
                final int k = i; TextView t = new TextView(Reglages.this); t.setText(names[i]); l.addView(t);
                SeekBar x = new SeekBar(Reglages.this); x.setMax(360); x.setProgress((int) (i == 0 ? h[0] : h[i] * 360)); x.setMinimumHeight((int) (48 * dp)); x.setContentDescription(names[i]); l.addView(x);
                x.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
                    public void onProgressChanged(SeekBar z, int w, boolean user) { h[k] = k == 0 ? w % 360 : w / 360f; show.setBackgroundColor(android.graphics.Color.HSVToColor(h)); }
                    public void onStartTrackingTouch(SeekBar z) { } public void onStopTrackingTouch(SeekBar z) { }
                });
            }
            new AlertDialog.Builder(Reglages.this).setView(l).setNegativeButton("Annuler", null).setPositiveButton("Choisir", new android.content.DialogInterface.OnClickListener() {
                public void onClick(android.content.DialogInterface d, int w) { int c = android.graphics.Color.HSVToColor(h); prefs.edit().putInt(key, c).apply(); paint(b[0], c); }
            }).show();
        } });
        paint(b[0], prefs.getInt(key, def));
    }
    private void paint(Button b, int c) { b.setBackgroundTintList(android.content.res.ColorStateList.valueOf(c)); b.setTextColor(KeyboardView.ink(c)); }

    private void head(String s) { TextView t = new TextView(this); t.setText(s); t.setTextSize(20); t.setTypeface(Typeface.DEFAULT_BOLD); t.setPadding(0, (int) (26 * dp), 0, (int) (6 * dp)); box.addView(t); }
    private TextView note(String s) { TextView t = new TextView(this); t.setText(s); t.setTextSize(15); box.addView(t); return t; }
    private Button button(String s, View.OnClickListener c) { Button b = new Button(this); b.setText(s); b.setAllCaps(false); b.setTextSize(17); b.setMinHeight((int) (54 * dp)); b.setOnClickListener(c); box.addView(b); return b; }
    private Switch toggle(String s, String hint, final String key, boolean def) {
        Switch w = new Switch(this); w.setText(hint.isEmpty() ? s : s + "\n" + hint); w.setTextSize(16); w.setMinHeight((int) (54 * dp)); w.setChecked(prefs.getBoolean(key, def));
        w.setOnCheckedChangeListener(new CompoundButton.OnCheckedChangeListener() { public void onCheckedChanged(CompoundButton b, boolean on) { prefs.edit().putBoolean(key, on).apply(); if (on && key.equals("captures")) requestPermissions(new String[] { Captures.PERMISSION }, PHOTOS); } }); box.addView(w); return w;
    }
    private void slider(String s, final String key, int def, final int min, int max) {
        final String title = s; final TextView n = note(s + " : " + prefs.getInt(key, def)); SeekBar b = new SeekBar(this); b.setMax(max - min); b.setProgress(prefs.getInt(key, def) - min); b.setMinimumHeight((int) (48 * dp)); b.setContentDescription(s);
        b.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onProgressChanged(SeekBar x, int v, boolean user) { n.setText(title + " : " + (v + min)); if (user) prefs.edit().putInt(key, v + min).apply(); }
            public void onStartTrackingTouch(SeekBar x) { } public void onStopTrackingTouch(SeekBar x) { }
        }); box.addView(b);
    }
}

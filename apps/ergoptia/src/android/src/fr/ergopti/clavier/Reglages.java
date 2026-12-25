package fr.ergopti.clavier;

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

/** The page of the app: turn the keyboard on, choose a layout, try it, set it. */
public final class Reglages extends Activity {
    private LinearLayout box; private float dp; private Button enable, use, layout; private SharedPreferences prefs;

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
        head("Essai");
        EditText t = new EditText(this); t.setHint("Écris ici : bjr★, etait, mel…"); t.setMinLines(3); t.setGravity(android.view.Gravity.TOP);
        t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES); box.addView(t);
        head("Thème"); theme();
        head("Taille et forme");
        final String[] ids = { "auto", "iso", "compact" };
        Spinner sp = new Spinner(this); sp.setAdapter(new ArrayAdapter<String>(this, android.R.layout.simple_spinner_dropdown_item, new String[] { "Automatique : ISO ouvert, compact plié", "ISO complet", "Compact" }));
        sp.setSelection(Arrays.asList(ids).indexOf(prefs.getString("view", "auto"))); sp.setMinimumHeight((int) (48 * dp)); box.addView(sp);
        sp.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            public void onItemSelected(AdapterView<?> p, View v, int i, long id) { if (!ids[i].equals(prefs.getString("view", "auto"))) prefs.edit().putString("view", ids[i]).apply(); }
            public void onNothingSelected(AdapterView<?> p) { }
        });
        slider("Écart entre les deux moitiés, pliable ouvert", "gap", 14, 0, 35);
        slider("Hauteur des touches", "height", 54, 36, 80); slider("Marge sur les côtés", "side", 8, 2, 80);
        slider("Arrondi des touches", "round", 8, 0, 30); slider("Espace entre les touches", "space", 5, 0, 16); slider("Taille des lettres", "text", 100, 70, 140);
        toggle("Symboles dans les coins des touches", "", "second", true);
        toggle("Rangée des chiffres", "Masquée, les chiffres restent sur la touche ?123", "digits", true);
        button("Rangée du bas, pliable ouvert…", new View.OnClickListener() { public void onClick(View v) { row("rowIso", Bottom.ISO); } });
        button("Rangée du bas, compact…", new View.OnClickListener() { public void onClick(View v) { row("rowCompact", Bottom.COMPACT); } });
        head("Frappe");
        note("Majuscule et AltGr : un appui vaut pour la touche suivante, deux appuis rapides gardent la couche.");
        toggle("Couche tant que la touche est maintenue", "Relâcher Majuscule ou AltGr en sort", "momentary", false);
        toggle("Majuscule en début de phrase", "", "caps", true); toggle("Vibration", "", "vibrate", true);
        toggle("Clavier Bluetooth ou USB", "Applique la même disposition à ses touches", "physical", true);
        head("Mes hotstrings"); note("Une par ligne : abréviation = texte complet");
        final EditText m = new EditText(this); m.setText(Store.mine(this)); m.setMinLines(3); m.setGravity(android.view.Gravity.TOP); m.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS); box.addView(m);
        button("Enregistrer mes hotstrings", new View.OnClickListener() { public void onClick(View v) { prefs.edit().putString("mine", m.getText().toString()).apply(); android.widget.Toast.makeText(Reglages.this, "Enregistré", 0).show(); } });
        head("Hotstrings fournies");
        for (Store.Family f : Store.FAMILIES) toggle(f.name, f.hint, "family_" + f.id, Store.family(this, f.id));
        head("Vie privée"); note("L’application n’a pas la permission d’aller sur Internet. Elle n’enregistre rien de ce qui est tapé, et les hotstrings sont coupées dans les champs de mot de passe.");
    }
    @Override protected void onResume() { super.onResume(); state(); }
    @Override public void onWindowFocusChanged(boolean f) { super.onWindowFocusChanged(f); if (f) state(); }

    private InputMethodManager ime() { return (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE); }
    private void state() {
        boolean on = false; for (InputMethodInfo i : ime().getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
        String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD); boolean mine = now != null && now.startsWith(getPackageName() + "/");
        enable.setText(on ? "✓ Clavier activé" : "1. Activer le clavier Ergopti"); use.setText(mine ? "✓ Clavier utilisé" : "2. Choisir le clavier Ergopti"); use.setEnabled(on);
        layout.setText(Store.layout(this).name + "  ▾");
    }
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
        color("Couleur du fond", "cBack", 0xff0d3338); color("Couleur des touches", "cKey", 0xff1f4d53); color("Couleur d’accent", "cHot", 0xffff7a59); box = page;
        button("Image, GIF ou vidéo en fond…", new View.OnClickListener() { public void onClick(View v) {
            startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", "video/*" }), 1); } });
        button("Retirer le fond", new View.OnClickListener() { public void onClick(View v) { prefs.edit().remove("back").apply(); Fond.file(Reglages.this).delete(); } });
        slider("Assombrir le fond", "veil", 25, 0, 90); slider("Opacité des touches", "solid", 100, 0, 100);
    }
    @Override protected void onActivityResult(int q, int r, Intent d) {
        super.onActivityResult(q, r, d);
        if (r != RESULT_OK || d == null || d.getData() == null) return;
        String m = getContentResolver().getType(d.getData()); if (m == null) m = "image/*";
        final long max = 60L << 20;
        try {
            java.io.InputStream in = getContentResolver().openInputStream(d.getData()); java.io.File part = new java.io.File(getFilesDir(), "fond.part");
            java.io.OutputStream out = new java.io.FileOutputStream(part); byte[] b = new byte[65536]; int n; long all = 0;
            try { while ((n = in.read(b)) > 0) { all += n; if (all > max) throw new java.io.IOException("Fichier de plus de 60 Mo"); out.write(b, 0, n); } } finally { in.close(); out.close(); }
            if (!part.renameTo(Fond.file(this))) throw new java.io.IOException("Copie impossible");
            SharedPreferences.Editor e = prefs.edit().putString("back", m.startsWith("video/") ? "video" : m.equals("image/gif") ? "gif" : "image").putLong("backAt", System.currentTimeMillis());
            if (prefs.getInt("solid", 100) == 100) e.putInt("solid", 60);
            e.apply(); recreate();
        } catch (java.io.IOException e) { android.widget.Toast.makeText(this, "Fond non changé : " + e.getMessage(), 1).show(); }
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
    private void note(String s) { TextView t = new TextView(this); t.setText(s); t.setTextSize(15); box.addView(t); }
    private Button button(String s, View.OnClickListener c) { Button b = new Button(this); b.setText(s); b.setAllCaps(false); b.setTextSize(17); b.setMinHeight((int) (54 * dp)); b.setOnClickListener(c); box.addView(b); return b; }
    private void toggle(String s, String hint, final String key, boolean def) {
        Switch w = new Switch(this); w.setText(hint.isEmpty() ? s : s + "\n" + hint); w.setTextSize(16); w.setMinHeight((int) (54 * dp)); w.setChecked(prefs.getBoolean(key, def));
        w.setOnCheckedChangeListener(new CompoundButton.OnCheckedChangeListener() { public void onCheckedChanged(CompoundButton b, boolean on) { prefs.edit().putBoolean(key, on).apply(); } }); box.addView(w);
    }
    private void slider(String s, final String key, int def, final int min, int max) {
        note(s); SeekBar b = new SeekBar(this); b.setMax(max - min); b.setProgress(prefs.getInt(key, def) - min); b.setMinimumHeight((int) (48 * dp)); b.setContentDescription(s);
        b.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onProgressChanged(SeekBar x, int v, boolean user) { if (user) prefs.edit().putInt(key, v + min).apply(); }
            public void onStartTrackingTouch(SeekBar x) { } public void onStopTrackingTouch(SeekBar x) { }
        }); box.addView(b);
    }
}

package keyboard;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.SystemClock;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.style.ForegroundColorSpan;
import android.text.style.StyleSpan;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * The gestures of a board of big keys in a minute: a few words, the key and the way to the next letter shown on the
 * keyboard itself. Nothing is written anywhere but how far the user came, on this phone alone.
 */
public class Practice extends Activity implements KeyboardView.Host {

	/** Followed by the board: the stages done, and the best speed of the last one, in letters a minute. */
	static final String DONE = "practiceDone_",
		BEST = "practiceBest_";
	/** Whether the bar has offered this training once. */
	static final String OFFERED = "practiceOffered";
	private static final int WORDS = Shared.Widgets.LIMITS_EXERCISE_WORDS;
	private static final long MINUTE = 60000;

	static boolean local(String key) {
		return key.startsWith(DONE) || key.startsWith(BEST) || key.equals(OFFERED);
	}

	static void open(Context c) {
		c.startActivity(new Intent(c, Practice.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
	}

	private Ui ui;
	/** What makes letters of the signals of this board, or null. */
	private Way way;
	private SharedPreferences prefs;
	private Layout layout;
	private KeyboardView keys;
	private LinearLayout head;
	private TextView title, word, told;
	private ProgressBar bar;
	private final List<String> words = new ArrayList<String>();
	private int stage, at, letter, written, missed;
	private long from;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		ui = new Ui(this);
		prefs = Store.prefs(this);
		layout = Store.layout(this);
		if (layout.big != null && !layout.big.teaches()) {
			finish();
			return;
		}
		if (layout.big != null && layout.big.way != null) way = Way.of(
			layout.big.way,
			this,
			// The letter asked for is known: nothing helps the drawing.
			new java.util.HashMap<Character, Float>(),
			null,
			new Way.Host() {
				public void wrote(String text) {
					keys.dry();
					// The finger lifted: no word asks for its space.
					if (text.equals(" ")) return;
					value(text);
				}

				public void waits() {}

				public void refused() {
					keys.dry();
					show("Aucune lettre. ");
				}
			}
		);
		LinearLayout root = new LinearLayout(this);
		root.setOrientation(LinearLayout.VERTICAL);
		root.setBackgroundColor(ui.page);
		root.setFitsSystemWindows(true);
		head = new LinearLayout(this);
		head.setOrientation(LinearLayout.VERTICAL);
		// Near the keys, where the eyes go back and forth.
		head.setGravity(Gravity.CENTER_VERTICAL);
		head.setPadding(ui.px(20), ui.px(16), ui.px(20), ui.px(16));
		ScrollView scroll = new ScrollView(this);
		scroll.setFillViewport(true);
		scroll.addView(head);
		root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
		FrameLayout frame = new Clavier.Frame(this);
		keys = new KeyboardView(this, this);
		keys.barless = true;
		keys.setLayout(layout);
		final Fond ground = new Fond(this);
		frame.addView(ground, new FrameLayout.LayoutParams(-1, -1));
		frame.addView(keys, new FrameLayout.LayoutParams(-1, -2));
		root.addView(frame, new LinearLayout.LayoutParams(-1, -2));
		setContentView(root);
		// The keys have a place before the first letter is shown on them.
		int wide = View.MeasureSpec.makeMeasureSpec(
			getResources().getDisplayMetrics().widthPixels,
			View.MeasureSpec.EXACTLY
		);
		keys.measure(wide, View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
		ground.refresh(keys.colors);
		stage = Math.min(prefs.getInt(DONE + layout.id, 0), last());
		begin();
	}

	private int last() {
		if (layout.big == null || layout.big.way != null) return 0;
		// The words tell the letters of a group: only the touch is to learn there.
		return layout.big.guess ? 0 : Shared.Practice.STAGES_ID.length - 1;
	}

	// ----- The words -----

	/** Whether the board writes a letter by a touch, or by any gesture. */
	private boolean writes(char c, boolean touch) {
		if (way != null) return way.how(String.valueOf(c)) != null;
		// The keys of a usual layout are all touched: only a big one hides letters behind a slide.
		return code(String.valueOf(Character.toLowerCase(c)), touch && layout.big != null) != null;
	}

	/** The code that writes a letter, looked for among the touches first. */
	private String code(String s, boolean touch) {
		return code(layout, s, touch);
	}

	private static String code(Layout layout, String s, boolean touch) {
		String slid = null;
		for (java.util.Map.Entry<String, String[]> e : layout.rows.entrySet()) {
			String v = e.getValue()[0];
			boolean middle = Character.isDigit(e.getKey().charAt(e.getKey().length() - 1));
			if (middle && Guess.is(v) && Guess.letters(v).contains(s)) return e.getKey();
			if (!s.equals(v)) continue;
			if (middle) return e.getKey();
			slid = e.getKey();
		}
		return touch ? null : slid;
	}

	private boolean all(String word, boolean touch) {
		for (char c : word.toCharArray()) if (!writes(c, touch)) return false;
		return true;
	}

	/** The words of a day on a layout: those its keys write directly, the same all day, and others the next one. */
	static List<String> today(Layout layout, int day) {
		List<String> all = new ArrayList<String>(),
			of = new ArrayList<String>();
		for (String word : Shared.Practice.WORDS) {
			boolean direct = true;
			// A board of big keys has its own ways to write: nothing is left out there.
			if (layout.big == null) for (char c : word.toCharArray())
				direct &= code(layout, String.valueOf(c), false) != null;
			if (direct) all.add(word);
		}
		for (int i = 0; i < Math.min(WORDS, all.size()); i++) of.add(all.get(Math.floorMod(day * WORDS + i, all.size())));
		return of;
	}

	private void begin() {
		words.clear();
		List<String> from =
			stage == 2
				? java.util.Arrays.asList(Shared.Practice.CAPITALS)
				: layout.big == null
					? today(layout, Figures.of(this, System.currentTimeMillis()).today)
					: java.util.Arrays.asList(Shared.Practice.WORDS);
		for (String w : from) if (words.size() < WORDS && all(w, stage == 0) && (stage != 1 || !all(w, true))) words.add(w);
		if (words.isEmpty()) Collections.addAll(words, letters());
		at = letter = written = missed = 0;
		this.from = 0;
		head.removeAllViews();
		title = add(
			ui.text(
				layout.big == null
					? Say.of(this).get("shortcut.exercise")
					: way == null
						? Shared.Practice.STAGES_NAME[stage]
						: layout.name,
				22,
				ui.ink,
				true
			),
			0
		);
		if (android.os.Build.VERSION.SDK_INT >= 28) title.setAccessibilityHeading(true);
		// A usual layout has no gesture to explain: only its words are to write.
		if (layout.big != null) add(
			ui.text(way == null ? Shared.Practice.STAGES_HELP[stage] : way.help(), 15, ui.dim, false),
			4
		);
		bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
		bar.setMax(length());
		bar.setProgressTintList(android.content.res.ColorStateList.valueOf(ui.hot));
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(12);
		head.addView(bar, p);
		word = add(ui.text("", 38, ui.ink, false), 18);
		word.setGravity(Gravity.CENTER);
		told = add(ui.text("", 16, ui.ink, false), 8);
		told.setGravity(Gravity.CENTER);
		told.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		LinearLayout row = new LinearLayout(this);
		row.setGravity(Gravity.CENTER);
		button(
			row,
			left() ? "Passer à la main droite" : "Passer à la main gauche",
			new Act() {
				void run() {
					prefs
						.edit()
						.putInt("hand" + Mode.now(prefs, keys.getMeasuredWidth() / ui.dp >= Store.WIDE).key, left() ? 2 : 1)
						.apply();
					keys.rebuild();
					keys.requestLayout();
					keys.invalidate();
					begin();
				}
			}
		);
		button(
			row,
			"Fermer",
			new Act() {
				void run() {
					finish();
				}
			}
		);
		LinearLayout.LayoutParams r = new LinearLayout.LayoutParams(-1, -2);
		r.topMargin = ui.px(16);
		head.addView(row, r);
		show("");
	}

	private boolean left() {
		return (
			prefs.getInt("hand" + Mode.now(prefs, keys.getMeasuredWidth() / ui.dp >= Store.WIDE).key, Shared.Defaults.HAND) ==
			1
		);
	}

	/** A board whose touches make no word: its letters, one by one. */
	private String[] letters() {
		StringBuilder b = new StringBuilder();
		for (char c = 'a'; c <= 'z'; c++) if (writes(c, stage == 0)) b.append(c);
		// Another alphabet: its own letters.
		if (b.length() == 0) for (String[] key : layout.rows.values())
			if (key[0] != null && key[0].length() == 1 && Character.isLetter(key[0].charAt(0))) b.append(key[0]);
		return new String[] { b.toString() };
	}

	private TextView add(TextView t, int above) {
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(above);
		head.addView(t, p);
		return t;
	}

	private static void write(TextView to, String s) {
		to.setText(s);
	}

	private void button(LinearLayout row, String name, Act act) {
		TextView t = ui.text(name, 15, ui.hot, true);
		t.setGravity(Gravity.CENTER);
		t.setMinHeight(ui.px(Ui.TARGET));
		t.setPadding(ui.px(16), 0, ui.px(16), 0);
		ui.press(t, ui.soft, ui.px(24));
		Ui.tap(t, act);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
		p.setMargins(ui.px(6), 0, ui.px(6), 0);
		row.addView(t, p);
	}

	private int length() {
		int n = 0;
		for (String w : words) n += w.length();
		return n;
	}

	// ----- The next letter -----

	private static final String[] WAYS = {
		"vers le haut",
		"vers le haut, à droite",
		"vers la droite",
		"vers le bas, à droite",
		"vers le bas",
		"vers le bas, à gauche",
		"vers la gauche",
		"vers le haut, à gauche",
	};

	/** The word with its next letter in the accent, and how to write that one. */
	private void show(String before) {
		String w = words.get(at);
		SpannableString s = new SpannableString(w);
		int kept = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE;
		s.setSpan(new ForegroundColorSpan(ui.dim), 0, letter, kept);
		s.setSpan(new ForegroundColorSpan(ui.hot), letter, letter + 1, kept);
		s.setSpan(new StyleSpan(Typeface.BOLD), letter, letter + 1, kept);
		word.setText(s);
		String next = w.substring(letter, letter + 1),
			small = Hotstrings.lower(next),
			code = code(small, false);
		if (way != null) {
			write(told, before + "« " + next + " » : " + way.how(small));
			keys.ask(small);
			bar.setProgress(written);
			return;
		}
		boolean capital = !small.equals(next);
		int side = keys.sideOf(code);
		String how =
			side < 0
				? capital
					? "un cercle sur sa touche"
					: "un appui"
				: (capital ? "aller et revenir " : "un glissé ") + WAYS[side];
		write(told, before + "« " + next + " » : " + how);
		bar.setProgress(written);
		keys.light(code);
	}

	@Override
	public void touched(String v, float x, float y) {
		value(v);
	}

	@Override
	public void value(String v) {
		if (Way.is(v)) {
			way.takes(v.substring(1));
			return;
		}
		String next = words.get(at).substring(letter, letter + 1);
		boolean right = Guess.is(v) ? Guess.letters(v).contains(next) : v.equals(next);
		keys.used();
		if (from == 0) from = SystemClock.uptimeMillis();
		if (!right) {
			missed++;
			show(Guess.is(v) ? "Une autre touche. " : "Lu « " + layout.show(v) + " ». ");
			return;
		}
		written++;
		if (++letter == words.get(at).length()) {
			letter = 0;
			if (++at == words.size()) {
				end();
				return;
			}
		}
		show("");
	}

	/** The stage is done: how it went, and the next one. */
	private void end() {
		long ms = Math.max(1, SystemClock.uptimeMillis() - from);
		int speed = (int) ((written * MINUTE) / ms),
			best = prefs.getInt(BEST + layout.id, 0);
		prefs
			.edit()
			.putInt(DONE + layout.id, Math.max(prefs.getInt(DONE + layout.id, 0), stage + 1))
			.putInt(BEST + layout.id, Math.max(best, speed))
			.apply();
		keys.light(null);
		at = letter = 0;
		write(word, "Bravo");
		bar.setProgress(written);
		String errors = missed == 0 ? "sans erreur" : missed == 1 ? "1 erreur" : missed + " erreurs";
		write(
			told,
			speed +
				" lettres par minute, " +
				errors +
				(best > 0 && speed > best ? ". Meilleur résultat jusqu’ici" : best > 0 ? ". Meilleur résultat : " + best : "")
		);
		LinearLayout row = new LinearLayout(this);
		row.setGravity(Gravity.CENTER);
		final boolean more = stage < last();
		button(
			row,
			more ? "Suite : " + Hotstrings.lower(Shared.Practice.STAGES_NAME[stage + 1]) : "Recommencer",
			new Act() {
				void run() {
					stage = more ? stage + 1 : 0;
					begin();
				}
			}
		);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(14);
		head.addView(row, head.indexOfChild(told) + 1, p);
	}

	@Override
	protected void onPause() {
		super.onPause();
		if (way != null) way.clear();
	}

	// ----- The other keys do nothing here -----

	@Override
	public void enter() {}

	@Override
	public void back() {}

	@Override
	public void move(int by) {}

	@Override
	public void tab() {}

	@Override
	public void nextKeyboard() {}

	@Override
	public void hide() {
		finish();
	}

	@Override
	public void word() {}

	@Override
	public void emojis() {}

	@Override
	public void list() {}

	@Override
	public void settings() {}

	@Override
	public void tool(int i) {}

	@Override
	public void voice() {}

	@Override
	public void speak() {}

	@Override
	public void clips() {}

	@Override
	public void paste(String text) {}

	@Override
	public void act(String action) {}

	@Override
	public void edit(String code) {}
}

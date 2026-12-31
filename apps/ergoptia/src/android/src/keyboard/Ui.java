package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.DialogInterface;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.CompoundButton;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;
import java.util.Arrays;

/** The building blocks of the settings: cards of rows, each row a name, a short help and its control. */
final class Ui {

	/** One of the drawings of Icons as a view. */
	static final class Picture extends View {

		private final String icon;
		private final int color, size;

		Picture(Context c, String icon, int color, int size) {
			super(c);
			this.icon = icon;
			this.color = color;
			this.size = size;
		}

		@Override
		protected void onMeasure(int w, int h) {
			setMeasuredDimension(size, size);
		}

		@Override
		protected void onDraw(Canvas c) {
			Icons.draw(c, icon, getWidth() / 2f, getHeight() / 2f, size, color, false);
		}
	}

	final Activity a;
	/** The general settings, or those of the situation whose page is drawn. */
	SharedPreferences prefs;
	final float dp;
	final int page, card, ink, dim, line, hot, soft, onHot;
	/** The least side of what a finger presses, in dp: smaller, a trembling hand or a large finger misses it. */
	static final int TARGET = 48;
	/** A longer value goes under its name. */
	private static final int WIDE = 22;
	private LinearLayout box, into;
	/** Who is told of each line as it is drawn, or null: the search of the settings. */
	Finder.Listener lines;
	/** The settings the page holds, drawn or not. */
	final java.util.Set<String> keys = new java.util.LinkedHashSet<String>();

	/** Puts one setting back to its own value, once asked by the arrow of its row. */
	interface Origin {
		void back(String name, String key);
	}

	Origin origin;
	private final java.util.Map<String, View> marks = new java.util.HashMap<String, View>();

	/** Shows the arrow of a setting that is no longer the usual one, and hides it when it is again. */
	void changed(String key) {
		View mark = marks.get(key);
		if (mark != null) mark.setVisibility(ConfigFile.changed(prefs, key) ? View.VISIBLE : View.GONE);
	}

	/** Says which setting the next line is, to the search and to the page. */
	private void about(String key, boolean isSwitch) {
		if (key != null) keys.add(key);
		elsewhere = key == null ? "" : elsewhere(key);
		if (lines == null) return;
		lines.key = key;
		lines.isSwitch = isSwitch;
	}

	/** What the next row says of the situations where its setting has another value, or an empty text. */
	private String elsewhere = "";

	private String elsewhere(String key) {
		if (prefs instanceof InForce || !Situation.takes(key)) return "";
		java.util.List<String> in = new java.util.ArrayList<String>();
		for (String s : Shared.Situations.SITUATIONS_ID)
			if (ConfigFile.changed(prefs, Situation.key(s, key))) in.add(Situation.name(s));
		return in.isEmpty()
			? ""
			: Shared.Texts.SITUATIONS_ELSEWHERE.replace("{situations}", android.text.TextUtils.join(" ; ", in));
	}

	/** The arrow at the end of a row, which puts its setting back. */
	private void mark(LinearLayout row, final String name, final String key) {
		if (key == null || origin == null) return;
		android.widget.FrameLayout back = new android.widget.FrameLayout(a);
		back.addView(
			new Picture(a, Icons.UNDO, hot, px(20)),
			new android.widget.FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		String usual = Changes.usual(key);
		back.setContentDescription(
			name +
				" : " +
				(usual == null ? Shared.Texts.SETTINGS_ORIGIN_ONLY : Shared.Texts.SETTINGS_ORIGIN.replace("{value}", usual))
		);
		back.setTooltipText(back.getContentDescription());
		press(back, 0, px(TARGET / 2));
		Ui.tap(
			back,
			new Act() {
				void run() {
					origin.back(name, key);
				}
			}
		);
		row.addView(back, new LinearLayout.LayoutParams(px(TARGET), px(TARGET)));
		marks.put(key, back);
		changed(key);
	}

	Ui(Activity a) {
		this.a = a;
		prefs = Store.prefs(a);
		dp = a.getResources().getDisplayMetrics().density;
		Palette p = Palette.of(a);
		page = p.page;
		card = p.card;
		ink = p.text;
		dim = p.help;
		line = p.line;
		hot = p.strong;
		soft = p.tint;
		onHot = p.strongInk;
	}

	int px(float v) {
		return Math.round(v * dp);
	}

	/** Every following block goes to this column. */
	void begin(LinearLayout column) {
		box = column;
		into = column;
		if (lines != null) lines.key = null;
	}

	/** The next rows go to this card, one that was begun before. */
	void into(LinearLayout card) {
		into = card;
	}

	LinearLayout column() {
		return into;
	}

	void put(View v) {
		into.addView(v, new LinearLayout.LayoutParams(-1, -2));
	}

	static GradientDrawable shape(int fill, float round) {
		GradientDrawable g = new GradientDrawable();
		g.setColor(fill);
		g.setCornerRadius(round);
		return g;
	}

	void press(View v, int fill, float round) {
		v.setBackground(new RippleDrawable(ColorStateList.valueOf(Palette.clear(dim, 51)), shape(fill, round), null));
	}

	void card(String title) {
		card(title, "");
	}

	void card(String title, String help) {
		into = box;
		if (lines != null) {
			lines.section = title;
			lines.words = "";
		}
		heading(title, help);
		LinearLayout c = new LinearLayout(a);
		c.setOrientation(LinearLayout.VERTICAL);
		c.setBackground(shape(card, px(18)));
		c.setPadding(px(16), px(4), px(16), px(4));
		c.setClipToOutline(true);
		c.setDividerDrawable(rule());
		c.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
		put(c);
		into = c;
	}

	/** A title a screen reader can jump to, with its sentence. */
	void heading(String title, String help) {
		TextView t = text(title, 17, ink, true);
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		t.setPadding(px(6), px(22), px(6), px(help.isEmpty() ? 8 : 2));
		put(t);
		if (help.isEmpty()) return;
		TextView h = text(help, 14, dim, false);
		h.setPadding(px(6), 0, px(6), px(8));
		put(h);
	}

	/** The thin line between two rows. */
	GradientDrawable rule() {
		GradientDrawable g = new GradientDrawable();
		g.setColor(line);
		g.setSize(1, Math.max(1, px(1)));
		return g;
	}

	TextView text(String s, float size, int color, boolean bold) {
		TextView t = new TextView(a);
		t.setText(s);
		t.setTextSize(size);
		t.setTextColor(color);
		if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
		return t;
	}

	TextView note(String s) {
		TextView t = text(s, 14, dim, false);
		t.setPadding(0, px(12), 0, px(12));
		put(t);
		return t;
	}

	private static final View.AccessibilityDelegate BUTTON = new View.AccessibilityDelegate() {
		@Override
		public void onInitializeAccessibilityNodeInfo(View v, AccessibilityNodeInfo n) {
			super.onInitializeAccessibilityNodeInfo(v, n);
			n.setClassName(android.widget.Button.class.getName());
		}
	};

	/** What a press on this view does; a screen reader then calls it a button, whatever it is made of. */
	static void tap(View v, View.OnClickListener act) {
		v.setOnClickListener(act);
		v.setAccessibilityDelegate(BUTTON);
	}

	/** Tells the search of a line that no row says, as a choice made of pictures. */
	void known(String name, String[] words, View v) {
		if (lines != null) lines.line(name, "", android.text.TextUtils.join(" ", words), v);
	}

	/** A row: its name and help on the left, `control` on the right. */
	LinearLayout row(String name, String help, View control) {
		return row(name, help, new String[0], control);
	}

	private LinearLayout row(String name, String help, String[] words, View control) {
		LinearLayout r = new LinearLayout(a),
			l = new LinearLayout(a);
		r.setGravity(Gravity.CENTER_VERTICAL);
		r.setMinimumHeight(px(58));
		r.setPadding(0, px(8), 0, px(8));
		l.setOrientation(LinearLayout.VERTICAL);
		l.addView(text(name, 16, ink, false));
		if (!help.isEmpty()) l.addView(text(help, 13.5f, dim, false));
		if (!elsewhere.isEmpty()) l.addView(text(elsewhere, 13.5f, hot, false));
		elsewhere = "";
		r.addView(l, new LinearLayout.LayoutParams(0, -2, 1));
		// What this system lacks has nothing to change.
		if (control != null) {
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
			p.leftMargin = px(12);
			r.addView(control, p);
		}
		put(r);
		told(name, help, android.text.TextUtils.join(" ", words), r);
		return r;
	}

	/** What this system lacks, at its place: its name says so, and a press shows why under it. A screen reader says both. */
	void missing(String name, String reason) {
		if (lines != null) lines.isMissing = true;
		LinearLayout r = row(name, "", null),
			said = (LinearLayout) r.getChildAt(0);
		((TextView) said.getChildAt(0)).setTextColor(dim);
		final TextView why = text(reason, 13.5f, dim, false);
		why.setVisibility(View.GONE);
		said.addView(why);
		r.setContentDescription(name + ". " + reason);
		Ui.tap(
			r,
			new Act() {
				void run() {
					why.setVisibility(why.getVisibility() == View.GONE ? View.VISIBLE : View.GONE);
				}
			}
		);
	}

	private void told(String name, String help, String words, View v) {
		if (lines == null) return;
		lines.line(name, help, words, v);
		lines.key = null;
		lines.isSwitch = false;
		lines.isMissing = false;
	}

	/** A row that opens something; the text on its right is returned. */
	TextView link(String name, String help, String value, Act act) {
		return link(name, help, value, new String[0], act);
	}

	/** A changed setting: a press leads to it, its arrow puts it back. */
	void changed(String name, String value, String key, Act act) {
		mark(rowOf(link(name, "", value, act)), name, key);
	}

	/** @param words What else the search finds it by. */
	private TextView link(String name, String help, String value, String[] words, Act act) {
		LinearLayout e = new LinearLayout(a);
		e.setGravity(Gravity.CENTER_VERTICAL);
		TextView v = text(value, 15, hot, true);
		v.setGravity(Gravity.END);
		v.setMaxWidth(px(190));
		e.addView(v);
		Picture p = new Picture(a, Icons.NEXT, dim, px(18));
		e.addView(p);
		LinearLayout r = row(name, help, words, e);
		Ui.tap(r, act);
		if (value.length() > WIDE) {
			e.removeView(v);
			v.setMaxWidth(Integer.MAX_VALUE);
			v.setGravity(Gravity.START);
			((LinearLayout) r.getChildAt(0)).addView(v);
		}
		r.setForeground(
			new RippleDrawable(ColorStateList.valueOf(Palette.clear(dim, 51)), null, shape(Palette.WHITE, px(8)))
		);
		return v;
	}

	Switch toggle(String name, String help, String key, boolean def, Act then) {
		return toggle(name, help, prefs.getBoolean(key, def), key, then);
	}

	/** A switch that keeps nothing itself: `then` does what it says. */
	Switch toggle(String name, String help, boolean now, Act then) {
		return toggle(name, help, now, null, then);
	}

	private Switch toggle(String name, String help, boolean now, final String key, final Act then) {
		final Switch w = new Switch(a);
		w.setChecked(now);
		w.setContentDescription(name);
		w.setMinHeight(px(48));
		w.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
		w.setThumbTintList(states(hot, dim));
		w.setTrackTintList(states(Palette.clear(hot, 140), Palette.clear(dim, 110)));
		about(key, key != null);
		LinearLayout r = row(name, help, w);
		mark(r, name, key);
		r.setOnClickListener(
			new Act() {
				void run() {
					w.toggle();
				}
			}
		);
		as(r, w);
		w.setOnCheckedChangeListener(
			new CompoundButton.OnCheckedChangeListener() {
				public void onCheckedChanged(CompoundButton b, boolean on) {
					if (key != null) prefs.edit().putBoolean(key, on).apply();
					if (then != null) then.run();
				}
			}
		);
		return w;
	}

	/** A line of the menu: its drawing, its name and what is set now. */
	View entry(String icon, String name, String now, boolean on, Act act) {
		LinearLayout r = new LinearLayout(a),
			l = new LinearLayout(a);
		r.setGravity(Gravity.CENTER_VERTICAL);
		r.setMinimumHeight(px(64));
		r.setPadding(px(16), px(8), px(12), px(8));
		android.widget.FrameLayout tile = new android.widget.FrameLayout(a);
		tile.setBackground(shape(on ? hot : soft, px(12)));
		tile.addView(
			new Picture(a, icon, on ? onHot : hot, px(22)),
			new android.widget.FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		r.addView(tile, new LinearLayout.LayoutParams(px(40), px(40)));
		l.setOrientation(LinearLayout.VERTICAL);
		l.addView(text(name, 16, ink, on));
		if (!now.isEmpty()) {
			TextView n = text(now, 13.5f, dim, false);
			l.addView(n);
		}
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -2, 1);
		p.leftMargin = px(14);
		r.addView(l, p);
		r.addView(new Picture(a, Icons.NEXT, dim, px(18)));
		press(r, on ? soft : 0, 0);
		r.setSelected(on);
		Ui.tap(r, act);
		put(r);
		return r;
	}

	/** A card whose lines go from edge to edge. */
	void menu(String title) {
		card(title);
		into.setPadding(0, 0, 0, 0);
	}

	private static ColorStateList states(int on, int off) {
		return new ColorStateList(new int[][] { { android.R.attr.state_checked }, {} }, new int[] { on, off });
	}

	/** A screen reader meets one switch: the whole row. */
	private static void as(View row, final Switch w) {
		row.setAccessibilityDelegate(
			new View.AccessibilityDelegate() {
				@Override
				public void onInitializeAccessibilityNodeInfo(View v, AccessibilityNodeInfo n) {
					super.onInitializeAccessibilityNodeInfo(v, n);
					n.setClassName(Switch.class.getName());
					n.setCheckable(true);
					n.setChecked(w.isChecked());
				}
			}
		);
	}

	/** A line under the name of a switch, for what changes while the page is open. */
	TextView under(Switch w) {
		TextView t = text("", 13.5f, dim, false);
		((LinearLayout) ((LinearLayout) w.getParent()).getChildAt(0)).addView(t);
		return t;
	}

	void toggle(String name, String help, String key, boolean def) {
		toggle(name, help, key, def, null);
	}

	/** Receives a number the user sets. */
	interface Number {
		void chosen(int value);
	}

	void slider(String name, String unit, String key, int def, int min, int max, int step) {
		slider(name, "", unit, key, def, min, max, step);
	}

	void slider(String name, String help, String unit, final String key, int def, int min, int max, int step) {
		about(key, false);
		slider(
			name,
			help,
			key,
			unit,
			prefs.getInt(key, def),
			min,
			max,
			step,
			new Number() {
				public void chosen(int value) {
					prefs.edit().putInt(key, value).apply();
				}
			}
		);
	}

	void slider(String name, String unit, int now, int min, int max, int step, Number then) {
		slider(name, "", null, unit, now, min, max, step, then);
	}

	private void slider(
		String name,
		String help,
		String key,
		final String unit,
		int now,
		final int min,
		int max,
		final int step,
		final Number then
	) {
		LinearLayout l = new LinearLayout(a),
			h = new LinearLayout(a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setPadding(0, px(10), 0, px(4));
		final TextView v = text(now + unit, 15, hot, true);
		h.addView(text(name, 16, ink, false), new LinearLayout.LayoutParams(0, -2, 1));
		h.addView(v);
		h.setGravity(Gravity.CENTER_VERTICAL);
		mark(h, name, key);
		l.addView(h);
		if (!help.isEmpty()) l.addView(text(help, 13.5f, dim, false));
		SeekBar b = new SeekBar(a);
		b.setMax((max - min) / step);
		b.setProgress((now - min) / step);
		b.setMinimumHeight(px(TARGET));
		b.setPadding(px(10), px(12), px(10), px(12));
		b.setContentDescription(name);
		b.setProgressTintList(ColorStateList.valueOf(hot));
		b.setThumbTintList(ColorStateList.valueOf(hot));
		b.setProgressBackgroundTintList(ColorStateList.valueOf(dim));
		l.addView(b, new LinearLayout.LayoutParams(-1, -2));
		b.setOnSeekBarChangeListener(
			new Slid() {
				public void onProgressChanged(SeekBar x, int p, boolean user) {
					String shown = min + p * step + unit;
					v.setText(shown);
					if (user) then.chosen(min + p * step);
				}
			}
		);
		put(l);
		told(name, help, "", l);
	}

	/** Where a bar was dragged to, at each step: neither the landing of the finger nor its leaving changes anything. */
	abstract static class Slid implements SeekBar.OnSeekBarChangeListener {

		public final void onStartTrackingTouch(SeekBar x) {}

		public final void onStopTrackingTouch(SeekBar x) {}
	}

	/** A row that opens the list of its choices. */
	void choice(
		final String name,
		String help,
		final String key,
		final String[] ids,
		final String[] names,
		final String def,
		final Act then
	) {
		final TextView[] v = new TextView[1];
		about(key, false);
		v[0] = link(
			name,
			help,
			names[index(ids, prefs.getString(key, def))],
			names,
			new Act() {
				void run() {
					pick(
						name,
						names,
						index(ids, prefs.getString(key, def)),
						new DialogInterface.OnClickListener() {
							public void onClick(DialogInterface d, int i) {
								d.dismiss();
								v[0].setText(names[i]);
								prefs.edit().putString(key, ids[i]).apply();
								if (then != null) then.run();
							}
						}
					);
				}
			}
		);
		mark(rowOf(v[0]), name, key);
	}

	/** The row of the value of a link, which stands on its right or, when it is long, under its name. */
	private static LinearLayout rowOf(TextView value) {
		return (LinearLayout) value.getParent().getParent();
	}

	void numbers(
		final String name,
		String help,
		final String key,
		final int[] values,
		final String[] names,
		final int def
	) {
		final TextView[] v = new TextView[1];
		int at = 0;
		for (int i = 0; i < values.length; i++) if (values[i] == prefs.getInt(key, def)) at = i;
		about(key, false);
		v[0] = link(
			name,
			help,
			names[at],
			names,
			new Act() {
				void run() {
					int at = 0;
					for (int i = 0; i < values.length; i++) if (values[i] == prefs.getInt(key, def)) at = i;
					pick(
						name,
						names,
						at,
						new DialogInterface.OnClickListener() {
							public void onClick(DialogInterface d, int i) {
								d.dismiss();
								v[0].setText(names[i]);
								prefs.edit().putInt(key, values[i]).apply();
							}
						}
					);
				}
			}
		);
		mark(rowOf(v[0]), name, key);
	}

	private static int index(String[] ids, String id) {
		return Math.max(0, Arrays.asList(ids).indexOf(id));
	}

	void pick(String title, String[] names, int at, DialogInterface.OnClickListener l) {
		new AlertDialog.Builder(a)
			.setTitle(title)
			.setSingleChoiceItems(names, at, l)
			.setNegativeButton("Fermer", null)
			.show();
	}

	/** Two or three exclusive choices side by side. */
	LinearLayout segments(final String[] names, int at, final DialogInterface.OnClickListener l) {
		final LinearLayout r = new LinearLayout(a);
		r.setBackground(shape(line, px(14)));
		r.setPadding(px(3), px(3), px(3), px(3));
		for (int i = 0; i < names.length; i++) {
			final int n = i;
			TextView t = text(names[i], 15, ink, true);
			t.setGravity(Gravity.CENTER);
			t.setMinHeight(px(TARGET));
			Ui.tap(
				t,
				new Act() {
					void run() {
						mark(r, n);
						l.onClick(null, n);
					}
				}
			);
			r.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
		}
		mark(r, at);
		return r;
	}

	private void mark(LinearLayout r, int at) {
		for (int i = 0; i < r.getChildCount(); i++) {
			TextView t = (TextView) r.getChildAt(i);
			t.setBackground(i == at ? shape(hot, px(11)) : null);
			t.setTextColor(i == at ? onHot : dim);
			t.setSelected(i == at);
		}
	}

	TextView button(String name, boolean strong, Act act) {
		TextView b = text(name, 16, strong ? onHot : hot, true);
		b.setGravity(Gravity.CENTER);
		b.setMinHeight(px(50));
		b.setPadding(px(16), px(8), px(16), px(8));
		press(b, strong ? hot : soft, px(14));
		Ui.tap(b, act);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = px(8);
		p.bottomMargin = px(8);
		into.addView(b, p);
		if (lines != null) lines.line(name, "", "", b);
		return b;
	}

	EditText field(String hint, boolean lines) {
		EditText t = new EditText(a);
		t.setHint(hint);
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setHintTextColor(dim);
		t.setBackground(shape(page, px(12)));
		t.setPadding(px(14), px(12), px(14), px(12));
		if (lines) {
			t.setMinLines(3);
			t.setGravity(Gravity.TOP);
		} else {
			t.setSingleLine();
			// After it: asking for one line forgets the least height.
			t.setMinHeight(px(50));
		}
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = px(8);
		p.bottomMargin = px(4);
		into.addView(t, p);
		return t;
	}

	void say(String s) {
		android.widget.Toast.makeText(a, s, s.length() > 40 ? 1 : 0).show();
	}
}

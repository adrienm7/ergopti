package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.net.Uri;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.json.JSONException;

/**
 * What the page of the vibrations and the sounds draws by itself: the styles, what each event gives, the user's own
 * vibrations and sound, and the file that carries a style.
 */
final class FeelRows {

	static final int SAVE = 50, // system-api: what Android hands back with the answer of a screen
		OPEN = 51,
		SOUND = 52;
	static final int SIDE = 20,
		GAP = 10,
		BETWEEN = 6,
		ROUND = 12,
		PAD = 96,
		LONG_SIDE = 88,
		HIGH = 28,
		LEAST = 2;
	static final float SIZE = 14.5f;
	/** How long after the last touch a rhythm is over, in milliseconds. */
	private static final long OVER = 2 * Shared.Feedback.LIMITS_MOST_PAUSE;

	private final Ui ui;
	private final Feel feel;
	private final UndoBar undo;
	private final Act again;

	FeelRows(Ui ui, Feel feel, UndoBar undo, Act again) {
		this.ui = ui;
		this.feel = feel;
		this.undo = undo;
		this.again = again;
	}

	// ----- Trying -----

	/** A row of keys that do what theirs does, and what this device cannot do. */
	void tries() {
		if (!Feel.vibrates(ui.a)) ui.note(Shared.Texts.FEEDBACK_NO_MOTOR);
		else if (!Feel.grades(ui.a)) ui.note(Shared.Texts.FEEDBACK_NO_FORCE);
		LinearLayout l = new LinearLayout(ui.a);
		l.setPadding(0, ui.px(GAP), 0, ui.px(GAP));
		for (int i = 0; i < Shared.Feedback.TRIES_EVENT.length; i++) {
			final int event = Arrays.asList(Shared.Feedback.EVENTS_ID).indexOf(Shared.Feedback.TRIES_EVENT[i]);
			TextView b = small(
				ui,
				Shared.Feedback.TRIES_NAME[i],
				Shared.Texts.FEEDBACK_TRY_IT.replace("{what}", Shared.Feedback.EVENTS_NAME[event]),
				new Act() {
					void run() {
						feel.tried(event);
					}
				}
			);
			// Each as wide as its word asks, so that the longest is never cut on a narrow phone.
			b.setPadding(0, 0, 0, 0);
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2, 1);
			if (l.getChildCount() > 0) p.setMarginStart(ui.px(BETWEEN));
			l.addView(b, p);
		}
		ui.put(l);
	}

	private static TextView small(Ui ui, String name, String said, Act act) {
		TextView b = ui.text(name, SIZE, ui.hot, true);
		b.setGravity(Gravity.CENTER);
		b.setSingleLine();
		// After the line above, which forgets it.
		b.setMinHeight(ui.px(Ui.TARGET));
		b.setMinWidth(ui.px(Ui.TARGET));
		b.setPadding(ui.px(BETWEEN), 0, ui.px(BETWEEN), 0);
		b.setContentDescription(said);
		ui.press(b, ui.soft, ui.px(ROUND));
		Ui.tap(b, act);
		return b;
	}

	// ----- Styles -----

	void styles() {
		final String matching = FeelStyle.theme(ui.prefs);
		if (!matching.isEmpty() && !matching.equals(Palette.theme(ui.a))) ui.link(
			Shared.Texts.FEEDBACK_THEME.replace("{name}", Palette.named(matching)),
			Shared.Texts.FEEDBACK_THEME_HELP,
			"",
			new Act() {
				void run() {
					dress(matching);
				}
			}
		);
		for (int i = 0; i < Shared.Feedback.STYLES_ID.length; i++) {
			final int style = i;
			ui.link(
				Shared.Feedback.STYLES_NAME[i],
				Shared.Feedback.STYLES_HELP[i],
				"",
				new Act() {
					void run() {
						become(
							FeelStyle.ready(style),
							Shared.Texts.FEEDBACK_APPLIED.replace("{name}", Shared.Feedback.STYLES_NAME[style])
						);
					}
				}
			);
		}
	}

	/** Puts on the theme that goes with the style, in the place of the one seen now, which one press brings back. */
	private void dress(String matching) {
		final String at = Palette.worn(ui.a);
		final String before = Palette.theme(ui.a);
		final Object accent = ui.prefs.getAll().get("cHot");
		android.content.SharedPreferences.Editor e = ui.prefs.edit().putString(at, matching);
		// The accent chosen by hand is that of the theme of the day.
		if (!at.equals(Palette.NIGHT)) e.remove("cHot");
		e.apply();
		undo.offer(
			Shared.Texts.FEEDBACK_THEMED.replace("{name}", Palette.named(matching)),
			new Act() {
				void run() {
					android.content.SharedPreferences.Editor e = ui.prefs.edit().putString(at, before);
					if (accent != null) e.putInt("cHot", (Integer) accent);
					e.apply();
					again.run();
				}
			}
		);
		again.run();
	}

	/** Puts a whole style in the place of what there was, which one press brings back. */
	private void become(Map<String, Object> style, String said) {
		final Map<String, Object> before = FeelStyle.now(ui.prefs);
		FeelStyle.put(ui.prefs, style);
		undo.offer(
			said,
			new Act() {
				void run() {
					FeelStyle.put(ui.prefs, before);
					again.run();
				}
			}
		);
		again.run();
	}

	// ----- By event -----

	void events() {
		if (
			!ui.prefs.getBoolean(Feel.VIBRATE, Shared.Defaults.VIBRATE) &&
			!ui.prefs.getBoolean(Feel.SOUND, Shared.Defaults.SOUND)
		) ui.note(Shared.Texts.FEEDBACK_OFF);
		event(ui, Choices.ALL, Shared.Texts.FEEDBACK_ALL, Shared.Happens.LETTER);
		for (int i = Shared.Feedback.GROUPS_ID.length - 1; i >= 0; i--) group(i);
	}

	/** A line that opens the events of a group under it. */
	private void group(final int group) {
		final LinearLayout inside = new LinearLayout(ui.a);
		inside.setOrientation(LinearLayout.VERTICAL);
		inside.setVisibility(View.GONE);
		inside.setPadding(ui.px(GAP), 0, 0, 0);
		final String id = Shared.Feedback.GROUPS_ID[group];
		List<String> words = new ArrayList<String>();
		for (int e = 0; e < Shared.Feedback.EVENTS_ID.length; e++) if (
			Shared.Feedback.EVENTS_GROUP[e].equals(id)
		) words.add(Shared.Feedback.EVENTS_NAME[e]);
		final TextView[] state = new TextView[1];
		state[0] = ui.link(
			Shared.Feedback.GROUPS_NAME[group],
			"",
			Shared.Texts.FEEDBACK_OPEN,
			words.toArray(new String[0]),
			new Act() {
				void run() {
					boolean opens = inside.getVisibility() == View.GONE;
					if (opens && inside.getChildCount() == 0) fill(inside, id);
					inside.setVisibility(opens ? View.VISIBLE : View.GONE);
					state[0].setText(opens ? Shared.Texts.FEEDBACK_SHUT : Shared.Texts.FEEDBACK_OPEN);
				}
			}
		);
		ui.put(inside);
	}

	private void fill(LinearLayout inside, String group) {
		Ui u = new Ui(ui.a);
		u.begin(inside);
		int first = -1;
		for (int e = 0; e < Shared.Feedback.EVENTS_ID.length; e++) {
			if (!Shared.Feedback.EVENTS_GROUP[e].equals(group)) continue;
			if (first < 0) event(u, Choices.OF_GROUP + group, Shared.Texts.FEEDBACK_WHOLE_GROUP, (first = e));
			event(u, Shared.Feedback.EVENTS_ID[e], Shared.Feedback.EVENTS_NAME[e], e);
		}
	}

	/** The line of one event, of a group or of them all: what it gives, and the window that changes it. */
	private void event(final Ui u, final String id, final String name, final int like) {
		final TextView[] shown = new TextView[1];
		final Act tells = new Act() {
			void run() {
				shown[0].setText(
					Shared.Texts.FEEDBACK_BOTH.replace("{vibration}", vibration(chosen(Feel.FELT, id), id)).replace(
						"{sound}",
						sound(chosen(Feel.HEARD, id), id)
					)
				);
			}
		};
		// A value this long goes under the name, where the sentence has room.
		shown[0] = u.link(
			name,
			"",
			Shared.Texts.FEEDBACK_BOTH,
			new Act() {
				void run() {
					window(id, name, like, tells);
				}
			}
		);
		tells.run();
	}

	private String chosen(String side, String id) {
		String v = Feel.choices(ui.prefs, side).get(id);
		return v == null ? silent(id) : v;
	}

	/** What an event, a group or all of them say until the user chooses. */
	private static String silent(String id) {
		return id.equals(Choices.ALL) ? Choices.MAIN : id.startsWith(Choices.OF_GROUP) ? Choices.USUAL : Choices.GROUP;
	}

	private void choose(String side, String id, String choice) {
		Map<String, String> all = Feel.choices(ui.prefs, side);
		// What says nothing is not written: the text stays as short as what was chosen.
		if (choice.equals(silent(id))) all.remove(id);
		else all.put(id, choice);
		ui.prefs.edit().putString(side, Choices.write(all)).apply();
	}

	private void window(final String id, String name, final int like, final Act tells) {
		final Ui u = window();
		final TextView[] values = new TextView[2];
		values[0] = u.link(
			Shared.Texts.FEEDBACK_VIBRATION,
			"",
			vibration(chosen(Feel.FELT, id), id),
			new Act() {
				void run() {
					patterns(
						id,
						new Said() {
							void chosen(String v) {
								choose(Feel.FELT, id, v);
								values[0].setText(vibration(v, id));
								tells.run();
								feels(v, like);
							}
						}
					);
				}
			}
		);
		values[1] = u.link(
			Shared.Texts.FEEDBACK_SOUND,
			"",
			sound(chosen(Feel.HEARD, id), id),
			new Act() {
				void run() {
					voices(
						Shared.Texts.FEEDBACK_SOUND,
						id,
						usual(id),
						false,
						chosen(Feel.HEARD, id),
						like,
						new Said() {
							void chosen(String v) {
								choose(Feel.HEARD, id, v);
								values[1].setText(sound(v, id));
								tells.run();
							}
						}
					);
				}
			}
		);
		u.button(
			Shared.Texts.FEEDBACK_TRY_NOW,
			false,
			new Act() {
				void run() {
					feel.tried(like);
				}
			}
		);
		show(u, name, false);
	}

	/** Lets a vibration just chosen be felt; one that leaves it to something else has the key speak. */
	private void feels(String id, int like) {
		Rhythm r = feel.named(id);
		if (r != null) feel.vibrate(r);
		else if (id.equals(Choices.MAIN)) feel.tried(like);
	}

	/** Who is told of a choice. */
	private abstract static class Said {

		abstract void chosen(String id);
	}

	/** The choices that are no pattern nor voice, for an event, a group or all. */
	private static String[] usual(String id) {
		return id.equals(Choices.ALL)
			? new String[] { Choices.MAIN, Choices.NONE }
			: id.startsWith(Choices.OF_GROUP)
				? new String[] { Choices.USUAL, Choices.NONE, Choices.MAIN }
				: new String[] { Choices.GROUP, Choices.USUAL, Choices.NONE, Choices.MAIN };
	}

	/** The name of a choice that is no pattern nor voice, or null. */
	private static String plain(String choice, String id) {
		if (choice.equals(Choices.GROUP)) return Shared.Texts.FEEDBACK_GROUP;
		if (choice.equals(Choices.USUAL)) return Shared.Texts.FEEDBACK_USUAL;
		if (choice.equals(Choices.NONE)) return Shared.Texts.FEEDBACK_NOTHING;
		if (!choice.equals(Choices.MAIN)) return null;
		return id.equals(Choices.ALL) ? Shared.Texts.FEEDBACK_ABOVE : Shared.Texts.FEEDBACK_MAIN;
	}

	/** A name that is gone leaves its event to its group, and so it says. */
	private String vibration(String choice, String id) {
		String plain = plain(choice, id);
		Rhythm r = plain == null ? feel.named(choice) : null;
		return plain != null ? plain : r == null ? Shared.Texts.FEEDBACK_GROUP : r.name;
	}

	private String sound(String choice, String id) {
		String plain = plain(choice, id);
		if (plain != null) return plain;
		String name = voice(choice);
		return name == null || !Sounds.exists(ui.a, choice) ? Shared.Texts.FEEDBACK_GROUP : name;
	}

	private static String voice(String id) {
		if (id.equals(Feel.OWN)) return Shared.Feedback.SOUNDS_OWN_NAME;
		int i = Arrays.asList(Shared.Feedback.VOICES_ID).indexOf(id);
		return i < 0 ? null : Shared.Feedback.VOICES_NAME[i];
	}

	// ----- Lists -----

	private Ui window() {
		Ui u = new Ui(ui.a);
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setPadding(ui.px(SIDE), ui.px(GAP), ui.px(SIDE), 0);
		u.begin(l);
		return u;
	}

	private AlertDialog show(Ui u, String title, boolean keeps) {
		ScrollView s = new ScrollView(ui.a);
		s.addView(u.column());
		AlertDialog.Builder b = new AlertDialog.Builder(ui.a).setTitle(title).setView(s);
		if (!keeps) b.setPositiveButton(Shared.Texts.FEEDBACK_CLOSE, null);
		else b.setPositiveButton(Shared.Texts.FEEDBACK_KEEP, null).setNegativeButton(Shared.Texts.FEEDBACK_CANCEL, null);
		return b.show();
	}

	/** The rhythms, each with its drawing; one touched is felt and chosen. */
	private void patterns(String id, final Said said) {
		Ui u = window();
		List<View> marks = new ArrayList<View>();
		String now = chosen(Feel.FELT, id);
		for (String v : usual(id)) line(u, v, plain(v, id), null, now, marks, said, null);
		for (String v : feel.own().keySet()) line(u, v, vibration(v, id), drawing(feel.named(v)), now, marks, said, null);
		for (String v : Shared.Feedback.PATTERNS_ID)
			line(u, v, vibration(v, id), drawing(feel.named(v)), now, marks, said, null);
		show(u, Shared.Texts.FEEDBACK_VIBRATION, false);
	}

	/**
	 * The sounds by family; one touched is chosen and heard, and a button lets each be heard without choosing it.
	 * @param first What stands before them: the choices that are no sound of ours.
	 * @param keys Whether only what is made for a key is offered.
	 */
	private void voices(String title, String id, String[] first, boolean keys, String now, int like, Said said) {
		Ui u = window();
		List<View> marks = new ArrayList<View>();
		VoiceList list = new VoiceList(u);
		for (String v : first)
			line(
				u,
				v,
				v.equals(Feel.ANDROID) ? Shared.Feedback.SOUNDS_PHONE_NAME : plain(v, id),
				null,
				now,
				marks,
				said,
				null
			);
		if (Sounds.exists(ui.a, Feel.OWN)) heard(u, Feel.OWN, null, now, marks, like, said);
		for (int f = 0; f < Shared.Feedback.FAMILIES_ID.length; f++) {
			list.family(Shared.Feedback.FAMILIES_NAME[f]);
			for (int v = 0; v < Shared.Feedback.VOICES_ID.length; v++) {
				if (!Shared.Feedback.VOICES_FAMILY[v].equals(Shared.Feedback.FAMILIES_ID[f])) continue;
				if (keys && Shared.Feedback.VOICES_SIGNAL[v]) continue;
				list.add(v, heard(u, Shared.Feedback.VOICES_ID[v], list.heart(v), now, marks, like, said));
			}
		}
		list.shows();
		show(u, title, false);
	}

	/** The line of one sound. */
	private View heard(Ui u, final String v, View heart, String now, List<View> marks, final int like, Said said) {
		Act hears = new Act() {
			void run() {
				feel.listen(v, like);
			}
		};
		LinearLayout beside = new LinearLayout(ui.a);
		beside.setGravity(Gravity.CENTER_VERTICAL);
		beside.addView(
			small(ui, Shared.Texts.FEEDBACK_LISTEN, Shared.Texts.FEEDBACK_LISTEN_TO.replace("{name}", voice(v)), hears)
		);
		if (heart != null) beside.addView(heart);
		return line(u, v, voice(v), beside, now, marks, said, hears);
	}

	/** One line of a list, with the mark of the chosen one. */
	private View line(
		Ui u,
		final String id,
		String name,
		View beside,
		String now,
		final List<View> marks,
		final Said said,
		final Act after
	) {
		LinearLayout right = new LinearLayout(ui.a);
		right.setGravity(Gravity.CENTER_VERTICAL);
		if (beside != null) right.addView(beside);
		final Ui.Picture mark = new Ui.Picture(ui.a, Icons.DONE, ui.hot, ui.px(SIDE));
		mark.setVisibility(id.equals(now) ? View.VISIBLE : View.INVISIBLE);
		right.addView(mark);
		final LinearLayout r = u.row(name, "", right);
		r.setSelected(id.equals(now));
		marks.add(mark);
		mark.setTag(r);
		Ui.tap(
			r,
			new Act() {
				void run() {
					for (View m : marks) {
						m.setVisibility(m == mark ? View.VISIBLE : View.INVISIBLE);
						((View) m.getTag()).setSelected(m == mark);
					}
					said.chosen(id);
					if (after != null) after.run();
				}
			}
		);
		return r;
	}

	/** The main sound of the keys: the same list, where each can be heard first. */
	void main(final String name, String help, final String[] ids, final String[] names, final Act then) {
		int at = Arrays.asList(ids).indexOf(ui.prefs.getString(Feel.SET, Shared.Defaults.SOUND_SET));
		ui.link(
			name,
			help,
			names[Math.max(0, at)],
			names,
			new Act() {
				void run() {
					voices(
						name,
						Choices.ALL,
						new String[] { Feel.ANDROID },
						true,
						ui.prefs.getString(Feel.SET, Shared.Defaults.SOUND_SET),
						Shared.Happens.LETTER,
						new Said() {
							void chosen(String v) {
								ui.prefs.edit().putString(Feel.SET, v).apply();
								then.run();
							}
						}
					);
				}
			}
		);
	}

	private View drawing(Rhythm r) {
		Drawing d = new Drawing(ui);
		d.shows(r.strokes);
		return d;
	}

	/** A rhythm drawn: how long each stroke is, how strong, and the silence between. */
	private static final class Drawing extends View {

		private final Ui ui;
		private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
		private int[][] strokes = new int[0][];

		Drawing(Ui ui) {
			super(ui.a);
			this.ui = ui;
			paint.setColor(ui.hot);
		}

		/** As large as it is asked to be, else as beside a name. */
		@Override
		protected void onMeasure(int wide, int high) {
			setMeasuredDimension(
				MeasureSpec.getMode(wide) == MeasureSpec.EXACTLY ? MeasureSpec.getSize(wide) : ui.px(LONG_SIDE),
				MeasureSpec.getMode(high) == MeasureSpec.EXACTLY ? MeasureSpec.getSize(high) : ui.px(HIGH)
			);
		}

		void shows(int[][] strokes) {
			this.strokes = strokes;
			setContentDescription(said(new Rhythm("", strokes)));
			invalidate();
		}

		private static String said(Rhythm r) {
			return (r.strokes.length == 1 ? Shared.Texts.FEEDBACK_DRAWN_ONE : Shared.Texts.FEEDBACK_DRAWN)
				.replace("{count}", String.valueOf(r.strokes.length))
				.replace("{milliseconds}", String.valueOf(r.lasts()));
		}

		@Override
		protected void onDraw(Canvas c) {
			// One scale for all, so that a short one looks short beside a long one.
			float whole = Math.max(Shared.Feedback.LIMITS_DRAWN, new Rhythm("", strokes).lasts()),
				wide = getWidth() / whole,
				at = 0;
			for (int[] s : strokes) {
				float high = (getHeight() * s[Rhythm.FORCE]) / 100f;
				c.drawRect(
					at * wide,
					getHeight() - high,
					Math.max(at * wide + ui.px(LEAST), (at + s[Rhythm.LENGTH]) * wide),
					getHeight(),
					paint
				);
				at += s[Rhythm.LENGTH] + s[Rhythm.PAUSE];
			}
		}
	}

	// ----- The user's own vibrations -----

	void patterns() {
		for (final Map.Entry<String, String> e : feel.own().entrySet()) {
			final Rhythm r = Rhythm.read(e.getValue());
			LinearLayout row = ui.row(r.name, Drawing.said(r), drawing(r));
			Ui.tap(
				row,
				new Act() {
					void run() {
						edit(e.getKey(), r);
					}
				}
			);
		}
		ui.link(
			Shared.Texts.FEEDBACK_NEW,
			Shared.Texts.FEEDBACK_NEW_HINT,
			"",
			new Act() {
				void run() {
					Map<String, String> all = feel.own();
					if (all.size() >= Shared.Feedback.LIMITS_PATTERNS) {
						ui.say(Shared.Texts.FEEDBACK_MOST.replace("{count}", String.valueOf(Shared.Feedback.LIMITS_PATTERNS)));
						return;
					}
					String id = FeelStyle.free(all);
					edit(
						id,
						new Rhythm(
							Shared.Texts.FEEDBACK_UNNAMED.replace("{number}", id.substring(FeelStyle.OWN.length())),
							new int[][] { Shared.Feedback.LIMITS_FIRST }
						)
					);
				}
			}
		);
	}

	/** The window where a vibration is made, stroke by stroke or by tapping it. */
	private void edit(final String id, Rhythm r) {
		final boolean there = feel.own().containsKey(id);
		final Ui u = window();
		final List<int[]> strokes = new ArrayList<int[]>();
		for (int[] s : r.strokes) strokes.add(s.clone());
		final EditText name = u.field(Shared.Texts.FEEDBACK_NAME, false);
		name.setText(r.name);
		final Drawing d = new Drawing(ui);
		d.shows(r.strokes);
		u.column().addView(d, new LinearLayout.LayoutParams(-1, ui.px(PAD / 2)));
		u.button(
			Shared.Texts.FEEDBACK_TRY_NOW,
			false,
			new Act() {
				void run() {
					feel.vibrate(new Rhythm("", strokes.toArray(new int[0][])));
				}
			}
		);
		final LinearLayout list = new LinearLayout(ui.a);
		list.setOrientation(LinearLayout.VERTICAL);
		final Act[] draws = new Act[1];
		draws[0] = new Act() {
			void run() {
				strokes(list, strokes, d, draws[0]);
			}
		};
		u.put(
			new Tapped(
				ui,
				new Taps() {
					void done(int[][] tapped) {
						strokes.clear();
						strokes.addAll(Arrays.asList(tapped));
						draws[0].run();
						feel.vibrate(new Rhythm("", tapped));
					}
				}
			)
		);
		u.note(Shared.Texts.FEEDBACK_RECORD_HINT);
		u.put(list);
		draws[0].run();
		u.button(
			Shared.Texts.FEEDBACK_ADD,
			false,
			new Act() {
				void run() {
					if (strokes.size() == Rhythm.MOST_STROKES) return;
					int[] last = strokes.get(strokes.size() - 1);
					if (last[Rhythm.PAUSE] == 0) last[Rhythm.PAUSE] = Shared.Feedback.LIMITS_FIRST_PAUSE;
					strokes.add(new int[] { last[Rhythm.LENGTH], 0, last[Rhythm.FORCE] });
					draws[0].run();
				}
			}
		);
		final AlertDialog[] window = new AlertDialog[1];
		if (there) u.button(
			Shared.Texts.FEEDBACK_DELETE,
			false,
			new Act() {
				void run() {
					window[0].dismiss();
					keep(id, null, Shared.Texts.FEEDBACK_DELETED);
				}
			}
		);
		window[0] = show(u, there ? r.name : Shared.Texts.FEEDBACK_NEW, true);
		// Set after, so that a refusal leaves the window open with what was made.
		window[0].getButton(DialogInterface.BUTTON_POSITIVE).setOnClickListener(
			new Act() {
				void run() {
					String said = name.getText().toString().replace('|', ' ').trim();
					Rhythm made = new Rhythm(said, strokes.toArray(new int[0][]));
					if (said.isEmpty()) name.setError(Shared.Texts.FEEDBACK_NAME);
					else if (made.lasts() > Rhythm.MOST_TOTAL) ui.say(
						Shared.Texts.FEEDBACK_TOO_LONG.replace("{seconds}", String.valueOf(Rhythm.MOST_TOTAL / 1000))
					);
					else {
						window[0].dismiss();
						keep(id, made, Shared.Texts.FEEDBACK_SAVED);
					}
				}
			}
		);
		name.setFilters(new android.text.InputFilter[] { new android.text.InputFilter.LengthFilter(Rhythm.MOST_NAME) });
	}

	/** Keeps a vibration, or lets it go when it is null, which can be taken back. */
	private void keep(String id, Rhythm r, String said) {
		final String before = ui.prefs.getString(Feel.PATTERNS, Shared.Defaults.VIBRATION_PATTERNS);
		Map<String, String> all = feel.own();
		if (r == null) all.remove(id);
		else all.put(id, r.write());
		ui.prefs.edit().putString(Feel.PATTERNS, Choices.write(all)).apply();
		undo.offer(
			said,
			new Act() {
				void run() {
					ui.prefs.edit().putString(Feel.PATTERNS, before).apply();
					again.run();
				}
			}
		);
		again.run();
	}

	/** The three numbers of each stroke, and what takes one away. */
	private void strokes(LinearLayout list, final List<int[]> strokes, final Drawing d, final Act draws) {
		list.removeAllViews();
		d.shows(strokes.toArray(new int[0][]));
		Ui u = new Ui(ui.a);
		u.begin(list);
		for (int i = 0; i < strokes.size(); i++) {
			final int[] s = strokes.get(i);
			String number = String.valueOf(i + 1);
			TextView t = u.text(Shared.Texts.FEEDBACK_STROKE.replace("{number}", number), 16, ui.ink, true);
			t.setPadding(0, ui.px(GAP), 0, 0);
			u.put(t);
			step(
				u,
				Shared.Texts.FEEDBACK_LENGTH,
				" ms",
				s,
				Rhythm.LENGTH,
				Rhythm.LEAST_LENGTH,
				Rhythm.MOST_LENGTH,
				strokes,
				d
			);
			if (i + 1 < strokes.size()) step(
				u,
				Shared.Texts.FEEDBACK_PAUSE,
				" ms",
				s,
				Rhythm.PAUSE,
				0,
				Rhythm.MOST_PAUSE,
				strokes,
				d
			);
			step(u, Shared.Texts.FEEDBACK_FORCE, " %", s, Rhythm.FORCE, Rhythm.LEAST_FORCE, 100, strokes, d);
			if (strokes.size() > 1) u.button(
				Shared.Texts.FEEDBACK_REMOVE.replace("{number}", number),
				false,
				new Act() {
					void run() {
						strokes.remove(s);
						strokes.get(strokes.size() - 1)[Rhythm.PAUSE] = 0;
						draws.run();
					}
				}
			);
		}
	}

	/** A number between two buttons, so that nothing has to be dragged; a long press goes ten times as far. */
	private void step(
		Ui u,
		String name,
		final String unit,
		final int[] stroke,
		final int field,
		final int least,
		final int most,
		final List<int[]> strokes,
		final Drawing d
	) {
		LinearLayout l = new LinearLayout(ui.a);
		l.setGravity(Gravity.CENTER_VERTICAL);
		final TextView v = ui.text(stroke[field] + unit, 15, ui.ink, true);
		v.setGravity(Gravity.CENTER);
		v.setMinWidth(ui.px((PAD * 3) / 4));
		v.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		final Ui.Number moved = new Ui.Number() {
			public void chosen(int value) {
				stroke[field] = Math.max(least, Math.min(most, value));
				v.setText(stroke[field] + unit);
				d.shows(strokes.toArray(new int[0][]));
			}
		};
		int[] signs = { -1, 1 };
		for (int i = 0; i < signs.length; i++) {
			final int by = signs[i] * Shared.Feedback.LIMITS_STEP;
			TextView b = small(
				ui,
				i == 0 ? "−" : "+",
				(i == 0 ? Shared.Texts.FEEDBACK_LESS : Shared.Texts.FEEDBACK_MORE).replace("{what}", name),
				new Act() {
					void run() {
						moved.chosen(stroke[field] + by);
					}
				}
			);
			b.setOnLongClickListener(
				new View.OnLongClickListener() {
					public boolean onLongClick(View x) {
						moved.chosen(stroke[field] + Shared.Feedback.LIMITS_LEAP * by);
						return true;
					}
				}
			);
			l.addView(b);
			if (i == 0) l.addView(v);
		}
		u.row(name, "", l);
	}

	/** Who is told of a rhythm tapped with the finger. */
	private abstract static class Taps {

		abstract void done(int[][] strokes);
	}

	/** The place where a rhythm is tapped; it is over once the finger rests. */
	private static final class Tapped extends TextView {

		private final List<Long> down = new ArrayList<Long>(),
			up = new ArrayList<Long>();
		private final Taps taps;
		/** A finger makes this click, and has told its moments already. */
		private boolean finger;
		private final Runnable over = new Runnable() {
			public void run() {
				long[] d = new long[up.size()],
					u = new long[up.size()];
				for (int i = 0; i < u.length; i++) {
					d[i] = down.get(i);
					u[i] = up.get(i);
				}
				down.clear();
				up.clear();
				taps.done(Rhythm.tapped(d, u, Shared.Feedback.LIMITS_FIRST[Rhythm.FORCE]));
			}
		};

		Tapped(Ui ui, Taps taps) {
			super(ui.a);
			this.taps = taps;
			setText(Shared.Texts.FEEDBACK_RECORD);
			setTextSize(16);
			setTextColor(ui.ink);
			setGravity(Gravity.CENTER);
			setMinHeight(ui.px(PAD));
			ui.press(this, ui.soft, ui.px(ROUND));
			setClickable(true);
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			int a = e.getActionMasked();
			if (a == MotionEvent.ACTION_DOWN) {
				removeCallbacks(over);
				// The window behind would scroll with a finger that slips.
				getParent().requestDisallowInterceptTouchEvent(true);
				down.add(e.getEventTime());
			} else if (a == MotionEvent.ACTION_UP) {
				up.add(e.getEventTime());
				postDelayed(over, OVER);
				finger = true;
				performClick();
				finger = false;
				// Its click is done: the view only has to look at rest again.
				e.setAction(MotionEvent.ACTION_CANCEL);
			} else if (a == MotionEvent.ACTION_CANCEL) {
				removeCallbacks(over);
				down.clear();
				up.clear();
			}
			return super.onTouchEvent(e);
		}

		/** With a screen reader no finger is seen: each click is a stroke of the usual length, at its own time. */
		@Override
		public boolean performClick() {
			if (!finger) {
				removeCallbacks(over);
				long now = SystemClock.uptimeMillis();
				down.add(now);
				up.add(now + Shared.Feedback.LIMITS_FIRST[Rhythm.LENGTH]);
				postDelayed(over, OVER);
			}
			return super.performClick();
		}
	}

	// ----- Files -----

	void share() {
		ui.link(
			Shared.Texts.FEEDBACK_EXPORT,
			Shared.Texts.FEEDBACK_EXPORT_HINT,
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(
						new Intent(Intent.ACTION_CREATE_DOCUMENT)
							.addCategory(Intent.CATEGORY_OPENABLE)
							.setType("application/json")
							.putExtra(Intent.EXTRA_TITLE, Shared.Texts.FEEDBACK_FILE),
						SAVE
					);
				}
			}
		);
		ui.link(
			Shared.Texts.FEEDBACK_OPEN_STYLE,
			"",
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(Reglages.document("*/*"), OPEN);
				}
			}
		);
	}

	/** The user's own sound, chosen among those of the phone. */
	void own() {
		ui.link(
			Sounds.exists(ui.a, Feel.OWN) ? Shared.Texts.FEEDBACK_CHANGE : Shared.Texts.FEEDBACK_CHOOSE,
			Shared.Texts.FEEDBACK_CHOOSE_HINT.replace(
				"{milliseconds}",
				String.valueOf(Shared.Feedback.LIMITS_SOUND_MS)
			).replace("{kilobytes}", String.valueOf(Shared.Feedback.LIMITS_SOUND_BYTES / 1024)),
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(Reglages.document("audio/*"), SOUND);
				}
			}
		);
	}

	/** Takes the file the user chose for one of these; whether it was for this page. */
	boolean chosen(int request, Uri u) throws IOException, JSONException {
		if (request == SAVE) {
			OutputStream o = ui.a.getContentResolver().openOutputStream(u);
			if (o == null) throw new IOException(Shared.Texts.FEEDBACK_WRONG_FILE);
			try {
				o.write(FeelStyle.write(ui.prefs).getBytes("UTF-8"));
			} finally {
				o.close();
			}
			ui.say(Shared.Texts.FEEDBACK_EXPORTED);
		} else if (request == OPEN || request == SOUND) {
			InputStream in = Reglages.open(ui.a, u);
			try {
				if (request == OPEN) become(FeelStyle.read(ui.prefs, in), Shared.Texts.FEEDBACK_IMPORTED);
				else {
					Sounds.own(ui.a, in);
					ui.prefs.edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, Feel.OWN).apply();
					again.run();
				}
			} finally {
				in.close();
			}
		} else return false;
		return true;
	}
}

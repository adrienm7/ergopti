package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Picture;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import ergopti.dictionary.KeyNeighbours;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Draws the keyboard and turns touches into keys. It never touches the text itself: Host does. */
final class KeyboardView extends View {

	/** Where a lone suggestion stands, and the corners of the suggestions: those of the keys, or their own. */
	static final String TIP_PLACE = "tipPlace",
		TIP_AS_KEYS = "tipAsKeys",
		TIP_ROUND = "tipRound";
	/** How a suggestion shows the key that writes it: a small key, a part of the suggestion, or its color alone. */
	static final String TIP_KEY = "tipKey";
	static final String[] TIP_PLACES = Shared.Choices.TIP_PLACE_ID,
		TIP_PLACE_NAMES = Shared.Choices.TIP_PLACE_NAME;

	/** What is drawn on the AltGr key: an icon by its name, else the text itself. */
	static final String[] THIRDS = {
			"signs",
			"signs_centered",
			"hash",
			"diamond",
			"braces",
			"icon",
			"layers",
			"option",
			"corner",
			"up",
			"{#}",
			"AltGr",
			"Alt",
			"Fn",
		},
		THIRD_NAMES = {
			"Dièse, plus et égal dessous",
			"Dièse, plus et égal, centrés ensemble",
			"Dièse",
			"Losange",
			"Accolades",
			"Trois couches",
			"Deux couches",
			"Option, comme chez Apple",
			"Une touche, son coin en bas à droite marqué",
			"Deux flèches",
			"{#}",
			"AltGr",
			"Alt",
			"Fn",
		};
	private static final String[] THIRD_ICONS = {
		Icons.SIGNS,
		Icons.SIGNS_CENTERED,
		Icons.HASH,
		Icons.DIAMOND,
		Icons.BRACES,
		Icons.LAYERS,
		Icons.TWO_LAYERS,
		Icons.OPTION,
		Icons.CORNER,
		Icons.TWO_UP,
	};

	/** The icon of the AltGr key, or null when a text is written on it. */
	private String thirdIcon() {
		int i = java.util.Arrays.asList(THIRDS).indexOf(third);
		return i >= 0 && i < THIRD_ICONS.length ? THIRD_ICONS[i] : null;
	}

	private String third = THIRDS[0];
	static final int HOLD_MS = Shared.Defaults.HOLD;

	interface Host {
		void value(String v);
		/** A finger wrote this, where it fell, in key widths. */
		void touched(String v, float x, float y);

		/** A sign was taken from the ones a long press offers. */
		default void picked(String v) {
			value(v);
		}

		/** A finger fell near the edge of Shift, Backspace, Enter or ★, in key widths: it may have been for the letter beside. */
		default void beside(int kind, float x, float y) {}

		void enter();
		void back();

		/** A finger is on the big keys, or the last one left them. */
		default void rests(boolean on) {}

		/** A finger lands on Backspace, before its first letter goes. */
		default void lands() {}

		/** It slid from there: so many words are gone since it landed. */
		default void slides(int words) {}

		void move(int by);
		void tab();
		void nextKeyboard();
		void hide();
		void word();
		void emojis();
		void list();
		void settings();
		void tool(int i);
		void voice();
		void speak();
		void clips();
		void paste(String text);
		void act(String action);

		/** A suggestion of the bar was taken. */
		default void takes(Tip t) {
			t.run();
		}

		/** Shift was tapped, or held: whether it changed the case of a text, instead of waiting for a letter. */
		default boolean cased(boolean held) {
			return false;
		}

		/** A finger drew this over the keys, in key widths. */
		default void drew(float[] x, float[] y, int n, Glide.Keys keys) {}

		/** Brings the keys back over a bar left alone. */
		default void raise() {}

		/** A key was tapped in the preview. */
		void edit(String code);

		/** A key of a layer sends keys, as a computer would. */
		default void chord(String keys) {}

		/** A key was touched that can do nothing here: a short line that says why. */
		default void refused(String why) {}
	}

	/** A keyboard of a page of the application: what the page does not take has no effect there. */
	interface Paged extends Host {
		@Override
		default void value(String v) {}

		@Override
		default void touched(String v, float x, float y) {}

		@Override
		default void enter() {}

		@Override
		default void back() {}

		@Override
		default void move(int by) {}

		@Override
		default void tab() {}

		@Override
		default void nextKeyboard() {}

		@Override
		default void hide() {}

		@Override
		default void word() {}

		@Override
		default void emojis() {}

		@Override
		default void list() {}

		@Override
		default void settings() {}

		@Override
		default void tool(int i) {}

		@Override
		default void voice() {}

		@Override
		default void speak() {}

		@Override
		default void clips() {}

		@Override
		default void paste(String text) {}

		@Override
		default void act(String action) {}

		@Override
		default void edit(String code) {}
	}

	/** The suggestion under a finger that may still become a long press. */
	private Tip pressed;
	private int presser;
	private final Runnable longer = new Runnable() {
		public void run() {
			Tip t = pressed;
			pressed = null;
			buzz(HapticFeedbackConstants.LONG_PRESS);
			t.held.run();
		}
	};

	/** Writes the suggestion that was pressed, unless its long press took it. */
	private void release(boolean write) {
		Tip t = pressed;
		pressed = null;
		hand.removeCallbacks(longer);
		if (write && t != null) host.takes(t);
	}

	/** The layer under the thumb, and the finger that keeps it open. */
	private final LayerTouch layer = new LayerTouch(
		new LayerTouch.Keys() {
			public HeldLayer navigation() {
				return Navigation.of(getContext(), layout.id);
			}

			public void layered() {
				KeyboardView.this.layered();
			}

			public void taps() {
				holder.done = false;
				fire(holder);
				invalidate();
			}

			public void types(int finger) {
				Finger f = fingers.get(finger);
				if (f == null) return;
				f.layered = f.done = false;
				f.key = find(f.sx, f.sy);
				if (f.key != null) fire(f);
			}

			public void plays(HeldLayer.Deed deed, boolean again) {
				String why = deed == null ? null : HeldLayer.why(deed);
				if (why != null) host.refused(HeldLayer.reason(why));
				else deeds.play(deed, again);
				invalidate();
			}

			public void presses(int finger) {
				Finger f = fingers.get(finger);
				Board.Key k = find(f.sx, f.sy);
				if (k != null) usual(k, f);
			}

			public void again(Runnable what) {
				KeyboardView.this.again(what);
			}
		},
		new Handler(Looper.getMainLooper())
	);
	private final Deeds deeds = new Deeds(
		new Deeds.Doer() {
			public void act(String action) {
				host.act(action);
			}

			public void chord(String keys) {
				host.chord(keys);
			}
		}
	);
	private Finger holder;

	private static final class Finger {

		/** Whether a layer took it: it writes nothing. */
		boolean layered;
		Board.Key key;
		float x, y;
		boolean done, moved, inside;
		/** Whether it came from ?123 to a sign; whether it selects while it slides on Space, and when it last stepped. */
		boolean signs, selects;
		long step;
		/** Whether the user had asked for the capitals when it landed on Shift, held as a layer. */
		boolean by;
		float sx, sy;
		long at0, end;
		int typed, swipe;
		/** Whether it may slide from Backspace, and how many words that removed. */
		boolean erases;
		int words;
		List<String> pick;
		int at;
		/** Its long press, or null: Android forgets nothing then. */
		Runnable hold;
		RectF pop;
		/** Where it went, in pixels, while a word may be drawn; null when none may. */
		float[] tx, ty;
		int tn;
		/** The same as a line to draw: a frame adds its end to it, where it used to make the whole of it again. */
		android.graphics.Path line;
		/** Whether it left its key: it draws a word. */
		boolean draws;
		/** What it does on a big key, null on another; and whether it lifted while one that landed before still writes. */
		Stroke stroke;
		boolean waits;
		/** Whether it draws a letter. */
		boolean inks;
		/** Around the circle of the loops, and the line since the last letter; null elsewhere. */
		Loop loop;
		android.graphics.Path round;

		void went(float px, float py) {
			if (tn == tx.length) {
				tx = java.util.Arrays.copyOf(tx, 2 * tn);
				ty = java.util.Arrays.copyOf(ty, 2 * tn);
			}
			tx[tn] = px;
			ty[tn++] = py;
			if (line == null) {
				line = new android.graphics.Path();
				line.moveTo(px, py);
			} else line.lineTo(px, py);
		}
	}

	/** Whether the user draws words and this field takes some: asked once for each field, so that a key costs nothing more. */
	boolean drawable;
	private static final int TRACE = Shared.Tuning.KEYBOARD_TRACE;
	/** How far from its beginning a trace draws a word, in keys: nearer, it is a tap that slipped. */
	private static final float LEFT = .8f;
	/** How wide the trace is drawn, in dp. */
	private static final float INK = Shared.Tuning.KEYBOARD_INK;
	private static final int SEEN = Shared.Tuning.KEYBOARD_SEEN;

	Host host;
	private final Handler hand = new Handler();
	private final float dp;
	private Layout layout;
	private Board board;
	/** Whether Space and an apostrophe leave the page of signs. */
	static final String LETTERS_BACK = "lettersBack";
	private boolean sym, compact;

	private boolean bubble, still;
	private float unit, rowH, side, shiftX;
	float bar;
	/** Where the bar and the keys begin: the bar is over the keys, or under them so that the letters come up to the thumbs. */
	float barTop, keysTop;
	/** Whether the bar and the row of digits are under the letters. */
	static final String BAR_BELOW = "barBelow",
		DIGITS_BELOW = "digitsBelow";
	/** How high the keys are beside the usual, for a floating keyboard. */
	private float tall = 1;
	/** Where the keyboard stands (Stand), and where the fingers touch its keys there; without its bar, for a picture. */
	private String place = Stand.FULL;
	/** Whether a stage told the place; a picture alone follows the settings. */
	private boolean placed;
	/** What the handles try, or null: shown, written nowhere. */
	private Sizing tried;
	/** How many columns share the width of a narrow screen while its halves are together. */
	private float columns;
	final Aims aims;
	boolean barless;
	/** Ctrl and Alt, while they wait for the next key. */
	final Modifiers mods = new Modifiers();
	int shift, alt;
	/** Whether CapsWord holds: Shift shows it, as it shows a locked Shift. */
	boolean capsWord;
	private long shiftAt, altAt;
	String dead;
	List<Tip> tips = new ArrayList<Tip>();
	/** The suggestions in the boxes of the bar: `tips` may have changed since. */
	private final List<Tip> drawn = new ArrayList<Tip>();
	boolean listening;
	private final List<RectF> tipBoxes = new ArrayList<RectF>(),
		toolBoxes = new ArrayList<RectF>();
	static final String[] TOOLS = {
			Icons.UNDO,
			Icons.ALL,
			Icons.COPY,
			Icons.PASTE,
			Icons.CLIPS,
			Icons.SPEAK,
			Icons.VOICE,
			Icons.HANDS,
			Icons.EMOJI,
			Icons.GIF,
			Icons.STAND,
			Icons.WORLD,
			Icons.HIDE,
			Icons.PASSWORDS,
		},
		TOOL_NAMES = {
			"Annuler",
			"Tout sélectionner",
			"Copier",
			"Coller",
			"Presse-papiers",
			"Lire à voix haute",
			"Dictée",
			Shared.Modes.TEXTS_HANDS,
			"Emojis",
			"GIF et mèmes",
			Shared.Modes.TEXTS_TITLE,
			"Changer de clavier",
			"Masquer le clavier",
			"Gestionnaire de mots de passe",
		};
	/** The button of the copied texts in the bar. */
	static final int CLIPS_TOOL = 4;
	/** The tools from left to right, and those the bar shows until the user chooses. */
	static final int EMOJI_TOOL = 8,
		GIF_TOOL = 9,
		STAND_TOOL = 10;
	/** The two signs of Android, when they are here instead of under the keys. */
	static final int KEYBOARDS_TOOL = 11,
		HIDE_TOOL = 12,
		PASSWORDS_TOOL = 13;
	boolean signs;
	/** Whether the field is for a password: no letter shows over the finger, for whoever looks at the screen. */
	boolean discreet;
	/** Whether nothing moves by itself: the star keeps still. */
	boolean calm;
	/** Whether a finger carries the whole keyboard: it is then one picture, that nothing may draw again. */
	boolean carried;

	/** The height of the rows of keys, which a resized keyboard changes; the bar keeps its own. */
	float rows() {
		return board == null ? 0 : board.height() * rowH;
	}

	/** The bar without the keys, for who types on a physical keyboard; and the button that brings the keys back. */
	boolean alone;
	private final RectF keysBox = new RectF();
	/** What to press with the number of a suggestion to choose it, or empty while the numbers are not shown. */
	private String chord = "";
	/** The chord of the function keys, which count to 10. */
	static final String FUNCTION = "F";
	/** The side of the small key that holds this number, in dp. */
	private static final int NUMBER = 18;
	/** The digits of a keyboard. */
	static final int NUMBERS = 10;
	/** The buttons of the bar share its width, each wide enough for a finger; fewer of them when it is too narrow. */
	private static final int TOOL_LEAST = Shared.Tuning.KEYBOARD_TOOL_LEAST;
	/** The picture of a suggestion, a captured screen most often, for its height. */
	private static final float PICTURE_WIDE = Shared.Tuning.KEYBOARD_PICTURE_WIDE;
	/** The names of their settings, made once: the bar asks for all of them at each drawing. */
	private static final String[] TOOL_SETTINGS = new String[TOOLS.length];

	static {
		for (int i = 0; i < TOOL_SETTINGS.length; i++) TOOL_SETTINGS[i] = "tool" + i;
	}

	static final List<Integer> TOOLS_ON = java.util.Arrays.asList(
		4,
		6,
		7,
		EMOJI_TOOL,
		GIF_TOOL,
		STAND_TOOL,
		KEYBOARDS_TOOL,
		HIDE_TOOL
	);
	/** The tool a narrow screen only needs to join its halves again. */
	private static final int HANDS_TOOL = 7;
	private final List<Integer> tools = new ArrayList<Integer>(),
		buttons = new ArrayList<Integer>();
	private final RectF nameBox = new RectF(),
		gearBox = new RectF(),
		worldBox = new RectF(),
		hideBox = new RectF(),
		quietBox = new RectF();
	/** What Enter does in this field. */
	private Enter enter = Enter.LINE;

	void enters(Enter how) {
		if (how.icon.equals(enter.icon) && how.lineHeld == enter.lineHeld) return;
		enter = how;
		invalidate();
	}

	/** Whether the text is left as it is typed, until the keyboard closes; and whether the bar has the button for it. */
	boolean quiet;
	static final String QUIET = "quiet";
	/** The button that hides the keyboard is the one of every day: at the corner, wider, with the color of a command. */
	private static final int HIDE_WIDTH = Shared.Tuning.KEYBOARD_HIDE_WIDTH,
		/** The other buttons at the ends of the bar: as wide as a key, but for a finger at least, and never as wide as it. */
		END_WIDTH = 38,
		END_WIDEST = 46,
		/** Below Enter or above the digits, a finger this close to the keys meant one of them. */
		HIDE_GUARD = 8;
	/** What the buttons at the ends leave to the rest of the bar. */
	private float restFrom, restTo;
	/** Fingers that landed together: a gesture, or fast typing once they lift one after the other. */
	private final List<Finger> group = new ArrayList<Finger>();
	private static final int TOGETHER_MS = Shared.Tuning.KEYBOARD_TOGETHER_MS,
		TAP_MS = 260,
		LIFT_MS = 80,
		SWIPE_DP = 26;
	private final Map<Integer, Finger> fingers = new HashMap<Integer, Finger>();
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
	Palette colors;
	private Runnable repeat;
	/** How the keys are drawn. */
	static final String[] LOOKS = Shared.Choices.LOOK_ID,
		LOOK_NAMES = Shared.Choices.LOOK_NAME;
	static final String[] FONTS = Shared.Choices.FONT_ID,
		FONT_NAMES = Shared.Choices.FONT_NAME;
	private String keyShape = KeyShape.SHAPES[0];
	private final Motion motion = new Motion();
	private String look,
		style = Dress.STYLES[0],
		wordSign = WORD_SIGNS[0];
	/** How the keys that remove a word differ from those that remove a letter. */
	static final String[] WORD_SIGNS = { "letters", "under", "double", "edge" },
		WORD_SIGN_NAMES = { "Lettres dans le symbole", "« mot » sous le symbole", "Deux symboles", "Flèche jusqu’au bord" };
	private Typeface face, bold;
	private boolean capitals, bumps, named, geared;
	private float round, space, lines, scale, below;
	/** What the corners of a letter key recall: the Shift sign of a punctuation, AltGr, and Shift with AltGr. */
	static final String CORNER_SHIFT = "cornerShift",
		CORNER_ALT = "cornerAlt",
		CORNER_BOTH = "cornerBoth";
	private boolean cornerShift, cornerAlt, cornerBoth;
	/** Whether the digits, then the signs, stand over the letters. */
	private java.util.Map<String, String> over = java.util.Collections.emptyMap();
	private int solid;

	KeyboardView(Context c, Host h) {
		super(c);
		host = h;
		aims = new Aims(c);
		feel = new Feel(this);
		walk = new Walk(c);
		dp = getResources().getDisplayMetrics().density;
		setClickable(true);
		setHapticFeedbackEnabled(true);
		setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
	}

	// ----- For a screen reader -----

	private final Spoken spoken = new Spoken(
		this,
		new Spoken.Parts() {
			public List<Spoken.Part> parts() {
				return KeyboardView.this.parts();
			}
		}
	);

	@Override
	public android.view.accessibility.AccessibilityNodeProvider getAccessibilityNodeProvider() {
		return spoken;
	}

	@Override
	public boolean dispatchHoverEvent(MotionEvent e) {
		spoken.hover((int) e.getX(), (int) e.getY(), e.getActionMasked() == MotionEvent.ACTION_HOVER_EXIT);
		return true;
	}

	/** The keys, then the bar: suggestions that come and go leave each key its number, by which a screen reader holds it. */
	private List<Spoken.Part> parts() {
		List<Spoken.Part> all = new ArrayList<Spoken.Part>(),
			l = new ArrayList<Spoken.Part>();
		if (board == null) return all;
		RectF r = new RectF();
		if (alone) l.add(
			part(
				KEYS_BACK,
				keysBox,
				new Runnable() {
					public void run() {
						host.raise();
					}
				}
			)
		);
		else if (chosen() != null) return choices();
		else for (final Board.Key k : board.keys) {
			box(k, r);
			Spoken.Part key;
			all.add(
				(key = part(
					said(k),
					r,
					new Runnable() {
						public void run() {
							if (still) {
								if (k.kind == Board.CHAR) host.edit(k.code);
								return;
							}
							press(k);
						}
					}
				))
			);
			if (!still) more(k, key);
			if (big() != null && k.kind == Board.CHAR) sides(all, k, r);
		}
		if (!nameBox.isEmpty()) l.add(
			part(
				"Disposition : " + layout.name,
				nameBox,
				new Runnable() {
					public void run() {
						host.list();
					}
				}
			)
		);
		for (int i = 0; i < tipBoxes.size(); i++) {
			final Tip t = drawn.get(i);
			l.add(
				part(
					spoken(t) + (chord.isEmpty() || i >= NUMBERS ? "" : ", " + chord + digit(i)),
					tipBoxes.get(i),
					new Runnable() {
						public void run() {
							host.takes(t);
						}
					}
				)
			);
		}
		for (int i = 0; i < toolBoxes.size(); i++) {
			final int t = tools.get(i);
			l.add(
				part(
					TOOL_NAMES[t],
					toolBoxes.get(i),
					new Runnable() {
						public void run() {
							host.tool(t);
						}
					}
				)
			);
		}
		if (!moreBox.isEmpty()) l.add(
			part(
				shownTools ? "Propositions" : "Boutons de la barre",
				moreBox,
				new Runnable() {
					public void run() {
						shownTools = !shownTools;
						invalidate();
					}
				}
			)
		);
		if (!gifBox.isEmpty()) l.add(
			part(
				TOOL_NAMES[GIF_TOOL],
				gifBox,
				new Runnable() {
					public void run() {
						host.tool(GIF_TOOL);
					}
				}
			)
		);
		if (!emojiBox.isEmpty()) l.add(
			part(
				TOOL_NAMES[EMOJI_TOOL],
				emojiBox,
				new Runnable() {
					public void run() {
						host.tool(EMOJI_TOOL);
					}
				}
			)
		);
		if (!worldBox.isEmpty()) l.add(tool(KEYBOARDS_TOOL, worldBox));
		if (!gearBox.isEmpty()) l.add(
			part(
				"Réglages du clavier",
				gearBox,
				new Runnable() {
					public void run() {
						host.settings();
					}
				}
			)
		);
		if (!quietBox.isEmpty()) l.add(
			part(
				"Laisser mon texte tranquille, " + (quiet ? "activé" : "désactivé"),
				quietBox,
				new Runnable() {
					public void run() {
						host.act(QUIET);
					}
				}
			)
		);
		if (!speedBox.isEmpty()) l.add(part(speed + Shared.Statistics.FIGURES_UNIT[SPEED_FIGURE], speedBox, null));
		if (!hideBox.isEmpty()) l.add(tool(HIDE_TOOL, hideBox));
		all.addAll(l);
		return all;
	}

	/** The number of the finger that a screen reader holds on a key, for its accents. */
	private static final int READER = -2;

	/** What that finger holds open, or null. */
	private Finger chosen() {
		return fingers.get(READER);
	}

	/** What a long press on a key gives, for who cannot slide to it. */
	private void more(final Board.Key k, Spoken.Part key) {
		if (k.kind == Board.BACK) key.does.add(
			new Spoken.Part(
				Shared.Texts.KEYBOARD_DELETE_WORD,
				key.place,
				new Runnable() {
					public void run() {
						again(Board.WORD);
					}
				}
			)
		);
		if (k.kind == Board.ENTER && enter.lineHeld) key.does.add(
			new Spoken.Part(
				"Aller à la ligne",
				key.place,
				new Runnable() {
					public void run() {
						host.act("newline");
					}
				}
			)
		);
		if (k.kind == Board.SHIFT) key.hold = new Runnable() {
			public void run() {
				host.cased(true);
			}
		};
		if (k.kind != Board.CHAR && k.kind != Board.TEXT) return;
		Set<String> all = held(k);
		if (all.size() < 2) return;
		String tapped = value(k, level());
		// Dead keys wait for a letter, and are not told.
		for (final String v : all)
			if (!Layout.isDead(v) && !v.equals(tapped)) key.more.add(
				new Spoken.Part(
					hidden() ? HIDDEN : v,
					key.place,
					new Runnable() {
						public void run() {
							gives(k, v);
						}
					}
				)
			);
		key.hold = new Runnable() {
			public void run() {
				Finger f = new Finger();
				f.key = k;
				hold(f);
				if (f.pick == null) return;
				fingers.put(READER, f);
				announceForAccessibility(f.pick.size() + " choix");
				invalidate();
			}
		};
	}

	/** The signs that a long press opened, alone until one is taken; the key itself closes them. */
	private List<Spoken.Part> choices() {
		final Finger f = chosen();
		List<Spoken.Part> l = new ArrayList<Spoken.Part>();
		float cell = f.pop.width() / f.pick.size();
		for (int i = 0; i < f.pick.size(); i++) {
			final int at = i;
			RectF r = new RectF(f.pop.left + i * cell, f.pop.top, f.pop.left + (i + 1) * cell, f.pop.bottom);
			l.add(
				part(
					hidden() ? HIDDEN : named(f.pick.get(i)),
					r,
					new Runnable() {
						public void run() {
							fingers.remove(READER);
							gives(f.key, f.pick.get(at));
							invalidate();
						}
					}
				)
			);
		}
		RectF r = new RectF();
		box(f.key, r);
		l.add(
			part(
				"Fermer",
				r,
				new Runnable() {
					public void run() {
						fingers.remove(READER);
						invalidate();
					}
				}
			)
		);
		return l;
	}

	private static final String HIDDEN = "Touche masquée";
	/** Whether a password would be told to the whole room: asked again for each field. */
	private Boolean loud;

	private boolean hidden() {
		if (!discreet) return false;
		if (loud == null) loud = !Spoken.alone(getContext());
		return loud;
	}

	/** The keyboard shows for a field: whether it hides what is typed. */
	void discreet(boolean yes) {
		discreet = yes;
		loud = null;
	}

	/** What a screen reader hears of the keyboard as a whole. */
	private void told() {
		// Asked once and first: at each redraw, nothing is named when nobody listens.
		if (spoken.told()) spoken.state(
			layout.name,
			layer.isNavigating() ? layerName() : padded() ? "Chiffres" : sym ? "Signes" : "Lettres",
			// The capital of a sentence is in the name of each key: told at each period, it would cover the text.
			shift == 2 ? "Majuscules bloquées" : held() ? "Majuscule" : "Minuscules",
			hidden() ? "Mot de passe : sans casque, les touches restent masquées" : ""
		);
	}

	private Spoken.Part tool(final int t, RectF box) {
		return part(
			TOOL_NAMES[t],
			box,
			new Runnable() {
				public void run() {
					host.tool(t);
				}
			}
		);
	}

	/** The letters around a big key, each where it is drawn: a finger that explores finds them there, and slides to none. */
	private void sides(List<Spoken.Part> all, Board.Key k, RectF r) {
		Big big = big();
		final int lv = level();
		for (int i = 0; i < Big.SIDES.length; i++) {
			final String v = layout.at(big.side(k, i), lv == 3 ? 2 : lv);
			if (v == null) continue;
			big.spot(k, i, r, unit, rowH, spot);
			float w = r.width() / 6,
				h = r.height() / 6;
			all.add(
				part(
					hidden() ? HIDDEN : named(v),
					new RectF(spot[0] - w, spot[1] - h, spot[0] + w, spot[1] + h),
					new Runnable() {
						public void run() {
							if (!still) host.value(v);
						}
					}
				)
			);
		}
	}

	private static final String KEYS_BACK = "Afficher les touches";

	/** Leaves the bar alone, its suggestions numbered for this chord; or shows the keys, for null. */
	void alone(String chord) {
		boolean yes = chord != null;
		String now = yes ? chord : "";
		if (yes == alone && now.equals(this.chord)) return;
		alone = yes;
		this.chord = now;
		stop();
		rebuild();
		requestLayout();
	}

	/** The suggestion that wears this number, from 0; null when none is in sight. */
	Tip numbered(int i) {
		// The bar may not be drawn yet with the last suggestions.
		List<Tip> l = barTips == tips ? drawn : tips;
		return shownTools || i >= l.size() ? null : l.get(i);
	}

	private static Spoken.Part part(String name, RectF r, Runnable press) {
		android.graphics.Rect p = new android.graphics.Rect();
		r.roundOut(p);
		return new Spoken.Part(name, p, press);
	}

	private String said(Board.Key k) {
		if (layer.isNavigating() && layer.covers(k)) return Navigation.said(getContext(), layer.deed(k));
		String on =
			(k.kind == Board.SHIFT ? shift : k.kind == Board.ALT ? alt : 0) == 0
				? ""
				: (k.kind == Board.SHIFT ? shift : alt) == 2
					? ", bloquée"
					: ", active";
		if (k.kind == Board.TEXT && k.label != null) return k.label.isEmpty() ? k.code : k.label;
		String other = instead(k);
		if (other != null) return Gestes.name(getContext(), other);
		if (k.kind == Board.ENTER) return enter.name;
		if (k.kind != Board.CHAR && k.kind != Board.TEXT) return Bottom.named(k.kind) + (mods.on(k.kind) ? ", active" : on);
		return hidden() ? HIDDEN : named(value(k, level()));
	}

	/** What a screen reader says of what a key writes. */
	private String named(String v) {
		if (Way.is(v)) return Chords.ID.equals(layout.big.way) ? Chords.named(v.charAt(1)) : Way.said(v);
		String s = layout.show(v);
		return s.isEmpty()
			? "Touche vide"
			: (Layout.isDead(v) ? "Touche morte " : "") +
					(Layout.letter(v) && s.equals(Hotstrings.upper(s)) && !s.equals(Hotstrings.lower(s)) ? s + " majuscule" : s);
	}

	/** Presses a key without a finger on it. */
	private void press(Board.Key k) {
		if (layer.isNavigating() && layer.covers(k)) {
			layer.plays(k);
			return;
		}
		String other = instead(k);
		if (other != null) layered(other);
		else if (repeats(k.kind)) again(k.kind);
		else {
			Finger f = new Finger();
			f.key = k;
			fire(f);
		}
		invalidate();
	}

	private SharedPreferences prefs() {
		return Store.prefs(getContext());
	}

	void setLayout(Layout l) {
		// A finger still down is on a key that is no more: a big one reads its stroke from a board that left.
		stop();
		layout = l;
		stale = true;
		sym = false;
		dead = null;
		shift = alt = 0;
		build(getWidth());
		requestLayout();
		invalidate();
	}

	/** The keyboard stands there, its keys this high beside the usual; told before each measure. */
	void stand(String place, float tall) {
		if (placed && tall == this.tall && place.equals(this.place)) return;
		placed = true;
		this.place = place;
		this.tall = tall;
		stale = true;
		requestLayout();
	}

	/** Shows sizes without keeping them; null shows those of the settings again. */
	void tries(Sizing sizes) {
		tried = sizes;
		stale = true;
		requestLayout();
	}

	/** The settings as this screen sees them, and which of them the keys have. */
	SharedPreferences seen() {
		return Lying.of(prefs(), Lying.lies(getContext()), Lying.unfolded(getContext()));
	}

	Mode mode() {
		return shown == null ? Mode.now(prefs(), Posture.of(getContext(), getWidth() / dp)) : shown;
	}

	/** Where the keys are, their bar and margins aside. */
	RectF area() {
		return new RectF(side, keysTop, side + board.width * unit, keysTop + rows());
	}

	/** Whether two halves fit in this width, in pixels, with keys a finger hits; a wide screen always has the room. */
	boolean parts(float width) {
		if (width / dp >= Store.WIDE) return true;
		SharedPreferences s = seen();
		float all = width - 2 * margin(s, Mode.NARROW.side(s));
		return (
			Modes.gap((all * Sizing.of(s, Mode.NARROW).width) / 100 / dp, columns, s.getInt("gap" + Mode.NARROW.key, 0)) > 0
		);
	}

	/** How many columns share the width of a narrow screen while its halves are together. */
	float columns() {
		return columns;
	}

	/** How many rows of keys share the height. */
	float lines() {
		return board.height();
	}

	/** Whether the keys are narrower than a finger hits well. */
	boolean small() {
		return Modes.small((board.width * unit) / dp, board.width);
	}

	/** Half the space between two keys already lies around each of them. */
	private float margin(SharedPreferences s, int side) {
		return Math.max(0, side - s.getInt("space", Shared.Defaults.SPACE) / 2f) * dp;
	}

	/** The highest key this screen has room for, in dp. */
	int tallest() {
		return (int) (most() / (board.height() * dp * tall));
	}

	/** What the rows of keys may take of the screen. */
	private float most() {
		return Math.max(getResources().getDisplayMetrics().heightPixels * .55f, 260 * dp) - bar;
	}

	/** Makes the keys again: a setting they are drawn from changed. */
	void rebuild() {
		stale = true;
		// A picture that is put away still tells the settings what its keys have room for.
		build(still && getWidth() == 0 ? getResources().getDisplayMetrics().widthPixels : getWidth());
	}

	int level() {
		return (shift > 0 ? 1 : 0) + (alt > 0 ? 2 : 0);
	}

	/** The board of big keys in sight, or null. */
	private Big big() {
		return layout == null || sym || padded() ? null : layout.big;
	}

	/** What a finger writes if it lifts now. */
	private String value(Finger f, int level) {
		return f.stroke == null ? value(f.key, level) : big().value(layout, f.key, f.stroke, level);
	}

	/** Shows the buttons of the bar over the suggestions, until the next key. */
	private boolean shownTools;
	/** The ends of the bar, and the width of the keys below them. */
	private float barFrom, barTo, barKey;
	/** The button of the emojis, at the right end of the bar while it offers words; and whether words fill the bar. */
	private final RectF emojiBox = new RectF(),
		gifBox = new RectF();
	static final String EMOJI_STAYS = "emojiStays",
		MORE_STAYS = "barMore",
		FILLS = "tipsFill",
		TIP_GAP_AS_KEYS = "tipGapAsKeys",
		TIP_GAP = "tipGap";
	/** About the narrowest suggestion and what parts it from the next one, in dp. */
	private static final int TIP_NARROW = Shared.Tuning.KEYBOARD_TIP_NARROW;

	/** How many suggestions the bar may show at most: no more words are worth looking for. */
	int holds() {
		return (int) (getWidth() / (TIP_NARROW * dp));
	}

	/** Whether a word is being written: the bar is then for words alone, and a swipe over it brings its buttons. */
	boolean writing;
	private final RectF moreBox = new RectF();

	void used() {
		shownTools = false;
		boolean s = false,
			a = false;
		for (Finger f : fingers.values())
			if (f.inside) {
				f.typed++;
				s |= f.key.kind == Board.SHIFT;
				a |= f.key.kind == Board.ALT;
			}
		if (shift == 1 && !s) shift = 0;
		byHand &= shift > 0;
		if (alt == 1 && !a) alt = 0;
	}

	/** Whether the user asked for the capitals, rather than the start of a sentence. */
	boolean byHand;

	boolean held() {
		return byHand && shift == 1;
	}

	/** What a key does instead of its usual work on the current layer, or null. */
	private String instead(Board.Key k) {
		if (still || dead != null || (shift == 0 && alt == 0)) return null;
		String id = Bottom.id(k.kind);
		if (id == null) return null;
		String a = Gestes.NONE;
		if (alt > 0) a = Layers.action(prefs(), Layers.ALT, id);
		else if (held() || (shift == 2 && prefs().getBoolean(Layers.LOCKED, false))) a = Layers.action(
			prefs(),
			Layers.SHIFT,
			id
		);
		return a.equals(Gestes.NONE) ? null : a;
	}

	/** Does an action of the layer, which stays open until something is written. */
	private void layered(String action) {
		int s = shift,
			a = alt;
		boolean by = byHand;
		for (Finger f : fingers.values()) if (f.inside) f.typed++;
		if (Layers.ends(action)) {
			used();
			host.act(action);
		} else {
			host.act(action);
			shift = s;
			alt = a;
			byHand = by;
		}
		invalidate();
	}

	/** Whether a finger is keeping a layer open. */
	boolean kept() {
		for (Finger f : fingers.values()) if (f.inside) return true;
		return false;
	}

	/** What the field takes when it is digits, whether the user asked for the letters all the same, and the digits' places. */
	private Pad.Kind pad;
	private boolean lettered;
	private List<Integer> order;
	private String padShape = "";

	/** Whether the digits of such a field are shown; the handles size the letters. */
	boolean padded() {
		return pad != null && !lettered && tried == null;
	}

	/** Shows the digits for such a field, or the letters for null. */
	void pad(Pad.Kind kind) {
		boolean padded = padded();
		pad = kind != null && prefs().getBoolean(Pad.ON, Shared.Defaults.PAD) ? kind : null;
		lettered = false;
		order = pad == null ? null : Pad.order(prefs(), pad);
		stale |= pad != null || padded;
	}

	/** What the field asks for beside Space, or null. */
	private FieldKeys.Kind field;

	void field(FieldKeys.Kind kind) {
		stale |= kind != field;
		field = kind;
	}

	/** Goes from the digits to the letters and back. */
	void padOrLetters() {
		lettered = !lettered;
		sym = false;
		alt = 0;
		stale = true;
		build(getWidth());
		requestLayout();
		invalidate();
	}

	/** From the letters to the signs, or back. */
	private void turn() {
		sym = !sym;
		stale = true;
		alt = 0;
		build(getWidth());
		requestLayout();
	}

	/** After what ends a visit to the signs, the letters come back by themselves. */
	private void letters() {
		if (sym && prefs().getBoolean(LETTERS_BACK, Shared.Defaults.LETTERS_BACK)) turn();
	}

	/** Another field starts with its letters. */
	void fresh() {
		if (sym) turn();
	}

	/** Whether the digits wait behind the letters. */
	boolean padWaits() {
		return pad != null && lettered;
	}

	/** What a preview shows; null on the real keyboard, whose screen decides. */
	private Mode shown;
	private boolean wide;

	/** The keys that write one character, in key widths, for what is measured from them. */
	List<KeyNeighbours.Key> neighbours() {
		float h = rowH / unit;
		if (near != null && nearBoard == board && nearAims == aims.turn()) return near;
		List<KeyNeighbours.Key> r = new ArrayList<KeyNeighbours.Key>();
		if (board == null) return r;
		near = r;
		nearBoard = board;
		nearAims = aims.turn();
		if (big() != null) return (near = big().neighbours(layout, board));
		for (Board.Key k : board.keys) {
			String v =
				k.kind == Board.CHAR
					? layout.at(k.code, 0)
					: k.kind == Board.SPACE
						? " "
						: k.kind == Board.TEXT && k.label == null
							? k.code
							: k.kind == Board.STAR
								? Hotstrings.MAGIC
								: k.kind == Board.ENTER
									? Predictor.BREAK
									: null;
			float[] m = aims.shift(k);
			if (v == null || v.length() != 1) continue;
			// « ; » after its space, on the key of « , ».
			String shifted = k.kind == Board.CHAR ? layout.at(k.code, 1) : null,
				sign = shifted == null || shifted.isEmpty() ? "" : shifted.substring(shifted.length() - 1);
			r.add(
				new KeyNeighbours.Key(v, k.x, k.y * h, k.w, k.h * h)
					.typing(Layout.isDead(shifted) || Layout.letter(sign) ? "" : sign)
					.aimed(m[0], m[1] * h)
			);
		}
		return r;
	}

	/** The answer above, and what it was made from: each display asks, and nearly none changes it. */
	private List<KeyNeighbours.Key> near;
	private Board nearBoard;
	private int nearAims;

	/** A key of the letters is never made narrower than this, in dp, by the margins of the middle. */
	private static final int KEY_LEAST = Shared.Tuning.KEYBOARD_KEY_LEAST;
	/** The height of a usual key, in dp, which the setting « height » changes; that of a big key follows it. */
	private static final float HEIGHT = Shared.Tuning.KEYBOARD_HEIGHT;

	/** The keys, their halves this far apart in key widths: on a whole keyboard, and on one of columns. */
	private Board board(
		SharedPreferences s,
		Mode mode,
		String shape,
		boolean digits,
		String row,
		String last,
		float whole,
		float columns
	) {
		return padded()
			? Pad.board(s, pad, order)
			: sym
				? Board.signs()
				: compact
					? Board.compact(
							layout,
							columns,
							digits,
							row,
							last,
							mode.middle(s),
							mode.edge(s),
							mode.zero(s),
							mode.beyond(s)
						)
					: shape.equals("iso") || shape.equals("ansi")
						? Board.iso(layout, whole, digits, row, shape.equals("ansi"), last.equals("hide"))
						: Board.columns(layout, Store.board(getContext(), shape), columns, digits, row, last.equals("hide"));
	}

	/** The side the keys are pushed to, as the setting « hand » counts it; 0 is the middle. */
	private static final int LEFT_HAND = 1,
		RIGHT_HAND = 2;

	/** Whether something the keys are made from changed since they were, their width aside. */
	private boolean stale = true;
	private int builtFor;
	/** Whether the screen was on its side then. */
	private boolean lying, unfolded;

	private void build(int w) {
		// Each display measures and lays out several times; a preview follows the settings, which change under it.
		boolean lies = Lying.lies(getContext());
		boolean open = Lying.unfolded(getContext());
		if (!stale && !still && w == builtFor && lies == lying && open == unfolded) return;
		lying = lies;
		unfolded = open;
		stale = false;
		builtFor = w;
		forgetDrawings();
		SharedPreferences s = Lying.of(prefs(), lies, open);
		if (!still) feel.ready();
		colors(s);
		if (layout == null || w == 0) return;
		wide = w / dp >= Store.WIDE;
		Mode mode = shown == null ? Mode.now(s, Posture.of(getContext(), w / dp)) : shown;
		String e = mode.key,
			shape = mode.shape(s);
		compact = shape.equals("compact");
		bubble = s.getBoolean("bubble", Shared.Defaults.BUBBLE);
		boolean digits = mode.digits(s);
		String last = mode.last(s);
		Sizing sizes = tried == null ? Sizing.of(s, mode) : tried;
		side = margin(s, sizes.side);
		float size = sizes.width / 100f;
		int hand = sizes.hand;
		boolean padded = padded();
		if (padded) {
			size = wide ? s.getInt(Pad.WIDTH, Shared.Defaults.PAD_WIDTH) / 100f : 1;
			hand = java.util.Arrays.asList(Pad.PLACES).indexOf(s.getString(Pad.PLACE, Shared.Defaults.PAD_PLACE));
		}
		String center = sym || padded ? "" : mode.center(s);
		String row =
			(s.getBoolean("even" + e, true) ? Bottom.EVEN : "") +
			(Center.hasBack(center) ? Bottom.BETWEEN : "") +
			mode.row(s);
		third = s.getString("third", THIRDS[0]);
		float all = w - 2 * side,
			used = all * size,
			between = Center.width(center);
		Big big = big();
		scanning(big != null && Scan.ID.equals(big.way) && !still);
		if (big != null) {
			// The keys stop growing on a wide screen, where they stay on the side of the hand that types.
			boolean left = hand == LEFT_HAND || place.equals(Stand.LEFT);
			float column = big.column(used, dp);
			board = big.board(big.halves() ? used / column - big.columns() : 0, left);
			used = column * board.width;
			hand = left ? LEFT_HAND : RIGHT_HAND;
			big.turns.of(prefs(), big.isMirrored());
		} else if (between == 0 && mode == Mode.NARROW) {
			board = board(s, mode, shape, digits, row, last, 0, 0);
			if (!sym && !padded) columns = board.width;
			boolean thumbs = placed ? place.equals(Stand.THUMBS) : Modes.of(prefs(), Posture.UPRIGHT).equals(Modes.THUMBS);
			float gap = thumbs ? Modes.gap(used / dp, board.width, s.getInt("gap" + e, 0)) : 0;
			if (gap > 0) board = board(s, mode, shape, digits, row, last, gap, gap);
		} else if (between == 0) {
			float cut = mode == Mode.WHOLE ? 0 : s.getInt("gap" + e, mode.gap) / 100f,
				gap = cut / (1 - cut);
			board = board(s, mode, shape, digits, row, last, 15 * gap, 12 * gap);
		} else {
			// The margins of the keys in the middle are a length, whatever the width of the screen: the first board tells how
			// many keys share the rest. On a narrower screen they give way before the keys get too small.
			board = board(s, mode, shape, digits, row, last, between, between);
			float apart = Math.max(0, mode.apart(s) - s.getInt("space", Shared.Defaults.SPACE)) * dp;
			apart = Math.min(apart, Math.max(0, (used - board.width * KEY_LEAST * dp) / 2));
			float units = (apart * board.width) / (used - 2 * apart);
			if (units > 0) board = board(s, mode, shape, digits, row, last, between + 2 * units, between + 2 * units);
			Center.draw(board, center, units);
		}
		if (!padded && big == null) {
			board.free(s.getInt(BACK_GAP, Shared.Defaults.BACK_GAP) / 100f);
			Modifiers.row(board, s, mode);
			if (!sym && s.getBoolean(FieldKeys.ON, Shared.Defaults.FIELD_KEYS)) FieldKeys.fit(board, field);
			if (s.getBoolean(DIGITS_BELOW, Shared.Defaults.DIGITS_BELOW)) board.sinkDigits();
		}
		// Keys narrowed and pushed to one side are for one thumb, and those of a screen on its side are of other sizes.
		aims.at(
			layout.id + "/" + mode.key + "/" + place + (size < 1 && hand > 0 && !padded ? "-" + hand : "") + Lying.end(s)
		);
		shiftX = hand == LEFT_HAND ? 0 : hand == RIGHT_HAND ? all - used : (all - used) / 2;
		side += shiftX;
		unit = used / board.width;
		bar =
			!barless && s.getBoolean("bar", Shared.Defaults.BAR) ? s.getInt("barHeight", Shared.Defaults.BAR_HEIGHT) * dp : 0;
		below = sizes.below * dp;
		named = s.getBoolean("barName", Shared.Defaults.BAR_NAME);
		geared = s.getBoolean("barGear", Shared.Defaults.BAR_GEAR);
		look = s.getString("look", Shared.Defaults.LOOK);
		style = s.getString("style", Dress.STYLES[0]);
		keyShape = s.getString(KeyShape.SHAPE, Shared.Defaults.KEY_SHAPE);
		motion.follow(s.getString(Motion.MOTION, Shared.Defaults.KEY_MOTION));
		wordSign = s.getString("wordSign", WORD_SIGNS[0]);
		capitals = s.getBoolean("capitals", Shared.Defaults.CAPITALS);
		bumps = s.getBoolean("bumps", Shared.Defaults.BUMPS);
		String font = s.getString("font", Shared.Defaults.FONT);
		face = Typeface.create(font, s.getBoolean("heavy", Shared.Defaults.HEAVY) ? Typeface.BOLD : Typeface.NORMAL);
		bold = Typeface.create(font, Typeface.BOLD);
		tipTall = 0;
		EmojiStyle.open(getContext());
		rowH = Math.min(
			(padded ? s.getInt(Pad.HEIGHT, Shared.Defaults.PAD_HEIGHT) : sizes.height) *
				(big == null ? 1 : big.row / HEIGHT) *
				dp *
				tall,
			most() / board.height()
		);
		boolean under = bar > 0 && !alone && s.getBoolean(BAR_BELOW, Shared.Defaults.BAR_BELOW);
		keysTop = under ? 3 * dp : bar;
		barTop = under ? keysTop + board.height() * rowH : 0;
		round = s.getInt("round", Shared.Defaults.ROUND) * dp;
		space = (s.getInt("space", Shared.Defaults.SPACE) * dp) / 2;
		layer.on(board);
		lines = (s.getInt("lines", Shared.Defaults.LINES) * dp) / 2;
		// The bar ends where the keys do, and its buttons stand over the columns at both ends.
		boolean whole = padded || alone || big != null;
		barFrom = (whole ? side - shiftX : side) + space;
		barTo = whole ? w - barFrom : side + board.width * unit - space;
		barKey = whole ? 44 * dp : unit - 2 * space;
		scale = (padded ? s.getInt(Pad.TEXT, Shared.Defaults.PAD_TEXT) : s.getInt("text", Shared.Defaults.TEXT)) / 100f;
		padShape = padded ? s.getString(Pad.SHAPE, Shared.Defaults.PAD_SHAPE) : "";
		over = Over.of(board.keys, Over.digits(s), s.getBoolean(Over.SIGNS, Shared.Defaults.SIGNS_OVER));
		cornerShift = s.getBoolean(CORNER_SHIFT, Shared.Defaults.CORNER_SHIFT);
		cornerAlt = s.getBoolean(CORNER_ALT, Shared.Defaults.CORNER_ALT);
		cornerBoth = s.getBoolean(CORNER_BOTH, Shared.Defaults.CORNER_BOTH);
		// Only a picture behind the keys is worth showing through them.
		solid = s.getString("back", Shared.Defaults.BACK).isEmpty()
			? 255
			: (s.getInt("solid", Shared.Defaults.SOLID) * 255) / 100;
	}

	/** The colors of the theme; they need no size, so what stands behind the keys can ask for them first. */
	private void colors(SharedPreferences s) {
		colors = appColor == 0 ? Palette.of(getContext()) : Palette.of(getContext(), Palette.theme(s), appColor);
		plain = s.getString("back", Shared.Defaults.BACK).isEmpty();
		around = plain ? colors.contrastOnBack() : Palette.WHITE;
	}

	/** The color of the application the keyboard writes in, or 0 to keep that of the theme. */
	int appColor;
	/** Whether the space bar tells the language of the sentence, by its name and its color. */
	static final String LANGUAGE_CUE = "languageCue";
	/** The language the space bar tells, or null. */
	private String written;

	/** The text is in this language now, or in none that it tells. */
	void speaks(String language) {
		if (java.util.Objects.equals(written, language)) return;
		written = language;
		forgetDrawings();
		invalidate();
	}

	private int see(int c) {
		return Palette.clear(c, ((c >>> 24) * solid) / 255);
	}

	@Override
	protected void onMeasure(int ws, int hs) {
		int w = MeasureSpec.getSize(ws);
		build(w);
		setMeasuredDimension(w, alone ? (int) bar : high());
	}

	/** How high the bar and the keys are, which the pages over them take. */
	int high() {
		return board == null ? (int) bar : (int) (bar + board.height() * rowH + below + 4 * dp);
	}

	@Override
	protected void onSizeChanged(int w, int h, int ow, int oh) {
		build(w);
	}

	private boolean onBar(float y) {
		return bar > 0 && y >= barTop && y < barTop + bar;
	}

	private void box(Board.Key k, RectF r) {
		// Whole pixels: two neighbors share a border, so that every gap is the same to the pixel, whatever their widths.
		float in = Math.round(space),
			over = Math.round(lines);
		r.set(
			Math.round(side + k.x * unit) + in,
			Math.round(keysTop + k.y * rowH) + over,
			Math.round(side + (k.x + k.w) * unit) - in,
			Math.round(keysTop + (k.y + k.h) * rowH) - over
		);
	}

	/** What stands over a letter, or null: nothing over the big keys, nor on the layer of AltGr. */
	private String over(Board.Key k) {
		return k.kind == Board.CHAR && big() == null && level() < 2 ? over.get(k.code) : null;
	}

	private String value(Board.Key k, int level) {
		// The digits of a big key have no capitals.
		if (level == 3 && big() != null) level = 2;
		return k.kind == Board.TEXT ? k.code : k.kind == Board.CHAR ? layout.at(k.code, level) : null;
	}

	private void text(Canvas c, String s, float x, float y, float size, float max, int color, boolean bold) {
		Typeface emojis = EmojiStyle.is(s) ? EmojiStyle.of(s) : null;
		p.setTypeface(emojis != null ? emojis : bold ? this.bold : face);
		p.setTextSize(size);
		p.setColor(color);
		p.setTextAlign(Paint.Align.CENTER);
		boolean spaced = s.length() > 1 && s.charAt(0) == Layout.NO_BREAK;
		String said = spaced ? s.substring(1) : s;
		float w = p.measureText(said) + (spaced ? size * NO_BREAK_WIDTH : 0);
		if (w > max) {
			size *= max / w;
			w = max;
			p.setTextSize(size);
		}
		float mark = spaced ? size * NO_BREAK_WIDTH : 0,
			line = y - (p.descent() + p.ascent()) / 2;
		c.drawText(said, x + mark / 2, line, p);
		if (spaced) noBreak(c, x - w / 2, line, size);
	}

	/** The room a space that no line breaks at takes before a sign, for each unit of its size. */
	private static final float NO_BREAK_WIDTH = .5f;

	/** That space: an open box under the line, drawn since few fonts have it, paler than the sign it comes with. */
	private void noBreak(Canvas c, float left, float line, float size) {
		int color = p.getColor();
		float wide = size * .34f,
			high = size * .16f;
		p.setColor(Palette.clear(color, 150));
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(Math.max(1.2f * dp, size * .06f));
		c.drawLines(
			new float[] {
				left,
				line - high,
				left,
				line,
				left,
				line,
				left + wide,
				line,
				left + wide,
				line,
				left + wide,
				line - high,
			},
			p
		);
		p.setStyle(Paint.Style.FILL);
		p.setColor(color);
	}

	/** A sign too small for its space to be seen. */
	private static String bare(String s) {
		return s.length() > 1 && s.charAt(0) == Layout.NO_BREAK ? s.substring(1) : s;
	}

	/** What is written straight on the background, and whether that is a plain color. */
	private int around;
	private boolean plain;

	/** The body of a key; `strong` ones keep their color in every look. */
	private void key(Canvas c, RectF r, int fill, boolean on, boolean strong, boolean pill) {
		if (padShape.equals("round")) {
			// A circle at most twice as wide as it is high: the areas touched stay those of the whole keys.
			float half = Math.min(r.width() / 2, r.height() * .62f);
			r = new RectF(r.centerX() - half, r.top, r.centerX() + half, r.bottom);
			pill = true;
		}
		float x = pill ? Math.min(r.width(), r.height()) / 2 : Math.min(round, r.height() / 2);
		if ((look.equals("bare") || padShape.equals("bare")) && !on && !strong) return;
		if (look.equals("outline") && !on && !strong) {
			p.setStyle(Paint.Style.STROKE);
			p.setStrokeWidth(1.2f * dp);
			p.setColor(Palette.clear(around, 112));
			body(c, r.left, r.top, r.right, r.bottom, x, pill);
			p.setStyle(Paint.Style.FILL);
			return;
		}
		if (look.equals("relief") && fill >>> 24 > 100) {
			p.setColor(Palette.clear(colors.shadow, fill >>> 24));
			body(c, r.left, r.top + 1.5f * dp, r.right, r.bottom + 1.5f * dp, x, pill);
		}
		p.setColor(fill);
		boolean swells = look.equals("swell") && fill >>> 24 > 100;
		if (swells) p.setShader(swell(r, fill));
		body(c, r.left, r.top, r.right, r.bottom, x, pill);
		if (swells) p.setShader(null);
		edge(c, r, fill, x, !pill);
	}

	/** The outline the user chose for the keys; a pill stays one. */
	private void body(Canvas c, float l, float t, float r, float b, float corner, boolean pill) {
		if (pill) c.drawRoundRect(l, t, r, b, corner, corner, p);
		else KeyShape.draw(c, keyShape, l, t, r, b, corner, p);
	}

	/** How much a key that swells changes from one end to the other. */
	private static final float SWELL_LIGHT = .5f,
		SWELL_DARK = .22f;

	/** The color of a key, then away from its letter: whatever the theme, the letter only reads better on it. */
	private static android.graphics.Shader swell(RectF r, int fill) {
		boolean light = Palette.luminance(fill) > .18;
		int other = Palette.clear(
			light ? Palette.mix(fill, Palette.WHITE, SWELL_LIGHT) : Palette.mix(fill, Palette.BLACK, SWELL_DARK),
			fill >>> 24
		);
		return new android.graphics.LinearGradient(
			0,
			r.top,
			0,
			r.bottom,
			light ? other : fill,
			light ? fill : other,
			android.graphics.Shader.TileMode.CLAMP
		);
	}

	/** The line inside the edge of what was just drawn. */
	private void edge(Canvas c, RectF r, int fill, float corner) {
		edge(c, r, fill, corner, false);
	}

	private void edge(Canvas c, RectF r, int fill, float corner, boolean shaped) {
		if (colors.edge == 0) return;
		float w = colors.edge * dp,
			in = w / 2,
			round = Math.max(0, corner - in);
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(w);
		p.setColor(colors.edge(fill));
		body(c, r.left + in, r.top + in, r.right - in, r.bottom - in, round, !shaped);
		p.setStyle(Paint.Style.FILL);
	}

	private String cut(String s, float max) {
		int n = s.length();
		if (p.measureText(s) <= max) return s;
		while (n > 1 && p.measureText(s.substring(0, n) + "…") > max) n--;
		return s.substring(0, n) + "…";
	}

	/**
	 * What was drawn, by what it was drawn for. A frame replays it, where it used to measure every text and round every
	 * key again: at each touch, at each letter, and ten times a second while the star glows.
	 */
	private final Map<String, Picture[]> recorded = new HashMap<String, Picture[]>();
	/** More states than a user goes through at once; a dead key makes one of its own. */
	private static final int MOST_RECORDED = Shared.Tuning.KEYBOARD_MOST_RECORDED;

	/** The keys as they stand on the current layer, each one recorded alone: the one under a finger is drawn anew. */
	private Picture[] keys() {
		int now =
			shift |
			(alt << 2) |
			(held() ? 1 << 4 : 0) |
			(listening ? 1 << 5 : 0) |
			(mods.state() << 6) |
			(inked() ? 1 << 8 : 0);
		// The state of the last frame is that of nearly every one: naming it anew would make four texts for each.
		if (
			current != null &&
			now == currentState &&
			enter.icon.equals(currentEnter) &&
			java.util.Objects.equals(dead, currentDead)
		) return current;
		currentState = now;
		currentDead = dead;
		currentEnter = enter.icon;
		String state = now + "," + dead + "," + enter.icon;
		Picture[] l = recorded.get(state);
		if (l != null) return (current = l);
		if (recorded.size() == MOST_RECORDED) recorded.clear();
		l = new Picture[board.keys.size()];
		recorded.put(state, l);
		return (current = l);
	}

	/** The keys of the last frame, and the state they stand for; null once they must be drawn anew. */
	private Picture[] current;
	private int currentState;
	private String currentDead, currentEnter;

	/** Lets go of every drawing: the next frame makes those it needs. */
	void forgetDrawings() {
		recorded.clear();
		current = null;
		barDrawn = null;
	}

	/** The words per minute shown in the bar, or none. */
	static final int NO_SPEED = -1;
	private int speed = NO_SPEED;
	/** Its place at the end of the bar, always as wide: the suggestions never move when it changes. */
	private final RectF speedBox = new RectF();
	private static final int SPEED_WIDTH = Shared.Tuning.KEYBOARD_SPEED_WIDTH,
		SPEED_FIGURE = java.util.Arrays.asList(Shared.Statistics.FIGURES_ID).indexOf("speed");

	void speed(int now) {
		if (speed == now) return;
		speed = now;
		invalidate();
	}

	/** The bar as it was last drawn, and what it showed; its boxes stay those of that drawing. */
	private Picture barDrawn;
	private List<Tip> barTips;
	private int barState;

	/** Everything else that changes what the bar shows without another list of suggestions. */
	private int barState() {
		return (
			(shownTools ? 1 : 0) |
			(quiet ? 1 << 1 : 0) |
			(writing ? 1 << 2 : 0) |
			(discreet ? 1 << 3 : 0) |
			(signs ? 1 << 4 : 0) |
			// The first picture of the user brings its button.
			(Web.shown(prefs()) ? 1 << 5 : 0) |
			((speed - NO_SPEED) << 6)
		);
	}

	/** The bar, measured again only for other suggestions, for its buttons or for other settings; another chord makes everything again. */
	private Picture bar() {
		int now = barState();
		if (barDrawn != null && barTips == tips && barState == now) return barDrawn;
		barTips = tips;
		barState = now;
		barDrawn = new Picture();
		drawBar(barDrawn.beginRecording(getWidth(), getHeight()));
		barDrawn.endRecording();
		return barDrawn;
	}

	@Override
	protected void onDraw(Canvas c) {
		if (board == null) return;
		if (!still) Opening.begins(Opening.DRAWN);
		paint(c);
		if (!still) Opening.ends(Opening.DRAWN);
	}

	private void paint(Canvas c) {
		if (still) drawBar(c);
		else bar().draw(c);
		told();
		if (alone) return;
		RectF r = shape;
		int lv = level();
		Picture[] drawn = still ? null : keys();
		long now = SystemClock.uptimeMillis();
		boolean moving = drawn != null && !carried && motion.moves(now);
		for (int i = 0; i < board.keys.size(); i++) {
			Board.Key k = board.keys.get(i);
			boolean hit = !fingers.isEmpty() && struck(k);
			hit |= scan != null && scan.lights(i);
			// The line drawn there tells enough.
			hit &= !drawnOn(k, lv);
			// The star moves by itself while it glows.
			if (drawn == null || hit || (k.kind == Board.STAR && glows())) {
				drawKey(c, k, r, lv, hit);
				continue;
			}
			if (drawn[i] == null) {
				drawn[i] = new Picture();
				drawKey(drawn[i].beginRecording(getWidth(), getHeight()), k, r, lv, false);
				drawn[i].endRecording();
			}
			float force = moving ? motion.of(k, now) : 0;
			if (force == 0) {
				drawn[i].draw(c);
				continue;
			}
			box(k, r);
			android.graphics.Path outline = big() == null ? null : big().outline(k, r, unit, rowH);
			motion.draw(c, drawn[i], r, outline, force, colors.pressed, Math.min(round, r.height() / 2), dp, p);
		}
		if (scan != null) for (int i = 0; i < tipBoxes.size(); i++) if (scan.lights(TIPS_FROM + i)) {
			p.setStyle(Paint.Style.STROKE);
			p.setStrokeWidth(LIT * dp);
			p.setColor(colors.mark);
			c.drawRoundRect(tipBoxes.get(i), round, round, p);
			p.setStyle(Paint.Style.FILL);
		}
		if (inked()) {
			pen();
			p.setColor(colors.mark);
			ink.draw(c, p);
			p.setStyle(Paint.Style.FILL);
		}
		if (moving) postInvalidateOnAnimation();
		if (!fingers.isEmpty()) for (Finger f : fingers.values())
			if (f.draws && !f.done) trace(c, f);
			else if (f.loop != null) looping(c, f, lv);
			else if (f.pick != null) drawPick(c, f);
			else if (bubble && !discreet && !f.done && f.key.kind == Board.CHAR && !f.inks && value(f, lv) != null) {
				box(f.key, r);
				float w = Math.max(r.width(), 50 * dp),
					x = Math.max(w / 2 + 2 * dp, Math.min(getWidth() - w / 2 - 2 * dp, r.centerX())),
					y = Math.max(0, r.top - 62 * dp);
				RectF b = new RectF(x - w / 2, y, x + w / 2, y + 58 * dp);
				p.setColor(colors.ink);
				c.drawRoundRect(b, 12 * dp, 12 * dp, p);
				text(
					c,
					layout.show(layout.after(dead, value(f, lv)) == null ? value(f, lv) : layout.after(dead, value(f, lv))),
					x,
					b.centerY(),
					30 * dp,
					w - 8 * dp,
					colors.onInk,
					false
				);
			}
	}

	/** The place of the key being drawn: a frame draws forty of them, and makes no object for any. */
	private final RectF shape = new RectF();

	/** Whether a finger rests on this key, whatever it already did: Backspace, which repeats, acts as soon as it is touched. */
	private boolean struck(Board.Key k) {
		for (Finger f : fingers.values()) if (f.key == k && !f.draws) return true;
		return false;
	}

	/** Whether the star is drawn otherwise from one moment to the next. */
	private boolean glows() {
		String how = starStyle();
		return (
			(how.startsWith("shift") || how.equals("glow")) &&
			(readied > 0 || prefs().getString(GLOW_WHEN, Shared.Defaults.GLOW_WHEN).equals("always"))
		);
	}

	/** A key of the layer under the thumb: what it does, and small in its corner the letter it has otherwise. */
	private void drawDeed(Canvas c, Board.Key k, RectF r, boolean hit) {
		DeedLook d = new DeedLook(getContext(), colors, layer.deed(k));
		key(c, r, hit ? colors.pressed : see(d.fill), hit || d.selects, false, false);
		int ink = hit ? Palette.readable(d.ink, colors.pressed, Palette.TEXT) : d.ink;
		if (d.selects) selects(c, r, d.fill);
		String letter = layout.show(value(k, 0));
		float least = LAYER_LETTER * dp,
			top = letter.isEmpty() ? 0 : least * .5f;
		if (!letter.isEmpty()) text(c, letter, r.left + least * .75f, r.top + least * .8f, least, least, ink, false);
		if (d.icon != null) Icons.draw(
			c,
			d.icon,
			r.centerX(),
			r.centerY() + top,
			Math.min(r.width() - 4 * dp, Math.min(r.height() * .5f, 24 * dp)),
			ink,
			false
		);
		else if (d.text != null) text(c, d.text, r.centerX(), r.centerY() + top, 14 * dp, r.width() - 4 * dp, ink, false);
	}

	/** The edge of a key that selects. */
	private void selects(Canvas c, RectF r, int fill) {
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(LAYER_EDGE * dp);
		p.setColor(Palette.readable(colors.accent, fill, Palette.SIGN));
		float in = (LAYER_EDGE * dp) / 2;
		RectF edge = new RectF(r.left + in, r.top + in, r.right - in, r.bottom - in);
		float corner = Math.min(round, edge.height() / 2);
		c.drawRoundRect(edge, corner, corner, p);
		p.setStyle(Paint.Style.FILL);
	}

	/** The edge of a key that selects, and the letter in the corner of a key of the layer, in dp. */
	private static final float LAYER_EDGE = (float) Shared.Tuning.LAYER_HOLD_EDGE,
		LAYER_LETTER = Shared.Tuning.LAYER_HOLD_LETTER;

	private String layerName() {
		return Shared.Choices.LAYER_KEYS_NAME[java.util.Arrays.asList(Shared.Choices.LAYER_KEYS_ID).indexOf(layer.open())];
	}

	/** The key that keeps a layer open: its name, and the count that waits. */
	private void drawOpener(Canvas c, Board.Key k, RectF r) {
		String name = layerName();
		int fill = colors.accent;
		key(c, r, fill, true, true, false);
		int ink = Palette.readable(colors.accentInk, fill, Palette.TEXT);
		float room = r.width() - 4 * dp,
			mark = layer.isLocked() && r.width() > Shared.Tuning.LAYER_HOLD_LOCK * dp ? 18 * dp : 0;
		if (mark > 0) Icons.draw(c, Icons.LOCK, r.left + mark, r.centerY(), mark, ink, false);
		text(
			c,
			deeds.times() > 1 ? name + " ×" + deeds.times() : name,
			r.centerX() + mark / 2,
			r.centerY(),
			13 * dp,
			room - 2 * mark,
			ink,
			true
		);
	}

	/** One key as it stands on the current layer, under a finger or not. */
	private void drawKey(Canvas c, Board.Key k, RectF r, int lv, boolean hit) {
		box(k, r);
		if (layer.isOpener(k)) {
			drawOpener(c, k, r);
			return;
		}
		if (layer.isNavigating() && layer.covers(k)) {
			drawDeed(c, k, r, hit);
			return;
		}
		String v = value(k, lv),
			other = instead(k);
		// The finger stays on it: its line and its letter are shown, not a key pressed.
		if (Loops.draws(v)) hit = false;
		// A key that changes with the layer takes the sign of what it does there.
		int kind = other == null ? k.kind : Layers.kind(other);
		boolean isDead = Layout.isDead(v);
		boolean on =
			(k.kind == Board.VOICE && listening) ||
			(k.kind == Board.SHIFT && (shift > 0 || capsWord)) ||
			(k.kind == Board.CAPS && (shift == 2 || capsWord)) ||
			(k.kind == Board.ALT && alt > 0) ||
			mods.on(k.kind) ||
			(isDead && v.substring(1).equals(dead));
		boolean letter = k.kind == Board.CHAR || k.kind == Board.TEXT;
		String how = k.kind == Board.STAR ? starStyle() : "";
		boolean strong = k.kind == Board.ENTER || how.equals("style");
		Dress dress = letter
			? null
			: k.kind == Board.STAR
				? Dress.star(how, style, colors)
				: Dress.of(style, colors, k.kind, (k.x + k.w / 2) / board.width, on);
		int fill = letter ? (on ? colors.ink : colors.key) : dress.fill,
			ink = letter ? (on ? colors.onInk : colors.ink) : dress.ink;
		if (hit && !still) fill = k.kind == Board.STAR ? Palette.mix(colors.accent, Palette.WHITE, .4f) : colors.pressed;
		if (k.kind == Board.CHAR && v == null) fill = Palette.clear(fill, 85);
		if (Modifiers.label(k.kind) != null) {
			// A text must read better than a sign: its color moves first, then the key when that is not enough.
			ink = Palette.readable(ink, fill, Palette.TEXT);
			fill = Palette.readable(fill, ink, Palette.TEXT);
		}
		if (big() != null && k.kind == Board.CHAR) {
			boolean bare = look.equals("bare") || look.equals("outline");
			bigKey(c, k, r, lv, hit ? fill : see(fill), !hit && bare ? around : ink, hit);
			return;
		}
		if (letter || !dress.bare || hit) key(
			c,
			r,
			on || hit || k.kind == Board.STAR || k.kind == Board.ENTER ? fill : see(fill),
			on || hit,
			strong,
			!letter && dress.pill
		);
		if (look.equals("bare") || look.equals("outline")) {
			if (!on && k.kind != Board.STAR && k.kind != Board.ENTER) ink = around;
		}
		if (hit && !still) ink = Palette.readable(ink, fill, Palette.TEXT);
		if (other != null && Layers.selects(other)) selects(c, r, fill);
		float x = r.centerX(),
			y = r.centerY(),
			w = r.width() - 4 * dp,
			big = Math.min(r.height() * .46f, 25 * dp) * scale;
		if (k.kind == Board.CHAR || k.kind == Board.TEXT) {
			// After a dead key the keys show what they will give; those it leaves alone fade.
			String then = layout.after(dead, v);
			boolean fades = dead != null && then == null && !on;
			if (then != null) isDead = Layout.isDead(then);
			String s = k.label != null && !k.label.isEmpty() ? k.label : layout.show(then == null ? v : then),
				a =
					cornerAlt && dead == null && alt == 0 && k.kind == Board.CHAR ? bare(layout.show(layout.at(k.code, 2))) : "",
				both =
					cornerBoth && dead == null && lv < 3 && k.kind == Board.CHAR ? bare(layout.show(layout.at(k.code, 3))) : "",
				u = "";
			String b0 = layout.at(k.code, 0),
				b1 = k.kind == Board.CHAR ? layout.at(k.code, 1) : null;
			if (cornerShift && dead == null && lv == 0 && b1 != null && !Layout.letter(b0) && !layout.show(b1).equals(s)) u =
				bare(layout.show(b1));
			if (a.equals(s)) a = "";
			if (both.equals(s) || both.equals(a)) both = "";
			boolean small = r.width() < 30 * dp;
			if (capitals && then == null && Layout.letter(v)) s = Hotstrings.upper(s);
			if (bumps && (code(k, "KeyF") || code(k, "KeyJ"))) {
				p.setColor(colors.dim);
				c.drawRoundRect(new RectF(x - 6 * dp, r.bottom - 6 * dp, x + 6 * dp, r.bottom - 4 * dp), dp, dp, p);
			}
			String over = dead == null ? over(k) : null;
			if (over != null) {
				float size = Math.max(Shared.Tuning.OVER_LEAST * dp, r.height() * (float) Shared.Tuning.OVER_SIZE);
				text(c, over, x, r.top + size * .7f, size, w, ink, false);
				y += r.height() * (float) Shared.Tuning.OVER_DOWN;
				// The top of the key is its own: two signs side by side there would read as one.
				both = u = "";
			}
			text(
				c,
				s,
				x,
				k.under == null || k.under.isEmpty() ? y : y - 6 * dp,
				big,
				w,
				fades ? Palette.mix(ink, fill, .65f) : (isDead || then != null) && !on && !hit ? colors.mark : ink,
				false
			);
			if (k.under != null && !k.under.isEmpty()) text(c, k.under, x, r.bottom - 11 * dp, 10 * dp, w, colors.dim, false);
			float t = Math.max(11 * dp, r.height() * .24f);
			if (!a.isEmpty() && !small) text(c, a, r.right - 8 * dp, r.bottom - 9 * dp, t, 14 * dp, colors.dim, false);
			if (!both.isEmpty() && !small) text(c, both, r.right - 8 * dp, r.top + 9 * dp, t, 14 * dp, colors.dim, false);
			if (!u.isEmpty() && !small) text(c, u, r.left + 8 * dp, r.top + 9 * dp, t, 14 * dp, colors.dim, false);
		} else if (k.kind == Board.SPACE) {
			boolean tells = written != null;
			String name = tells ? Languages.named(written) : layout.name;
			p.setTypeface(tells ? bold : face);
			p.setTextSize(13 * dp);
			// The screen reader says the whole name, which no one could read there.
			if (Tip.reads(p.measureText(name), w)) text(
				c,
				name,
				x,
				y,
				13 * dp,
				w,
				tells ? colors.language(written) : colors.dim,
				tells
			);
			else Icons.draw(c, Icons.SPACE, x, y, 20 * dp, ink, false);
		} else if (k.kind == Board.STAR && !how.equals("style") && !hit) star(c, r, Math.min(big, 22 * dp), fill, ink, how);
		else if ((k.kind == Board.ALT && thirdIcon() == null) || k.kind == Board.PAGE || k.kind == Board.STAR) text(
			c,
			k.kind == Board.ALT ? third : k.kind == Board.STAR ? "★" : sym || padded() ? "abc" : "?123",
			x,
			y,
			k.kind == Board.STAR ? Math.min(big, 22 * dp) : 14 * dp,
			w,
			ink,
			false
		);
		else if (kind == Board.WORD || kind == Board.DELETE_WORD) {
			boolean left = kind == Board.WORD;
			float size = Math.min(w, Math.min(r.height() * .5f, 24 * dp));
			String sign = wordSign.equals("double")
				? left
					? Icons.FAR_LEFT
					: Icons.FAR_RIGHT
				: wordSign.equals("edge")
					? left
						? Icons.TO_START
						: Icons.TO_END
					: wordSign.equals("letters")
						? left
							? Icons.HOLLOW_BACK
							: Icons.HOLLOW_DELETE
						: left
							? Icons.BACK
							: Icons.DELETE;
			// The sign stays level with that of Backspace, whatever is written under or in it.
			Icons.draw(c, sign, x, y, size, ink, false);
			if (wordSign.equals("under")) text(
				c,
				"mot",
				x,
				Math.min(r.bottom - 6.5f * dp, y + size * .5f + 5 * dp),
				11 * dp,
				w,
				ink,
				false
			);
			if (wordSign.equals("letters")) text(c, "ab", x + (left ? 1.5f : -1.5f) * dp, y, 11 * dp, w, ink, true);
		} else if (Modifiers.label(k.kind) != null) {
			p.setTypeface(face);
			float room = r.width() - 2 * Modifiers.MARGIN * dp;
			text(c, Modifiers.label(k.kind), x, y, Modifiers.size(p, 14 * dp * scale, room), room, ink, false);
		} else Icons.draw(
			c,
			k.kind == Board.ALT
				? thirdIcon()
				: kind < 0
					? Layers.icon(other)
					: kind == Board.ENTER && other == null
						? enter.icon
						: icon(kind),
			x,
			y,
			Math.min(w, Math.min(r.height() * (k.h < 1 ? .8f : .5f), 24 * dp)),
			ink,
			k.kind == Board.SHIFT && shift > 0
		);
		int layer = k.kind == Board.SHIFT ? shift : k.kind == Board.ALT ? alt : 0;
		// Shift fills its arrow for one letter; the other signs have nothing to fill, and take a short bar.
		if (layer == 2 || (layer == 1 && k.kind == Board.ALT)) {
			// In the ink of the sign: a color of its own would tell nothing to an eye that does not see it.
			p.setColor(ink);
			float half = layer == 2 ? r.width() / 2 - 9 * dp : r.width() / 6;
			c.drawRect(r.centerX() - half, r.bottom - 8 * dp, r.centerX() + half, r.bottom - 4 * dp, p);
		}
	}

	private static boolean code(Board.Key k, String code) {
		return code.equals(k.code);
	}

	private static String icon(int k) {
		switch (k) {
			case Board.SHIFT:
				return Icons.SHIFT;
			case Board.BACK:
				return Icons.BACK;
			case Board.ENTER:
				return Icons.ENTER;
			case Board.GLOBE:
				return Icons.GLOBE;
			case Board.ALT:
				return Icons.LAYERS;
			case Board.HANDS:
				return Icons.HANDS;
			case Board.CAPS:
				return Icons.CAPS;
			case Board.CUT:
				return Icons.CUT;
			case Board.REDO:
				return Icons.REDO;
			case Board.SELECT:
				return Icons.SELECT;
			case Board.STAND:
				return Icons.STAND;
			case Board.DELETE:
				return Icons.DELETE;
			case Board.ARROW_UP:
				return Icons.ARROW_UP;
			case Board.ARROW_DOWN:
				return Icons.ARROW_DOWN;
			case Board.WORD_LEFT:
				return Icons.WORD_LEFT;
			case Board.WORD_RIGHT:
				return Icons.WORD_RIGHT;
			case Board.LEFT:
				return Icons.LEFT;
			case Board.RIGHT:
				return Icons.RIGHT;
			case Board.HIDE:
				return Icons.HIDE;
			case Board.TAB:
				return Icons.TAB;
			case Board.EMOJI:
				return Icons.EMOJI;
			case Board.VOICE:
				return Icons.VOICE;
			case Board.SPEAK:
				return Icons.SPEAK;
			case Board.CLIPS:
				return Icons.CLIPS;
			case Board.SETTINGS:
				return Icons.SETTINGS;
			case Board.LAYOUTS:
				return Icons.GRID;
			case Board.UNDO:
				return Icons.UNDO;
			case Board.ALL:
				return Icons.ALL;
			case Board.COPY:
				return Icons.COPY;
			case Board.PASTE:
				return Icons.PASTE;
			default:
				throw new IllegalArgumentException("key " + k);
		}
	}

	/** A button at the end of the bar, or at its beginning for the thumb of a keyboard held at the left. */
	private void end(RectF box, float width, float top, float bottom, boolean first) {
		if (first) {
			box.set(restFrom, top, restFrom + width, bottom);
			restFrom = box.right + 5 * dp;
		} else {
			box.set(restTo - width, top, restTo, bottom);
			restTo = box.left - 5 * dp;
		}
	}

	private void icon(Canvas c, String sign, RectF box, int ink) {
		Icons.draw(c, sign, box.centerX(), box.centerY(), ICON * dp, ink, false);
	}

	/** Whether the bar can hide the keyboard: always, but for who keeps the arrow of Android under the keys. */
	private boolean hides() {
		return (
			prefs().getBoolean("tool" + HIDE_TOOL, true) &&
			!prefs().getBoolean(Clavier.SIGNS_BELOW, Shared.Defaults.SIGNS_BELOW)
		);
	}

	/** Whether a finger in the bar meant the key beside it rather than hiding the keyboard. */
	private boolean meantKey(float x, float y) {
		if (alone || x < hideBox.left || x > hideBox.right) return false;
		float away = barTop > 0 ? y - barTop : barTop + bar - y;
		return away < HIDE_GUARD * dp;
	}

	/** The suggestions that are always seen, and the widest and narrowest a word is written there, in dp. */
	private static final int SHOWN = Shared.Tuning.KEYBOARD_SHOWN,
		TIP_WIDEST = 210,
		TIP_LEAST = 34,
		TIP_TEXT = 14,
		ICON = 23;
	/** What the words always seen would take, what they get, and which are never cut: made once, as they are at each key. */
	private final float[] natural = new float[SHOWN],
		given = new float[SHOWN];
	private final boolean[] whole = new boolean[SHOWN];
	/** What the sum of the widths may exceed that of the bar by, once each is rounded. */
	private static final float ROUNDED = .5f;
	/** What stands in the row of buttons for the settings, which are no tool the user moves. */
	private static final int GEAR = -1;
	/** The suggestions as drawn; a finger has the whole height of the bar for each, and half of what parts two. */
	private final List<RectF> pills = new ArrayList<RectF>();
	/** The rectangles of both, made once and used again at each key. */
	private final List<RectF> pillsMade = new ArrayList<RectF>(),
		boxesMade = new ArrayList<RectF>(),
		toolsMade = new ArrayList<RectF>();
	/** The height of what is written there, measured with the font. */
	private float tipTall;

	private static RectF made(List<RectF> all, int i) {
		if (i == all.size()) all.add(new RectF());
		return all.get(i);
	}

	/** The margin inside a suggestion and between two: the space between two keys, unless the user chose another. */
	private float tipGap(boolean between) {
		SharedPreferences s = prefs();
		if (!s.getBoolean(TIP_GAP_AS_KEYS, Shared.Defaults.TIP_GAP_AS_KEYS)) return (
			s.getInt(TIP_GAP, Shared.Defaults.TIP_GAP) * dp
		);
		return 2 * (between ? space : lines);
	}

	/** From the top of « l » to the foot of « p », which what is written in the bar never leaves. */
	private float tipHeight() {
		if (tipTall > 0) return tipTall;
		p.setTypeface(face);
		p.setTextSize(TIP_TEXT * dp);
		android.graphics.Rect r = new android.graphics.Rect();
		p.getTextBounds("lÉp", 0, 3, r);
		return (tipTall = r.height());
	}

	private void drawBar(Canvas c) {
		tipBoxes.clear();
		pills.clear();
		drawn.clear();
		toolBoxes.clear();
		tools.clear();
		nameBox.setEmpty();
		gearBox.setEmpty();
		worldBox.setEmpty();
		hideBox.setEmpty();
		quietBox.setEmpty();
		speedBox.setEmpty();
		if (bar == 0) return;
		float top = barTop + 5 * dp,
			bottom = barTop + bar - 3 * dp,
			w = getWidth(),
			button = Math.max(END_WIDTH * dp, Math.min(barKey, END_WIDEST * dp)),
			round = Math.min(this.round, (bottom - top) / 2);
		restFrom = barFrom;
		restTo = barTo;
		boolean first = Stand.LEFT.equals(place),
			// The button that hides begins the bar and the name of the layout ends it; a keyboard at the left hand mirrors them.
			hideFirst = !first;
		if (hides()) {
			end(hideBox, HIDE_WIDTH * dp, top, bottom, hideFirst);
			p.setColor(see(colors.special));
			c.drawRoundRect(hideBox, round, round, p);
			edge(c, hideBox, see(colors.special), round);
			icon(c, Icons.HIDE, hideBox, colors.specialInk);
		}
		keysBox.setEmpty();
		if (alone) {
			end(keysBox, button, top, bottom, hideFirst);
			icon(c, Icons.KEYS, keysBox, colors.contrastOnBack());
		}
		// While something is offered the whole bar goes to it; the arrow brings the buttons back until the next key.
		boolean typing = !tips.isEmpty() && !still && !prefs().getBoolean("barStay", Shared.Defaults.BAR_STAY),
			all = !typing || shownTools,
			row = tips.isEmpty() || (typing && shownTools);
		// What can be done to a selection takes the whole bar.
		boolean changes = !tips.isEmpty() && tips.get(0).change;
		// At the very end, before the name of the layout, which leaves while words are offered: the speed never moves.
		if (speed != NO_SPEED && !changes) {
			end(speedBox, SPEED_WIDTH * dp, top, bottom, first);
			text(
				c,
				"" + speed,
				speedBox.centerX(),
				speedBox.centerY(),
				TIP_TEXT * dp,
				speedBox.width(),
				colors.contrastOnBack(),
				false
			);
		}
		if (named && all) {
			float nw = nameWidth();
			end(nameBox, nw, top, bottom, first);
			p.setColor(see(colors.special));
			c.drawRoundRect(nameBox, round, round, p);
			edge(c, nameBox, see(colors.special), round);
			text(c, shortName(), nameBox.centerX(), nameBox.centerY(), 14 * dp, nw, colors.specialInk, true);
		}
		float across = tipGap(true),
			over = tipGap(false);
		float three = SHOWN * (TIP_LEAST + 30) * dp;
		boolean world = all && signs && prefs().getBoolean("tool" + KEYBOARDS_TOOL, true);
		int ends = (world ? 1 : 0) + (geared ? 1 : 0);
		if (row) wanted();
		// The buttons the user chose come before it when they need its room, and so do three words on the narrowest screens;
		// once on it stays, to be turned off.
		float its = ICON * dp + 2 * across,
			there = restTo - restFrom - its - 5 * dp;
		boolean fits =
			quiet ||
			(row
				? parted(there, tools.size() + ends) >= (TOOL_LEAST - ICON) * dp
				: all || restTo - restFrom - 2 * (button + 5 * dp) >= three);
		if (fits && !changes && !padded() && !discreet && !still && prefs().getBoolean(QUIET, Shared.Defaults.QUIET)) {
			end(quietBox, its, top, bottom, first);
			if (quiet) {
				p.setColor(colors.accent);
				c.drawRoundRect(quietBox, round, round, p);
			}
			icon(c, Icons.QUIET, quietBox, quiet ? colors.accentInk : colors.contrastOnBack());
		}
		moreBox.setEmpty();
		// Beside suggestions they keep to the end; without any, they stand in the row of the others.
		if (geared && all && !row) {
			end(gearBox, button, top, bottom, first);
			icon(c, Icons.SETTINGS, gearBox, colors.ink);
		}
		if (world && !row) {
			end(worldBox, button, top, bottom, first);
			icon(c, Icons.WORLD, worldBox, look.equals("bare") || look.equals("outline") ? around : colors.ink);
		}
		if (typing && (shownTools || !writing || prefs().getBoolean(MORE_STAYS, Shared.Defaults.BAR_MORE))) {
			end(moreBox, button, top, bottom, true);
			icon(c, all ? Icons.LESS : Icons.NEXT, moreBox, colors.contrastOnBack());
		}
		// The emojis stay in reach while the words take the bar, unless a narrow screen would then hide one of these.
		emojiBox.setEmpty();
		gifBox.setEmpty();
		float spared = three + button;
		if (
			!changes &&
			typing &&
			!shownTools &&
			!padded() &&
			prefs().getBoolean(EMOJI_STAYS, Shared.Defaults.EMOJI_STAYS) &&
			restTo - restFrom >= spared
		) {
			end(emojiBox, ICON * dp + 2 * across, top, bottom, false);
			icon(c, Icons.EMOJI, emojiBox, colors.contrastOnBack());
			// Who turned the GIF on wants them near: where the emojis have room, two words stay beside both.
			if (!writing && Web.shown(prefs())) {
				end(gifBox, button, top, bottom, false);
				icon(c, Icons.GIF, gifBox, colors.contrastOnBack());
			}
		}
		float left = restFrom,
			limit = restTo;
		float x = left;
		boolean center = tips.size() == 1 && prefs().getString(TIP_PLACE, Shared.Defaults.TIP_PLACE).equals(TIP_PLACES[0]);
		float corner = prefs().getBoolean(TIP_AS_KEYS, Shared.Defaults.TIP_AS_KEYS)
			? this.round
			: prefs().getInt(TIP_ROUND, Shared.Defaults.TIP_ROUND) * dp;
		Dress star = Dress.star(starStyle(), style, colors);
		String keyed = prefs().getString(TIP_KEY, Shared.Defaults.TIP_KEY);
		boolean light = keyed.startsWith("light"),
			part = keyed.endsWith("part"),
			cap = keyed.endsWith("key");
		float tall = tipHeight(),
			high = Math.min(bottom - top, (chord.isEmpty() ? tall : Math.max(tall, NUMBER * dp)) + 2 * over),
			middle = (top + bottom) / 2,
			start = x,
			// The emoji of the word has its room before the words share theirs.
			kept = 0;
		int words = tips.size();
		for (Tip e : tips)
			if (e.behind) {
				words--;
				kept += tipWidth(e.label) + 3 * across;
			}
		// On a narrow screen the last words are left out, then the first one is cut (Tip.share).
		float most = TIP_WIDEST * dp;
		boolean narrow = false;
		int seen = 0;
		// The first pass only measures how many fit.
		for (int pass = 0; pass < 2; pass++) {
			x = start;
			boolean full = false;
			int word = 0;
			if (!typing || !shownTools) for (Tip e : tips) {
				if (full && !e.behind) continue;
				float pic = e.picture == null ? 0 : (high - 2 * over) * PICTURE_WIDE;
				if (e.icon != null) pic = tall;
				// Only what the star key writes right now wears its colors and its sign; what Space will write, those of Enter
				// and the sign of Space. What was typed is only recalled when the user asks for it.
				boolean magic = e.byStar();
				boolean named = magic || e.bySpace(),
					recalled = e.left != null && prefs().getBoolean("tipInput", Shared.Defaults.TIP_INPUT),
					signed = named && !(magic && recalled),
					lit = named && light;
				int starFill = star.fill,
					signFill = magic ? starFill : light ? colors.enter : colors.special,
					signInk = magic ? star.ink : Palette.readable(colors.ink, signFill, Palette.TEXT),
					back = lit ? signFill : colors.key,
					ink = lit ? signInk : colors.ink,
					fill = lit ? back : see(back);
				float side = part ? high : tall;
				if (signed) pic = side;
				// Once room is missing, the sign of the star says « Hotstring » alone, before any word is cut.
				boolean sign = changes && magic && narrow;
				String from = recalled ? e.hint + "  →  " : "";
				// The label comes last: the pencil keeps its letters, which cut() measures with.
				float fw = tipWidth(from),
					lw = tipWidth(e.label);
				String s = sign ? "" : e.behind || e.whole ? e.label : cut(e.label, most);
				lw = sign ? 0 : p.measureText(s);
				float number = chord.isEmpty() || drawn.size() >= NUMBERS ? 0 : NUMBER * dp + across,
					// The coloured part of a sign reaches the border: it is its own margin.
					before = signed && part ? 0 : across,
					apart = pic > 0 && !sign ? across : 0,
					sw = before + pic + apart + number + fw + lw + (sign && part ? 0 : across);
				if (!changes && !e.behind) {
					int i = word++;
					if (pass == 0) {
						if (i >= SHOWN) continue;
						whole[i] = e.whole;
						// One longer than the widest is cut in any bar.
						natural[i] = s.equals(e.label) ? sw : Float.MAX_VALUE;
						continue;
					}
					if (i < seen && given[i] < sw) {
						// What a sign or a number takes stays: the word alone gets shorter.
						sw -= lw;
						s = cut(e.label, given[i] - sw);
						lw = p.measureText(s);
						sw += lw;
					}
				}
				if (x + sw > limit - (e.behind ? 0 : kept) + ROUNDED) {
					full = true;
					// What does not fit is then left out: a cut action would not say what it does.
					narrow |= pass == 0;
					continue;
				}
				if (pass == 0) {
					x += sw + across;
					continue;
				}
				if (center) x = Math.max(x, Math.min((w - sw) / 2, limit - sw));
				RectF r = made(pillsMade, pills.size());
				r.set(x, middle - high / 2, x + sw, middle + high / 2);
				float pill = Math.min(corner, r.height() / 2);
				p.setColor(fill);
				c.drawRoundRect(r, pill, pill, p);
				edge(c, r, fill, pill);
				if (signed) sign(c, r, magic, side, before, part, cap, light, signFill, signInk, pill);
				if (e.picture != null) c.drawBitmap(
					e.picture,
					null,
					new RectF(x + before, r.top + over, x + before + pic, r.bottom - over),
					p
				);
				if (e.icon != null) Icons.draw(c, e.icon, x + before + pic / 2, r.centerY(), pic, colors.ink, false);
				float at = x + before + pic + apart;
				if (number > 0) {
					number(c, at + (NUMBER * dp) / 2, r.centerY(), digit(drawn.size()));
					at += number;
				}
				if (!from.isEmpty()) text(c, from, at + fw / 2, r.centerY(), TIP_TEXT * dp, sw, ink, false);
				// The end that the key adds is gray, beside the letters typed.
				int stands = Math.min(e.stands, s.length());
				String added = s.substring(stands);
				float aw = tipWidth(added);
				text(c, s.substring(0, stands), at + fw + (lw - aw) / 2, r.centerY(), TIP_TEXT * dp, sw, ink, false);
				if (aw > 0) text(
					c,
					added,
					at + fw + lw - aw / 2,
					r.centerY(),
					TIP_TEXT * dp,
					sw,
					Palette.added(ink, back),
					false
				);
				pills.add(r);
				RectF touch = made(boxesMade, tipBoxes.size());
				touch.set(r.left - across / 2, top, r.right + across / 2, bottom);
				tipBoxes.add(touch);
				drawn.add(e);
				x = r.right + across;
			}
			if (pass == 0 && !changes) seen = Tip.share(
				natural,
				whole,
				Math.min(words, SHOWN),
				limit - kept - start,
				across,
				Shared.Tuning.BAR_LEAST_OFFER * dp,
				given
			);
		}
		if (!row) return;
		// On a narrow screen the last ones stay: copy and paste are in the page of copied texts and in every application.
		while (!tools.isEmpty() && parted(limit - x, tools.size() + ends) < (TOOL_LEAST - ICON) * dp)
			tools.remove(tools.size() > 1 && tools.get(0) == EMOJI_TOOL ? 1 : 0);
		buttons.clear();
		buttons.addAll(tools);
		if (world) buttons.add(first ? 0 : buttons.size(), KEYBOARDS_TOOL);
		if (geared) buttons.add(first ? 0 : buttons.size(), GEAR);
		// The same room between two of them and at both ends, whichever are there.
		float room = Math.max(0, parted(limit - x, buttons.size())),
			at = x + room;
		int ink = look.equals("bare") || look.equals("outline") ? around : colors.ink;
		for (int t : buttons) {
			RectF r = t == GEAR ? gearBox : t == KEYBOARDS_TOOL ? worldBox : made(toolsMade, toolBoxes.size());
			r.set(at - room / 2, top, at + ICON * dp + room / 2, bottom);
			icon(c, t == GEAR ? Icons.SETTINGS : TOOLS[t], r, ink);
			if (r != gearBox && r != worldBox) toolBoxes.add(r);
			at += ICON * dp + room;
		}
	}

	/** The tools the user chose, in their order. */
	private void wanted() {
		for (int i : Tools.order(prefs()))
			if (
				(i != EMOJI_TOOL || !padded()) &&
				(i != GIF_TOOL || (!padded() && Web.shown(prefs()))) &&
				prefs().getBoolean(TOOL_SETTINGS[i], TOOLS_ON.contains(i)) &&
				(wide || place.equals(Stand.THUMBS) || i != HANDS_TOOL)
			) tools.add(i);
	}

	/** The name of the layout as its button writes it; the pencil then has its letters. */
	private String shortName() {
		p.setTypeface(bold);
		p.setTextSize(14 * dp);
		return cut(layout.name, getWidth() * .32f) + "  ▾";
	}

	private float nameWidth() {
		return p.measureText(shortName()) + 22 * dp;
	}

	/** What is left between so many buttons, and at both ends, once each has its sign. */
	private float parted(float wide, int buttons) {
		return (wide - buttons * ICON * dp) / (buttons + 1);
	}

	/** How wide a suggestion is written; the pencil then has its letters. */
	private float tipWidth(String s) {
		Typeface emojis = EmojiStyle.is(s) ? EmojiStyle.of(s) : null;
		p.setTypeface(emojis == null ? face : emojis);
		p.setTextSize(TIP_TEXT * dp);
		return p.measureText(s);
	}

	/** The two ends of the glow, and how it moves: a full turn in seconds, and its strength in percent. */
	private static final int GLOW_FROM = 0xff3f9bff,
		GLOW_TO = 0xffff3c50;
	static final String GLOW_TURN = "glowTurn",
		GLOW_FORCE = "glowForce";
	/** A step each tenth of a second is smooth for so slow a change; it rests a minute after the last touch. */
	private static final int GLOW_STEP_MS = Shared.Tuning.KEYBOARD_GLOW_STEP_MS,
		GLOW_REST_MS = 60000;
	/** When it glows: only while ★ would write a hotstring, blue and still the rest of the time; or always. */
	static final String GLOW_WHEN = "glowWhen";
	private static final float GLOW_IN_MS = Shared.Tuning.KEYBOARD_GLOW_IN_MS;
	/** How far its light goes, in dp: a wide one, then a bright one over it. */
	private static final float[] GLOW_SPREADS = { 12, 5 };
	/** When the text before the cursor became one that ★ completes; 0 while it is not. */
	private long readied;

	/** Tells whether ★ would write a hotstring now. */
	void ready(boolean yes) {
		if (yes != readied > 0) readied = yes ? SystemClock.uptimeMillis() : 0;
	}

	private long touched = SystemClock.uptimeMillis();
	/** When the touch being handled happened, 0 while none is. */
	private long dated;

	/** When what is being handled happened: Android dates each touch, which a busy phone handles later. */
	long moment() {
		return dated == 0 ? SystemClock.uptimeMillis() : dated;
	}

	private boolean glowing;
	private final Runnable glow = new Runnable() {
		public void run() {
			glowing = false;
			if (isShown()) invalidate();
		}
	};

	private String starStyle() {
		return prefs().getString(Dress.STAR, Shared.Defaults.STAR_STYLE);
	}

	/** Where the glow is between its two colors, from 0 to 1 and back. */
	static float turn(long ms, int seconds) {
		return (float) ((1 - Math.cos((2 * Math.PI * (ms % (seconds * 1000L))) / (seconds * 1000L))) / 2);
	}

	/** The star of its key, with what surrounds it. */
	private void star(Canvas c, RectF r, float size, int fill, int ink, String how) {
		float x = r.centerX(),
			y = r.centerY();
		boolean moves = how.startsWith("shift"),
			always = prefs().getString(GLOW_WHEN, Shared.Defaults.GLOW_WHEN).equals("always");
		if ((moves || how.equals("glow")) && (always || readied > 0)) {
			long now = SystemClock.uptimeMillis(),
				since = always ? now : now - readied;
			float risen = always ? 1 : Math.min(1, since / GLOW_IN_MS);
			boolean still = !android.animation.ValueAnimator.areAnimatorsEnabled(),
				live = moves && !still;
			if (still) risen = 1;
			int color = live
				? Palette.mix(GLOW_FROM, GLOW_TO, turn(since, prefs().getInt(GLOW_TURN, Shared.Defaults.GLOW_TURN)))
				: GLOW_FROM;
			float force = (prefs().getInt(GLOW_FORCE, Shared.Defaults.GLOW_FORCE) / 100f) * risen;
			ink = Palette.readable(Palette.mix(ink, Palette.mix(color, Palette.WHITE, .55f), risen), fill, Palette.SIGN);
			for (float spread : GLOW_SPREADS) {
				p.setShadowLayer(spread * dp * (.5f + force / 2), 0, 0, Palette.clear(color, Math.round(255 * force)));
				text(c, "★", x, y, size, r.width(), ink, false);
			}
			p.clearShadowLayer();
			if (how.equals("shift_edge")) outline(c, r, color);
			if ((live || risen < 1) && !calm && !carried && !glowing && now - touched < GLOW_REST_MS) {
				glowing = true;
				hand.postDelayed(glow, GLOW_STEP_MS);
			}
		} else if (how.equals("gradient")) {
			p.setShader(
				new android.graphics.LinearGradient(
					x - size / 3,
					y - size / 3,
					x + size / 3,
					y + size / 3,
					Palette.readable(GLOW_FROM, fill, Palette.SIGN),
					Palette.readable(GLOW_TO, fill, Palette.SIGN),
					android.graphics.Shader.TileMode.CLAMP
				)
			);
			text(c, "★", x, y, size, r.width(), ink, false);
			p.setShader(null);
		} else {
			text(c, "★", x, y, size, r.width(), ink, false);
			if (how.equals("outline")) outline(c, r, ink);
		}
	}

	private void outline(Canvas c, RectF r, int color) {
		float w = 1.2f * dp,
			corner = Math.max(0, Math.min(round, r.height() / 2) - w / 2);
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(w);
		p.setColor(color);
		c.drawRoundRect(r.left + w / 2, r.top + w / 2, r.right - w / 2, r.bottom - w / 2, corner, corner, p);
		p.setStyle(Paint.Style.FILL);
	}

	/** The key that writes a suggestion, at its left: the star, or Space. */
	private void sign(
		Canvas c,
		RectF r,
		boolean starred,
		float side,
		float before,
		boolean part,
		boolean cap,
		boolean light,
		int fill,
		int ink,
		float corner
	) {
		float x = r.left + before + side / 2;
		if (part) {
			c.save();
			c.clipRect(r.left, r.top, r.left + side, r.bottom);
			p.setColor(fill);
			c.drawRoundRect(r, corner, corner, p);
			c.restore();
			p.setColor(Palette.mix(fill, ink, Shared.Tuning.PALETTE_EDGE_OFFER));
			c.drawRect(r.left + side - dp, r.top, r.left + side, r.bottom, p);
		} else if (cap) {
			RectF k = new RectF(x - side / 2, r.centerY() - side / 2, x + side / 2, r.centerY() + side / 2);
			float round = Math.min(corner, side / 4);
			p.setColor(Palette.mix(fill, Palette.BLACK, Shared.Tuning.PALETTE_SHADOW_OFFER));
			c.drawRoundRect(new RectF(k.left, k.top + dp, k.right, k.bottom + dp), round, round, p);
			p.setColor(
				light ? Palette.mix(fill, Palette.ink(fill) == Palette.WHITE ? Palette.BLACK : Palette.WHITE, .4f) : fill
			);
			c.drawRoundRect(k, round, round, p);
			edge(c, k, fill, round);
		}
		if (starred) text(c, "★", x, r.centerY(), TIP_TEXT * dp, side, ink, false);
		else Icons.draw(c, Icons.SPACE, x, r.centerY() - dp, 15 * dp, ink, false);
	}

	/** The digit of a suggestion, from 0: the tenth has 0, except on the function keys. */
	private String digit(int i) {
		return String.valueOf(i + 1 < NUMBERS || chord.equals(FUNCTION) ? i + 1 : 0);
	}

	/** The number of a suggestion, on a small key of its own. */
	private void number(Canvas c, float x, float y, String n) {
		float half = (NUMBER * dp) / 2;
		RectF r = new RectF(x - half, y - half, x + half, y + half);
		p.setColor(colors.special);
		c.drawRoundRect(r, 4 * dp, 4 * dp, p);
		text(c, n, x, y, 12 * dp, r.width(), colors.specialInk, true);
	}

	/** What a suggestion is and what writes it, for a screen reader. */
	private static String spoken(Tip t) {
		if (t.left != null) return "Hotstring : " + t.label + (t.starred() ? ", touche " + t.left : "");
		String kind = t.sure ? "Correction" : "Suggestion";
		return kind + (t.bySpace() ? ", avec Espace : " : " : ") + t.label + (t.byStar() ? ", touche " + t.taker : "");
	}

	private void drawPick(Canvas c, Finger f) {
		float cell = 46 * dp,
			round = 10 * dp;
		RectF b = f.pop;
		p.setColor(colors.ink);
		c.drawRoundRect(b, round, round, p);
		for (int i = 0; i < f.pick.size(); i++) {
			RectF r = new RectF(
				b.left + i * cell + 3 * dp,
				b.top + 3 * dp,
				b.left + (i + 1) * cell - 3 * dp,
				b.bottom - 3 * dp
			);
			if (i == f.at) {
				p.setColor(colors.chosen(colors.ink));
				c.drawRoundRect(r, round, round, p);
			}
			text(
				c,
				layout.show(f.pick.get(i)),
				r.centerX(),
				r.centerY(),
				23 * dp,
				cell - 8 * dp,
				i == f.at ? colors.chosenInk(colors.ink) : colors.onInk,
				false
			);
		}
	}

	/** The sizes of the letters of a big key, in dp: that of the touch, and those around it. */
	private static final int TOUCHED = Shared.Tuning.KEYBOARD_TOUCHED,
		GROUPED = 22,
		SIGNAL = 54,
		AROUND = 14,
		CLOSE = 12;
	/** The share of a key its middle letter takes at most, and how wide a group of letters may be. */
	private static final float MIDDLE = .42f,
		RING = .25f,
		GROUP = .84f;
	/** How much larger the letter that would be written is. */
	private static final float CHOSEN = Shared.Tuning.KEYBOARD_CHOSEN;
	private final float[] spot = new float[2];

	/** The light that goes over the keys for who has one button; null on every other board. */
	private Scan scan;
	/** The suggestions are numbered after all the keys. */
	private static final int TIPS_FROM = 1000;
	/** The width of the line around the suggestions it is on, in dp. */
	private static final float LIT = Shared.Tuning.KEYBOARD_LIT;

	/** Whether one button writes here; it is then pressed. */
	boolean scanned() {
		if (scan == null) return false;
		scan.press();
		return true;
	}

	private void scanning(boolean yes) {
		if (!yes) {
			if (scan != null) scan.stop();
			scan = null;
			return;
		}
		if (scan == null) scan = new Scan(
			prefs(),
			new Scan.Host() {
				public List<List<Integer>> rows() {
					List<List<Integer>> all = new ArrayList<List<Integer>>();
					List<Integer> row = new ArrayList<Integer>();
					if (!shownTools) for (int i = 0; i < tips.size() && i < tipBoxes.size(); i++) row.add(TIPS_FROM + i);
					if (!row.isEmpty()) all.add(row);
					float y = -1;
					for (int i = 0; i < board.keys.size(); i++) {
						if (board.keys.get(i).y != y) all.add((row = new ArrayList<Integer>()));
						y = board.keys.get(i).y;
						row.add(i);
					}
					return all;
				}

				public void press(int what) {
					if (what < TIPS_FROM) KeyboardView.this.press(board.keys.get(what));
					else if (what - TIPS_FROM < drawn.size()) host.takes(drawn.get(what - TIPS_FROM));
				}

				public void lit() {
					invalidate();
				}
			}
		);
	}

	/** The code of the letter the training asks for, or null. */
	private String lit;

	/** Shows where a letter is, on the keys themselves. */
	void light(String code) {
		lit = code;
		forgetDrawings();
		invalidate();
	}

	/** The side a code is seen on, clockwise from the top; -1 for the middle of a key. */
	int sideOf(String code) {
		if (big() != null) for (Board.Key k : board.keys)
			if (k.kind == Board.CHAR) for (int i = 0; i < Big.SIDES.length; i++) if (big().side(k, i).equals(code)) return i;
		return -1;
	}

	/** A big key: its letter in the middle, the others where the finger slides to write them. */
	private void bigKey(Canvas c, Board.Key k, RectF r, int lv, int fill, int ink, boolean hit) {
		Big big = big();
		android.graphics.Path outline = big.outline(k, r, unit, rowH);
		if (outline == null) key(c, r, fill, hit, false, false);
		else if (hit || !look.equals("bare")) {
			boolean line = look.equals("outline") && !hit;
			p.setStyle(line ? Paint.Style.STROKE : Paint.Style.FILL);
			p.setStrokeWidth(1.2f * dp);
			p.setColor(line ? Palette.clear(around, 112) : fill);
			c.drawPath(outline, p);
			if (!line && colors.edge > 0) {
				p.setStyle(Paint.Style.STROKE);
				p.setStrokeWidth(colors.edge * dp);
				p.setColor(colors.edge(fill));
				c.drawPath(outline, p);
			}
			p.setStyle(Paint.Style.FILL);
		}
		String meant = null;
		if (hit) for (Finger f : fingers.values())
			if (f.key == k && f.stroke != null) meant = big.meant(layout, k, f.stroke, lv);
		int quiet = hit ? Palette.readable(ink, fill, Palette.TEXT) : ink == colors.ink ? colors.dim : ink;
		float small = Math.min((big.narrow(k) ? CLOSE : AROUND) * dp, r.height() * RING) * scale;
		for (int i = 0; i < Big.SIDES.length; i++) {
			String code = big.side(k, i),
				v = layout.at(code, lv == 3 ? 2 : lv);
			// The letters of a group are already in the middle.
			if (v == null || (!hit && big.isSeldom(code) && lv < 2 && !code.equals(lit))) continue;
			big.spot(k, i, r, unit, rowH, spot);
			boolean on = code.equals(meant) || code.equals(lit);
			text(
				c,
				shown(v, lv),
				spot[0],
				spot[1],
				on ? small * CHOSEN : small,
				r.width() / 3,
				code.equals(lit) ? colors.mark : on ? ink : quiet,
				on
			);
			if (code.equals(lit)) way(c, k, r, spot[0], spot[1]);
		}
		String v = value(k, lv);
		if (Loops.draws(v)) {
			loops(c, r, v, lv, ink, quiet);
			return;
		}
		// What is drawn takes the place of what says to draw.
		boolean drawn = Pen.draws(v);
		if (v == null || (drawn && inked())) return;
		big.middle(k, r, unit, rowH, spot);
		boolean group = Guess.is(v) || (big.guess && Layout.letter(v));
		int most = Way.is(v) && !drawn ? SIGNAL : group ? GROUPED : TOUCHED;
		float size = Math.min(r.height() * MIDDLE, most * dp) * scale;
		int strong = drawn ? quiet : k.code.equals(lit) ? colors.mark : meant == null || meant.equals(k.code) ? ink : quiet;
		String s = shown(v, lv);
		// A lone letter among groups is written as they are.
		text(c, group ? Hotstrings.upper(s) : s, spot[0], spot[1], size, r.width() * GROUP, strong, group);
	}

	/** A line from the middle of a key toward the letter the training asks for. */
	private void way(Canvas c, Board.Key k, RectF r, float x, float y) {
		big().middle(k, r, unit, rowH, spot);
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeCap(Paint.Cap.ROUND);
		p.setStrokeWidth(3 * dp);
		p.setColor(colors.mark);
		c.drawLine(
			between(spot[0], x, WAY_FROM),
			between(spot[1], y, WAY_FROM),
			between(spot[0], x, WAY_TO),
			between(spot[1], y, WAY_TO),
			p
		);
		p.setStyle(Paint.Style.FILL);
	}

	private static float between(float a, float b, float share) {
		return a + (b - a) * share;
	}

	/** The part of the way that is drawn, between the two letters. */
	private static final float WAY_FROM = .45f,
		WAY_TO = .75f;

	/** A letter of a big key as it is drawn: after a dead key, what it gives. */
	private String shown(String v, int lv) {
		if (Way.is(v) && Chords.ID.equals(layout.big.way)) return Chords.alone(v.substring(1));
		String then = layout.after(dead, v),
			s = layout.show(then == null ? v : then);
		return capitals && lv == 0 && Layout.letter(v) ? Hotstrings.upper(s) : s;
	}

	/** The letters likely to come, set by the host, and how far beyond their key they may reach, as a share of a key. */
	Map<Character, Float> likely = new HashMap<Character, Float>();
	static final int REACH = Shared.Defaults.REACH,
		REACH_MAX = 60;

	/** How much of a key stays empty between Backspace and the letter beside it, in percent. */
	static final String BACK_GAP = "backGap";

	/** Whether a touch falls in the space left empty beside Backspace, which means nothing. */
	private boolean inGap(float x, float y) {
		for (Board.Key k : board.keys) {
			float right = side + k.x * unit,
				top = keysTop + k.y * rowH;
			if (k.freed > 0 && x < right && x >= right - k.freed * unit && y >= top && y < top + k.h * rowH) return true;
		}
		return false;
	}

	/** The key a touch means. In the heart of a key it is always that key; near an edge, the likelier letter wins. */
	private Board.Key find(float x, float y) {
		if (big() != null) return nearest(x, y);
		if (inGap(x, y)) return null;
		Board.Key middle = aims.ready() && !still ? middle(x, y) : null;
		if (middle != null) return middle;
		Board.Key near = nearest(x, y);
		int reach = walk.reach(prefs().getInt("reach", Shared.Defaults.REACH));
		if (near == null || still || reach == 0 || near.kind != Board.CHAR || likely.isEmpty()) return near;
		Board.Key best = near;
		float most = Float.NEGATIVE_INFINITY,
			spread = reach / 100f;
		for (Board.Key k : board.keys) {
			if (k.kind != Board.CHAR) continue;
			float[] m = aims.shift(k);
			float dx = (x - side) / unit - k.x - k.w / 2 - m[0],
				dy = (y - keysTop - (k.y + k.h / 2 + m[1]) * rowH) / unit,
				far = dx * dx + dy * dy;
			if (k == near && far < HEART * HEART) return near;
			String v = value(k, level());
			float p = v == null || v.length() != 1 || !Layout.letter(v) ? SIGN : RARE + chance(v);
			float score = -far / (2 * spread * spread) + (float) Math.log(p);
			if (score > most) {
				most = score;
				best = k;
			}
		}
		return best;
	}

	/**
	 * The middle of a key that no prediction can take, in key widths from its center; the chance given to a letter no word
	 * expects; and that of a sign, which no word tells anything about. Measured on sentences typed with inexact touches.
	 */
	private static final float HEART = .25f,
		RARE = .001f,
		SIGN = .03f;

	private float chance(String letter) {
		Float p = likely.get(Hotstrings.lower(letter).charAt(0));
		return p == null ? 0 : p;
	}

	/** The key whose drawn middle is there: wherever the areas go, it stays its own. */
	private Board.Key middle(float x, float y) {
		for (Board.Key k : board.keys) {
			float dx = (x - side) / unit - k.x - k.w / 2,
				dy = (y - keysTop - (k.y + k.h / 2) * rowH) / unit;
			if (dx * dx + dy * dy < HEART * HEART) return k;
		}
		return null;
	}

	List<Board.Key> placed() {
		return board.keys;
	}

	/** Every key, as it is drawn and as it is touched. */
	List<AimsPicture.Area> areas() {
		List<AimsPicture.Area> l = new ArrayList<AimsPicture.Area>();
		if (board != null) for (Board.Key k : board.keys) {
			RectF r = new RectF();
			box(k, r);
			l.add(new AimsPicture.Area(r, aims.shift(k), k.kind == Board.CHAR ? aims.spot(k.code) : null, unit, rowH));
		}
		return l;
	}

	private Board.Key nearest(float x, float y) {
		Board.Key best = null;
		float d = 1e9f;
		RectF r = new RectF();
		Big big = big();
		for (Board.Key k : board.keys) {
			box(k, r);
			if (!still && big == null) r.offset(aims.shift(k)[0] * unit, aims.shift(k)[1] * rowH);
			float q = big == null ? Aims.away(r, x, y) : big.away(k, r, unit, rowH, x, y);
			if (big != null) q *= q;
			if (q < d) {
				d = q;
				best = k;
			}
		}
		return d < 26 * dp * 26 * dp ? best : null;
	}

	/** What the hand and the ear get for a key. */
	final Feel feel;
	final Walk walk;

	@Override
	protected void onWindowVisibilityChanged(int seen) {
		super.onWindowVisibilityChanged(seen);
		walk.read(seen == VISIBLE && !still && prefs().getBoolean(Walk.ON, Shared.Defaults.WALK));
	}

	void buzz(int kind) {
		feel.at(kind == HapticFeedbackConstants.LONG_PRESS ? Feel.Touch.HOLD : Feel.Touch.LETTER);
	}

	/** A picture of the keyboard for the app's page: a tap on a key asks to change it. */
	void preview(Mode shown) {
		this.shown = shown;
		still = true;
	}

	@Override
	public boolean dispatchTouchEvent(MotionEvent e) {
		dated = e.getEventTime();
		try {
			return super.dispatchTouchEvent(e);
		} finally {
			dated = 0;
		}
	}

	@Override
	public boolean onTouchEvent(MotionEvent e) {
		if (still) {
			if (e.getActionMasked() == MotionEvent.ACTION_UP && board != null) {
				Board.Key k = find(e.getX(), e.getY());
				if (k != null && k.kind == Board.CHAR) host.edit(k.code);
				else if (onBar(e.getY())) host.list();
			}
			return true;
		}
		int i = e.getActionIndex(),
			id = e.getPointerId(i);
		switch (e.getActionMasked()) {
			case MotionEvent.ACTION_DOWN:
			case MotionEvent.ACTION_POINTER_DOWN:
				if (Palm.refuses(prefs(), e, i, getWidth(), getResources().getDisplayMetrics())) break;
				down(id, e.getX(i), e.getY(i));
				break;
			case MotionEvent.ACTION_MOVE: {
				// A finger never keeps still: most of its moves change nothing on the screen.
				boolean buttons = shownTools;
				for (int j = 0; j < e.getPointerCount(); j++) sweep(e.getPointerId(j), e.getX(j));
				boolean seen = buttons != shownTools;
				for (int j = 0; j < e.getPointerCount(); j++) {
					Finger f = fingers.get(e.getPointerId(j));
					if (f == null) continue;
					// What is no finger, from the size of the touch, is let go.
					if (Palm.refuses(prefs(), e, j, getWidth(), getResources().getDisplayMetrics())) {
						drop(e.getPointerId(j));
						seen = true;
						continue;
					}
					int at = f.at,
						swipe = f.swipe;
					boolean done = f.done;
					if (draw(f, e, j)) {
						seen = true;
						continue;
					}
					slide(f, e.getX(j), e.getY(j));
					// On a big key the letter that is meant follows the slide, and the one that is drawn grows with it.
					seen |= at != f.at || done != f.done || swipe != f.swipe || f.stroke != null;
				}
				if (seen) invalidate();
				return true;
			}
			case MotionEvent.ACTION_UP:
			case MotionEvent.ACTION_POINTER_UP:
				if (Palm.takenBack(e)) drop(id);
				else ends(fingers.get(id), e, i);
				up(id);
				break;
			case MotionEvent.ACTION_CANCEL:
				stop();
				break;
			default:
				break;
		}
		invalidate();
		return true;
	}

	/** Where a finger leaves is part of what it did: a slow phone gives no move for the end of a quick slide. */
	private void ends(Finger f, MotionEvent e, int at) {
		if (f == null) return;
		if (f.stroke != null) f.stroke.to(e.getX(at), e.getY(at));
		else if (!draw(f, e, at)) slide(f, e.getX(at), e.getY(at));
	}

	/** The layer a finger held is again that of before it. */
	private void left(Finger f) {
		if (f.key.kind == Board.SHIFT) {
			shift = (int) f.y;
			byHand = f.by;
		} else alt = (int) f.y;
	}

	/** Forgets a finger that was a palm: its key is not written. */
	private void drop(int id) {
		Finger f = fingers.remove(id);
		if (f == null) return;
		if (f.layered || layer.holds(id)) layer.stop();
		hand.removeCallbacks(f.hold);
		hand.removeCallbacks(repeat);
		repeat = null;
		if (f.signs && sym) turn();
		if (f.inside) left(f);
		if (group.remove(f)) flush();
		// Those that landed after it on big keys no longer wait for it.
		if (line.remove(f)) while (!line.isEmpty() && line.get(0).waits) fire(line.get(0));
		rests();
	}

	void stop() {
		release(false);
		layer.stop();
		// Asked only on the page of the signs: a field that closes makes no object for it.
		if (sym) for (Finger f : fingers.values()) if (f.signs) turn();
		swept = Float.NaN;
		group.clear();
		for (Finger f : fingers.values()) hand.removeCallbacks(f.hold);
		fingers.clear();
		line.clear();
		rests();
		if (scan != null) scan.stop();
		if (ink != null) ink.dry();
		if (layout != null && layout.big != null) layout.big.turns.save(prefs());
		motion.stop();
		hand.removeCallbacks(repeat);
		invalidate();
	}

	/** Repeats this while its finger stays; one at a time, so that a second finger never leaves the first one's behind. */
	private void again(Runnable what) {
		hand.removeCallbacks(repeat);
		repeat = what;
		hand.postDelayed(repeat, 400);
	}

	/** What the suggestion drawn under this point writes, even when others were found since; null elsewhere. */
	private String offered(float x, float y) {
		for (int i = 0; i < tipBoxes.size(); i++) if (tipBoxes.get(i).contains(x, y)) return drawn.get(i).label;
		return null;
	}

	/** Where the finger that may slide over the suggestions landed; not a number when none may. */
	private float swept = Float.NaN;

	/** A finger that slides over the suggestions brings the buttons of the bar, or puts them away. */
	private void sweep(int id, float x) {
		if (id != presser || Float.isNaN(swept) || Math.abs(x - swept) < SWIPE_DP * dp) return;
		swept = Float.NaN;
		release(false);
		shownTools = !shownTools;
	}

	private void down(int id, float x, float y) {
		touched = SystemClock.uptimeMillis();
		if (board == null) return;
		if (scan != null && !onBar(y)) {
			buzz(HapticFeedbackConstants.KEYBOARD_TAP);
			scan.press();
			return;
		}
		release(true);
		// A word is drawn by one finger: the next one ends it.
		for (Finger o : fingers.values()) if (o.draws) drew(o);
		Board.Key next = big() == null || onBar(y) ? null : find(x, y);
		boolean overlaps = next != null && (next.kind == Board.CHAR || next.kind == Board.SPACE);
		// The letter another finger still holds is written first and changes the suggestions: the one that was seen is kept.
		String offer = offered(x, y);
		if (join(id, x, y)) {
			layer.forget();
			return;
		}
		flush();
		if (taken(id, x, y)) return;
		// Fast typing: a second finger ends the key the first one still holds. On big keys the first one may still slide: the
		// second then waits for it.
		if (!overlaps) {
			for (Finger o : new ArrayList<Finger>(line)) fire(o);
			for (Finger o : fingers.values()) if (!o.done && !o.inside && o.pick == null && ordered(o.key.kind)) fire(o);
		}
		if (onBar(y) && !meantKey(x, y)) {
			buzz(HapticFeedbackConstants.KEYBOARD_TAP);
			presser = id;
			swept = Float.NaN;
			if (keysBox.contains(x, y)) {
				host.raise();
				return;
			}
			if (hideBox.contains(x, y)) {
				host.tool(HIDE_TOOL);
				return;
			}
			if (quietBox.contains(x, y)) {
				host.act(QUIET);
				return;
			}
			if (worldBox.contains(x, y)) {
				host.tool(KEYBOARDS_TOOL);
				return;
			}
			if (moreBox.contains(x, y)) {
				shownTools = !shownTools;
				return;
			}
			if (gifBox.contains(x, y)) {
				host.tool(GIF_TOOL);
				return;
			}
			if (emojiBox.contains(x, y)) {
				host.tool(EMOJI_TOOL);
				return;
			}
			if (nameBox.contains(x, y)) host.list();
			else if (gearBox.contains(x, y)) host.settings();
			else if (offer != null) {
				for (Tip t : tips)
					if (t.label.equals(offer)) {
						// Written once the finger leaves: it may still slide, for the buttons.
						pressed = t;
						swept = x;
						if (t.held != null) hand.postDelayed(longer, prefs().getInt("hold", Shared.Defaults.HOLD));
						break;
					}
				return;
			}
			for (int i = 0; i < toolBoxes.size(); i++) if (toolBoxes.get(i).contains(x, y)) {
				host.tool(tools.get(i));
				return;
			}
			if (!tips.isEmpty()) swept = x;
			return;
		}
		if (alone) return;
		final Finger f = new Finger();
		f.key = find(x, y);
		f.x = f.sx = x;
		f.y = f.sy = y;
		f.at0 = moment();
		if (f.key == null) return;
		fingers.put(id, f);
		if (big() != null && types(f)) {
			line.add(f);
			host.rests(true);
			if (f.key.kind == Board.CHAR) f.stroke = new Stroke(x, y, slides());
			if (drawnOn(f.key, level())) {
				f.inks = true;
				if (ink == null) ink = new Ink(dp);
				// The letter goes on: its end must not come under the finger. A letter of the other set ends here, with its line.
				host.value(value(f.key, level()));
				ink.begin(x, y);
			}
			if (Loops.draws(value(f.key, level()))) {
				RectF r = new RectF();
				box(f.key, r);
				f.loop = new Loop(r.centerX(), r.centerY(), rest(r), x, y);
				f.round = new android.graphics.Path();
				f.round.moveTo(x, y);
			}
		}
		if (drawable && big() == null && f.key.kind == Board.CHAR && fingers.size() == 1 && dead == null) {
			f.tx = new float[TRACE];
			f.ty = new float[TRACE];
			f.went(x, y);
		}
		final int kind = f.key.kind;
		feel.at(Feel.Touch.of(kind));
		if (big() == null && !still && !sym && !padded() && instead(f.key) == null && alt == 0) {
			if (layer.begins(id, f.key, prefs())) {
				holder = f;
				return;
			}
		}
		if (
			(kind == Board.SHIFT || kind == Board.ALT) &&
			prefs().getBoolean("momentary", Shared.Defaults.MOMENTARY) &&
			(kind == Board.SHIFT ? shift : alt) != 2
		) {
			f.inside = true;
			f.typed = 0;
			if (kind == Board.SHIFT) {
				f.y = shift;
				f.by = byHand;
				shift = 1;
				byHand = true;
			} else {
				f.y = alt;
				alt = 1;
			}
			return;
		}
		final String other = instead(f.key);
		if (other != null) {
			f.done = true;
			layered(other);
			if (Layers.repeats(other)) {
				again(
					new Runnable() {
						int n;

						public void run() {
							layered(other);
							hand.postDelayed(this, ++n > 12 ? 35 : 75);
						}
					}
				);
			}
		} else if (repeats(kind)) {
			f.done = true;
			beside(f);
			f.erases = kind == Board.BACK && prefs().getBoolean(Eraser.SLIDE, Shared.Defaults.BACK_SLIDE);
			if (f.erases) host.lands();
			again(kind);
			again(
				new Runnable() {
					int n;

					public void run() {
						boolean word = Eraser.words(prefs(), kind, n);
						if (word) feel.at(Feel.Touch.STEP);
						again(word ? Board.WORD : kind);
						hand.postDelayed(this, Eraser.wait(prefs(), kind, ++n));
					}
				}
			);
		} else if (kind == Board.SHIFT) {
			f.hold = new Runnable() {
				public void run() {
					if (!host.cased(true)) return;
					f.done = true;
					buzz(HapticFeedbackConstants.LONG_PRESS);
					invalidate();
				}
			};
			hand.postDelayed(f.hold, prefs().getInt("hold", Shared.Defaults.HOLD));
		} else if (kind == Board.ENTER && enter.lineHeld) {
			f.hold = new Runnable() {
				public void run() {
					f.done = true;
					buzz(HapticFeedbackConstants.LONG_PRESS);
					host.act("newline");
				}
			};
			hand.postDelayed(f.hold, prefs().getInt("hold", Shared.Defaults.HOLD));
		} else if (kind == Board.PAGE) {
			// The modes of the keyboard, for who hides the button of the bar that opens them too.
			f.hold = new Runnable() {
				public void run() {
					if (f.signs) return;
					f.done = true;
					buzz(HapticFeedbackConstants.LONG_PRESS);
					host.act("stand");
				}
			};
			hand.postDelayed(f.hold, prefs().getInt("hold", Shared.Defaults.HOLD));
		} else if (kind == Board.CHAR || kind == Board.TEXT || kind == Board.GLOBE) {
			f.hold = new Runnable() {
				public void run() {
					hold(f);
					invalidate();
				}
			};
			hand.postDelayed(f.hold, prefs().getInt("hold", Shared.Defaults.HOLD));
		}
	}

	/** Whether the layer under the thumb takes a finger that lands. */
	private boolean taken(int id, float x, float y) {
		if (still || alone) return false;
		boolean bar = onBar(y) && !meantKey(x, y);
		if (bar) {
			// The bar works over an open layer; before, the key that was held only writes.
			if (layer.open().equals(LayerTouch.NONE)) layer.forget();
			else if (holder != null) holder.done = true;
			return false;
		}
		Board.Key k = find(x, y);
		if (k == null) return false;
		Finger f = new Finger();
		f.key = k;
		f.x = f.sx = x;
		f.y = f.sy = y;
		f.at0 = touched;
		f.layered = f.done = true;
		// The layer may play it at once, where it fell.
		fingers.put(id, f);
		if (!layer.takes(id, k)) {
			fingers.remove(id);
			return false;
		}
		feel.at(Feel.Touch.of(k.kind));
		return true;
	}

	/** A layer opened or closed under the thumb. */
	private void layered() {
		boolean open = !layer.open().equals(LayerTouch.NONE);
		if (open) {
			if (holder != null) holder.done = true;
			deeds.fresh();
			buzz(HapticFeedbackConstants.LONG_PRESS);
		}
		if (sym != layer.open().equals(LayerTouch.SIGNS)) turn();
		forgetDrawings();
		invalidate();
	}

	/** The usual work of a key under a layer, again while its finger stays for those that repeat. */
	private void usual(Board.Key k, Finger at) {
		final int kind = k.kind;
		if (!repeats(kind)) {
			Finger f = new Finger();
			f.key = k;
			f.sx = at.sx;
			f.sy = at.sy;
			fire(f);
			return;
		}
		again(kind);
		again(
			new Runnable() {
				int n;

				public void run() {
					again(kind);
					hand.postDelayed(this, Eraser.wait(prefs(), kind, ++n));
				}
			}
		);
	}

	/** What a key does before the one pressed next, in the order of the fingers: Shift counts for the letter that overlaps it. */
	private static boolean ordered(int kind) {
		return (
			kind == Board.CHAR ||
			kind == Board.TEXT ||
			kind == Board.SPACE ||
			kind == Board.SHIFT ||
			kind == Board.STAR ||
			kind == Board.ENTER
		);
	}

	private static boolean types(Finger f) {
		return (
			!f.done && f.pick == null && (f.key.kind == Board.CHAR || f.key.kind == Board.TEXT || f.key.kind == Board.SPACE)
		);
	}

	/** Adds a finger that lands with the others; the keys wait until the gesture is known. */
	private boolean join(int id, float x, float y) {
		if (
			onBar(y) ||
			big() != null ||
			fingers.isEmpty() ||
			group.size() >= Gestes.MOST ||
			(group.isEmpty() && fingers.size() > 1) ||
			!Gestes.any(prefs())
		) return false;
		for (Finger o : fingers.values())
			if (!types(o) || o.moved || o.swipe != 0 || moment() - o.at0 > TOGETHER_MS) return false;
		Finger f = new Finger();
		f.key = find(x, y);
		if (f.key == null || !types(f)) return false;
		f.x = f.sx = x;
		f.y = f.sy = y;
		f.at0 = moment();
		for (Finger o : fingers.values()) {
			hand.removeCallbacks(o.hold);
			if (!group.contains(o)) group.add(o);
		}
		fingers.put(id, f);
		group.add(f);
		buzz(HapticFeedbackConstants.KEYBOARD_TAP);
		return true;
	}

	/** The fingers that write on big keys, in the order they landed: their letters are written in that order. */
	private final List<Finger> line = new ArrayList<Finger>();
	/** How far a finger goes for a slide, in percent of the smaller side of a big key: farther, a hurried touch slides less. */
	static final String SLIDES = "bigSlide";

	private float slides() {
		return (prefs().getInt(SLIDES, Shared.Defaults.BIG_SLIDE) / 100f) * Math.min(unit, rowH);
	}

	/** The keys pressed together are one signal, once the last finger lifts. */
	private void chord() {
		StringBuilder all = new StringBuilder();
		for (Finger o : line) {
			if (!o.waits) return;
			String v = value(o, 0);
			if (Way.is(v)) all.append(v.substring(1));
		}
		boolean space = all.length() == 0;
		for (Finger o : new ArrayList<Finger>(line)) {
			if (space) fire(o);
			else o.done = true;
		}
		line.clear();
		if (!space) host.value(Way.value(all.toString()));
	}

	/** A finger lifted: it writes once those that landed before have. */
	private void lineUp(Finger f) {
		f.waits = true;
		if (Way.together(big().way)) {
			chord();
			return;
		}
		while (!line.isEmpty() && line.get(0).waits) fire(line.get(0));
	}

	/** It was typing: every key in the order the fingers landed. */
	private void flush() {
		List<Finger> l = new ArrayList<Finger>(group);
		group.clear();
		for (Finger f : l) fire(f);
	}

	private void swiped() {
		String move = null;
		float far = SWIPE_DP * dp;
		for (Finger f : group) {
			String m = Gestes.move(f.x - f.sx, f.y - f.sy, far);
			if (m == null || (move != null && !move.equals(m))) return;
			move = m;
		}
		gesture(move);
	}

	private void lifted(Finger f) {
		f.end = moment();
		long first = Long.MAX_VALUE,
			start = Long.MAX_VALUE;
		for (Finger o : group) {
			if (o.end == 0) return;
			first = Math.min(first, o.end);
			start = Math.min(start, o.at0);
		}
		if (
			f.end - start < TAP_MS &&
			f.end - first < LIFT_MS &&
			!Gestes.action(prefs(), group.size(), Gestes.TAP).equals(Gestes.NONE)
		) gesture(Gestes.TAP);
		else flush();
	}

	private void gesture(String move) {
		String a = Gestes.action(prefs(), group.size(), move);
		for (Finger f : group) f.done = true;
		group.clear();
		if (!a.equals(Gestes.NONE)) {
			buzz(HapticFeedbackConstants.LONG_PRESS);
			host.act(a);
		}
	}

	/** The keys that act again while they are held. */
	private static boolean repeats(int kind) {
		return (
			kind == Board.BACK ||
			kind == Board.WORD ||
			kind == Board.LEFT ||
			kind == Board.RIGHT ||
			kind == Board.DELETE ||
			kind == Board.DELETE_WORD ||
			kind == Board.ARROW_UP ||
			kind == Board.ARROW_DOWN ||
			kind == Board.WORD_LEFT ||
			kind == Board.WORD_RIGHT
		);
	}

	private void again(int kind) {
		if (kind == Board.WORD) {
			dead = null;
			host.word();
		} else if (kind == Board.BACK) {
			if (big() != null) big().turns.drop();
			if (dead != null) dead = null;
			else host.back();
		} else if (kind == Board.LEFT || kind == Board.RIGHT) host.move(kind == Board.LEFT ? -1 : 1);
		else host.act(
			kind == Board.DELETE
				? "delete"
				: kind == Board.DELETE_WORD
					? "deleteword"
					: kind == Board.ARROW_UP
						? "lineup"
						: kind == Board.ARROW_DOWN
							? "linedown"
							: Bottom.id(kind)
		);
		invalidate();
	}

	/** Writes what was picked over this key: whole when the key itself writes a text. */
	private void gives(Board.Key k, String v) {
		if (k.label != null) host.paste(v);
		else host.picked(v);
	}

	/** What a key writes, then what a long press on it offers. */
	private Set<String> held(Board.Key k) {
		Set<String> s = new LinkedHashSet<String>();
		String now = value(k, level());
		// A long press is a signal of its own there.
		if (Way.is(now)) return s;
		boolean group = Guess.is(now);
		// Held, a group gives each of its letters for certain.
		if (group) for (String letter : Guess.letters(now)) s.add(letter);
		s.addAll(Held.signs(prefs(), layout, k.kind == Board.CHAR ? k.code : null, group ? null : now));
		String over = over(k);
		if (over != null) s.add(over);
		if (k.kind == Board.TEXT) s.addAll(FieldKeys.more(k.code, padded() ? pad : null));
		return s;
	}

	private void hold(Finger f) {
		if (f.done) return;
		Set<String> s = held(f.key);
		if (s.size() < 2) return;
		f.pick = HeldUses.sorted(prefs(), s);
		String over = over(f.key);
		// What the key shows is what the finger finds first.
		if (over != null) {
			f.pick.remove(over);
			f.pick.add(1, over);
		}
		f.at = 1;
		float cell = 46 * dp,
			w = cell * f.pick.size(),
			max = getWidth() - 4 * dp;
		while (w > max) {
			f.pick.remove(f.pick.size() - 1);
			w -= cell;
		}
		RectF r = new RectF();
		box(f.key, r);
		float x = Math.max(2 * dp, Math.min(getWidth() - 2 * dp - w, r.centerX() - cell * 1.5f)),
			y = Math.max(0, r.top - 58 * dp);
		f.pop = new RectF(x, y, x + w, y + 54 * dp);
		f.x = f.pop.left + cell * 1.5f - r.centerX();
		buzz(HapticFeedbackConstants.LONG_PRESS);
	}

	private void slide(Finger f, float x, float y) {
		if (f.layered) return;
		if (group.contains(f)) {
			f.x = x;
			f.y = y;
			swiped();
			return;
		}
		if (f.stroke != null && f.pick == null) {
			f.stroke.to(x, y);
			if (f.inks) ink.to(x, y);
			if (f.loop != null) loop(f, x, y);
			if (f.stroke.left()) hand.removeCallbacks(f.hold);
		} else if (f.pick != null) f.at = Math.max(
			0,
			Math.min(f.pick.size() - 1, (int) ((x + f.x - f.pop.left) / (46 * dp)))
		);
		else if (f.erases) erase(f, x);
		else if (f.key.kind == Board.CHAR && !f.done && alone(f, x, y)) return;
		else if (
			f.key.kind == Board.CHAR && !f.done && (over(f.key) != null || prefs().getBoolean("swipe", Shared.Defaults.SWIPE))
		) {
			boolean moved = Math.abs(y - f.y) > rowH * (float) Shared.Tuning.OVER_RISE;
			f.swipe = moved ? Over.slide(y < f.y, over(f.key) != null, value(f.key, Over.ALTGR) != null) : 0;
			if (f.swipe != 0) {
				hand.removeCallbacks(f.hold);
				if (f == holder) layer.forget();
			}
		} else if (f.key.kind == Board.SPACE && prefs().getBoolean("glide", Shared.Defaults.GLIDE)) glide(f, x, y);
		else if (f.signs || f.key.kind == Board.PAGE) signs(f, x, y);
	}

	/** Whether a slide on Space also changes of line, selects with Shift and follows the speed of the finger. */
	static final String GLIDE_FAR = "glideFar";
	/** How far the finger slides on Space for one letter, for the first one, and for one line, in dp. */
	private static final int LETTER_DP = Shared.Tuning.KEYBOARD_LETTER_DP,
		FIRST_DP = 22,
		LINE_DP = 28;
	/** The speed under which each step is one letter, what adds one more to it, in dp by millisecond, and the most of them. */
	private static final float CALM = .5f,
		HURRIED = .25f;
	private static final int MOST_LETTERS = Shared.Tuning.KEYBOARD_MOST_LETTERS;

	/** A finger slides on Space: the cursor follows it, letter by letter, then line by line. */
	private void glide(Finger f, float x, float y) {
		boolean far = prefs().getBoolean(GLIDE_FAR, Shared.Defaults.GLIDE_FAR);
		int letters = f.moved || Math.abs(x - f.x) > FIRST_DP * dp ? (int) ((x - f.x) / (LETTER_DP * dp)) : 0,
			lines = far && letters == 0 ? (int) ((y - f.y) / (LINE_DP * dp)) : 0;
		if (letters == 0 && lines == 0) return;
		if (f == holder && layer.isHeld() && !layer.slides()) return;
		if (!f.moved) {
			f.moved = true;
			f.selects = far && held();
			f.step = f.at0;
		}
		// What the finger drifts on one side is forgotten as soon as it goes on along the other.
		f.x = lines == 0 ? f.x + letters * LETTER_DP * dp : x;
		f.y = lines == 0 ? y : f.y + lines * LINE_DP * dp;
		int by = far ? letters * hurried(Math.abs(letters) * LETTER_DP, moment() - f.step) : letters;
		f.step = moment();
		if (!f.selects) {
			if (by != 0) host.move(by);
			for (int i = Math.abs(lines); i > 0; i--) host.act(lines < 0 ? "lineup" : "linedown");
			return;
		}
		String way = lines == 0 ? (by < 0 ? "selectleft" : "selectright") : lines < 0 ? "selectup" : "selectdown";
		for (int i = Math.abs(by) + Math.abs(lines); i > 0; i--) host.act(way);
	}

	/** How many letters one step is worth, for a finger that went so many dp in so many milliseconds. */
	static int hurried(int far, long ms) {
		if (ms <= 0) return 1;
		return Math.min(MOST_LETTERS, 1 + (int) (Math.max(0, (float) far / ms - CALM) / HURRIED));
	}

	/** Whether a finger may slide from ?123 to a sign. */
	static final String SIGN_SLIDE = "signSlide";

	/** A finger slides from ?123: the signs show at once, and the one it lifts from is written. */
	private void signs(Finger f, float x, float y) {
		if (!f.signs) {
			if (sym || padded() || fingers.size() > 1 || !prefs().getBoolean(SIGN_SLIDE, Shared.Defaults.SIGN_SLIDE)) return;
			RectF r = new RectF();
			box(f.key, r);
			if (r.contains(x, y)) return;
			f.signs = true;
			turn();
			feel.at(Feel.Touch.STEP);
		}
		Board.Key k = find(x, y);
		// Between the keys, the last one stays: the finger only leaves it for another.
		if (k == null || k == f.key) return;
		f.key = k;
		f.sx = x;
		f.sy = y;
		invalidate();
	}

	/** A finger slides from Backspace: one word more or less at each step, and no more letters by themselves. */
	private void erase(Finger f, float x) {
		int words = Math.max(0, (int) ((f.sx - x) / (Eraser.STEP * dp)));
		if (words == f.words) return;
		hand.removeCallbacks(repeat);
		f.words = words;
		feel.at(Feel.Touch.STEP);
		host.slides(words);
	}

	/** Follows a finger that may draw a word; whether it does. */
	private boolean draw(Finger f, MotionEvent e, int at) {
		if (f.stroke != null) {
			// A circle drawn in two frames would else be a line.
			for (int h = 0; h < e.getHistorySize(); h++) {
				f.stroke.to(e.getHistoricalX(at, h), e.getHistoricalY(at, h));
				if (f.inks) ink.to(e.getHistoricalX(at, h), e.getHistoricalY(at, h));
				if (f.loop != null) loop(f, e.getHistoricalX(at, h), e.getHistoricalY(at, h));
			}
			return false;
		}
		if (f.tx == null || f.done || f.pick != null || group.contains(f)) return false;
		// What the finger did since the last frame: without it, a fast trace would cut its corners.
		for (int h = 0; h < e.getHistorySize(); h++) f.went(e.getHistoricalX(at, h), e.getHistoricalY(at, h));
		float x = e.getX(at),
			y = e.getY(at);
		f.went(x, y);
		if (!f.draws && (Math.abs(x - f.sx) > LEFT * unit || Math.abs(y - f.sy) > LEFT * rowH)) {
			f.draws = f.moved = true;
			if (f == holder) layer.forget();
			hand.removeCallbacks(f.hold);
		}
		return f.draws;
	}

	/** The word is drawn. */
	private void drew(Finger f) {
		if (f.done) return;
		f.done = true;
		float[] x = new float[f.tn],
			y = new float[f.tn];
		String over = over(f.key);
		if (over != null) {
			for (int i = 0; i < f.tn; i++) {
				x[i] = (f.tx[i] - f.sx) / unit;
				y[i] = (f.ty[i] - f.sy) / rowH;
			}
			if (Over.rises(f.key.code, x, y)) {
				gives(f.key, over);
				return;
			}
		}
		for (int i = 0; i < f.tn; i++) {
			x[i] = (f.tx[i] - side) / unit;
			y[i] = (f.ty[i] - keysTop) / unit;
		}
		final Map<Character, float[]> middles = new HashMap<Character, float[]>();
		for (Board.Key k : board.keys) {
			String v = k.kind == Board.CHAR ? layout.at(k.code, 0) : null;
			if (v == null || v.length() != 1 || !Character.isLetter(v.charAt(0))) continue;
			// Where this user touches the key, once it is known.
			float[] m = aims.shift(k);
			middles.put(v.charAt(0), new float[] { k.x + k.w / 2 + m[0], ((k.y + k.h / 2 + m[1]) * rowH) / unit });
		}
		host.drew(
			x,
			y,
			f.tn,
			new Glide.Keys() {
				public float[] of(char letter) {
					return middles.get(letter);
				}
			}
		);
	}

	/** The letter a finger draws on a board made for it, until it is read; null until one does. */
	private Ink ink;

	private boolean drawnOn(Board.Key k, int lv) {
		return k.kind == Board.CHAR && big() != null && Pen.draws(value(k, lv));
	}

	private boolean inked() {
		return ink != null && ink.wet();
	}

	/** The letter drawn was read, or let go. */
	void dry() {
		if (ink != null) ink.dry();
		invalidate();
	}

	// ----- Loops around a circle -----

	/** The letter the training asks for, whose loop is drawn; null elsewhere. */
	private String asked;

	void ask(String letter) {
		asked = letter;
		recorded.clear();
		invalidate();
	}

	/** The radius of the circle where the finger rests. */
	private float rest(RectF r) {
		return (Math.min(r.width(), r.height()) / 2) * (prefs().getInt(Loop.REST, Shared.Defaults.LOOP_REST) / 100f);
	}

	private LoopFace face(RectF r) {
		return new LoopFace(r.centerX(), r.centerY(), Math.min(r.width(), r.height()) / 2, rest(r));
	}

	private LoopFace.Pen pen(final Canvas c) {
		return new LoopFace.Pen() {
			public void text(String s, float x, float y, float size, int color, boolean bold) {
				KeyboardView.this.text(c, s, x, y, size, 2 * size, color, bold);
			}
		};
	}

	/** Follows the finger; each loop that ends writes at once, while the finger goes on. */
	private void loop(Finger f, float x, float y) {
		int[] ended = f.loop.to(x, y);
		f.round.lineTo(x, y);
		if (ended.length == 0) return;
		f.round.rewind();
		f.round.moveTo(x, y);
		// The key of the signs is let go by the first of them: each asks for the layer anew.
		for (int i : ended) host.value(Loops.ended(value(f.key, level()), i));
	}

	/** The circle, its letters, and the loop to learn. */
	private void loops(Canvas c, RectF r, String v, int lv, int ink, int quiet) {
		LoopFace face = face(r);
		face.lines(c, p, Palette.clear(quiet, FAINT), dp);
		boolean big = capitals && lv == 0;
		face.letters(v, big, scale, ink, quiet, pen(c));
		int loop = asked == null || lv > 1 ? Loop.NONE : Loops.of(asked);
		if (loop == Loop.NONE) return;
		p.setColor(colors.mark);
		p.setStrokeWidth(3 * dp);
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeCap(Paint.Cap.ROUND);
		c.drawPath(face.way(loop), p);
		p.setStyle(Paint.Style.FILL);
		face.chosen(c, p, v, loop, big, colors.mark, colors.key, 2 * dp, pen(c));
	}

	/** What the lines between the sides keep of their color. */
	private static final int FAINT = Shared.Tuning.KEYBOARD_FAINT;

	/** The line of a finger and the letter it would write now. */
	private void looping(Canvas c, Finger f, int lv) {
		RectF r = new RectF();
		box(f.key, r);
		pen();
		p.setColor(Palette.clear(colors.mark, SEEN));
		c.drawPath(f.round, p);
		p.setStyle(Paint.Style.FILL);
		String v = value(f.key, lv);
		int loop = f.loop.now();
		if (loop != Loop.NONE && Loops.draws(v)) face(r).chosen(
			c,
			p,
			v,
			loop,
			capitals && lv == 0,
			colors.mark,
			colors.key,
			2 * dp,
			pen(c)
		);
	}

	/** Round lines as wide as a finger draws them. */
	private void pen() {
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeCap(Paint.Cap.ROUND);
		p.setStrokeJoin(Paint.Join.ROUND);
		p.setStrokeWidth(INK * dp);
	}

	private void trace(Canvas c, Finger f) {
		pen();
		// The letters stay readable under it.
		p.setColor(Palette.clear(Palette.readable(colors.accent, colors.key, Palette.SIGN), SEEN));
		c.drawPath(f.line, p);
		p.setStyle(Paint.Style.FILL);
	}

	/** Does the action the user gave to this move of one finger from a letter, which is then not written. */
	private boolean alone(Finger f, float x, float y) {
		String move = Gestes.move(x - f.sx, y - f.sy, SWIPE_DP * dp);
		if (move == null) return false;
		String a = Gestes.action(prefs(), Gestes.ALONE, move);
		if (a.equals(Gestes.NONE)) return false;
		f.done = true;
		hand.removeCallbacks(f.hold);
		buzz(HapticFeedbackConstants.LONG_PRESS);
		host.act(a);
		return true;
	}

	private void up(int id) {
		if (id == presser) {
			swept = Float.NaN;
			release(true);
		}
		// The layer still asks where the finger is.
		boolean kept = layer.lifts(id);
		Finger f = fingers.remove(id);
		hand.removeCallbacks(repeat);
		repeat = null;
		if (f == null) return;
		if (!f.draws) motion.left(f.key, SystemClock.uptimeMillis(), calm);
		if (kept) {
			// A slide that selected ends the Shift it came after.
			if (f == holder && f.selects) used();
			invalidate();
			return;
		}
		if (group.contains(f)) lifted(f);
		else if (f.draws) drew(f);
		else if (line.contains(f)) lineUp(f);
		else fire(f);
		rests();
	}

	/** The silence that ends a letter begins once no finger is left, after what the last one wrote. */
	private void rests() {
		if (line.isEmpty()) host.rests(false);
	}

	/** Whether the last tap on Shift took away the capital the keyboard had raised by itself. */
	private boolean lowered;

	/** One tap for the next letter, a second one soon after to lock, whether or not the keyboard had raised it before. */
	private void tapped(long now) {
		boolean soon = now - shiftAt < 400,
			raised = shift == 1 && !byHand;
		if (shift == 0 && !(lowered && soon) && host.cased(false)) return;
		shift = raised || shift == 2 ? 0 : shift == 0 ? (lowered && soon ? 2 : 1) : soon ? 2 : 0;
		lowered = raised;
		shiftAt = now;
		byHand = shift > 0;
	}

	/** The part of a key, from its middle, that a finger aiming at it seldom leaves. */
	private static final float AIMED = .3f;

	private void beside(Finger f) {
		Board.Key k = f.key;
		if (k.kind != Board.SHIFT && k.kind != Board.BACK && k.kind != Board.ENTER && k.kind != Board.STAR) return;
		float x = (f.sx - side) / unit,
			y = (f.sy - keysTop) / rowH;
		if (Math.abs(x - k.x - k.w / 2) <= AIMED * k.w && Math.abs(y - k.y - k.h / 2) <= AIMED * k.h) return;
		host.beside(k.kind, x, (y * rowH) / unit);
	}

	private void fire(Finger f) {
		line.remove(f);
		if (f.done) return;
		f.done = true;
		hand.removeCallbacks(f.hold);
		if (f.pick != null) {
			String v = f.pick.get(f.at);
			f.pick = null;
			gives(f.key, v);
			return;
		}
		if (f.signs) {
			// Back on its key, it was a tap: the signs stay. On a key that writes nothing, only the letters come back.
			if (f.key.kind == Board.PAGE) return;
			if (f.key.kind != Board.CHAR && f.key.kind != Board.TEXT) {
				turn();
				return;
			}
		}
		press(f);
		if (f.signs && sym) turn();
	}

	/** Does what a key is for, once its finger lifts. */
	private void press(Finger f) {
		if (f.inside) {
			// Held as a layer: leaving it. Not used: an ordinary tap.
			f.inside = false;
			if (f.typed > 0) {
				if (f.key.kind == Board.SHIFT) shift = 0;
				else alt = 0;
				return;
			}
			left(f);
		}
		switch (f.key.kind) {
			case Board.TEXT:
				if (f.key.label != null) {
					host.paste(f.key.code);
					break;
				}
			case Board.CHAR: {
				if (f.stroke != null) {
					if (f.loop != null) {
						if (f.loop.ends()) host.value(Loops.lifted(value(f.key, level())));
						break;
					}
					if (f.inks) {
						host.value(value(f.key, level()) + ink.points());
						break;
					}
					String v = value(f, level());
					if (Way.is(v)) {
						host.value(Way.value(Way.signal(v, moment() - f.at0, prefs())));
						break;
					}
					big().learn(f.key, big().meant(layout, f.key, f.stroke, level()), level() < 2 && aims.learns());
					big().fell(f.key, f.stroke, spot);
					if (v != null) host.touched(v, spot[0], spot[1]);
					break;
				}
				if (f.swipe == Over.SIGN) {
					gives(f.key, over(f.key));
					break;
				}
				String v = value(f.key, f.swipe > 0 ? f.swipe : level());
				if (v == null) v = value(f.key, level());
				if (Way.is(v)) {
					// A screen reader pressed it, which lasts no time.
					host.value(Way.value(Way.signal(v, 0, prefs())));
					break;
				}
				if (big() != null) {
					// Pressed without a finger: it fell nowhere.
					if (v != null) host.value(v);
					break;
				}
				if (v != null && f.swipe == 0 && !f.signs && dead == null && level() < 2) {
					float ax = (f.sx - side) / unit,
						ay = (f.sy - keysTop) / rowH;
					aims.touch(f.key.code, v, ax, ay, ax - f.key.x - f.key.w / 2, ay - f.key.y - f.key.h / 2);
				}
				if (v != null) host.touched(v, (f.sx - side) / unit, (f.sy - keysTop) / unit);
				if ("'".equals(v) || "’".equals(v)) letters();
				break;
			}
			case Board.SPACE:
				if (!f.moved) {
					String v = level() > 1 ? layout.at("Space", level()) : null;
					host.value(v == null ? " " : v);
					letters();
				} else if (f.selects) used();
				break;
			case Board.STAR:
				beside(f);
				host.value(Hotstrings.MAGIC);
				break;
			case Board.SHIFT:
				beside(f);
				tapped(moment());
				break;
			case Board.ALT:
				alt = alt == 0 ? 1 : alt == 1 && moment() - altAt < 400 ? 2 : 0;
				altAt = moment();
				break;
			case Board.PAGE:
				if (padded()) {
					padOrLetters();
					break;
				}
				turn();
				break;
			case Board.ENTER:
				beside(f);
				host.enter();
				break;
			case Board.TAB:
				host.tab();
				break;
			case Board.GLOBE:
				host.nextKeyboard();
				break;
			case Board.HIDE:
				host.hide();
				break;
			case Board.EMOJI:
				host.emojis();
				break;
			case Board.VOICE:
				host.voice();
				break;
			case Board.SPEAK:
				host.speak();
				break;
			case Board.CLIPS:
				host.clips();
				break;
			case Board.SETTINGS:
				host.settings();
				break;
			case Board.HANDS:
				host.act("hands");
				break;
			case Board.CAPS:
				host.act("lock");
				break;
			case Board.CUT:
				host.act("cut");
				break;
			case Board.REDO:
				host.act("redo");
				break;
			case Board.SELECT:
				host.act("selectword");
				break;
			case Board.CTRL:
			case Board.META:
				mods.tap(f.key.kind);
				break;
			case Board.ESCAPE:
				host.act("escape");
				break;
			case Board.STAND:
				host.act("stand");
				break;
			case Board.LAYOUTS:
				host.list();
				break;
			case Board.UNDO:
				host.tool(0);
				break;
			case Board.ALL:
				host.tool(1);
				break;
			case Board.COPY:
				host.tool(2);
				break;
			case Board.PASTE:
				host.tool(3);
				break;
			default:
				break;
		}
	}
}

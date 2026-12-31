package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Color;
import android.os.Build;

/**
 * Every color of the app, made from two: an accent and a neutral. The others are lighter or darker shades of them, and
 * each text color is moved until it reads well on what it stands on. No other file holds a color of its own.
 */
final class Palette {

	static final int ACCENT = Shared.Look.ACCENT,
		ORANGE = Shared.Look.ORANGE,
		NEUTRAL = Shared.Look.NEUTRAL,
		WHITE = 0xffffffff,
		BLACK = 0xff000000;
	/** Contrast of WCAG AAA for text, and what a small sign or a shape needs. */
	static final double TEXT = Shared.Look.CONTRAST_TEXT,
		SIGN = Shared.Look.CONTRAST_SIGN;
	/** Accents to try, each with its name; any other color can be chosen too. */
	static final int[] ACCENTS = Shared.Look.ACCENTS_COLOR;
	static final String[] ACCENT_NAMES = Shared.Look.ACCENTS_NAME;
	/** The themes, the first one until the user chooses; the last one needs Android 12. */
	static final String[] THEMES = Shared.Look.THEMES_ID;
	static final String[] THEME_NAMES = Shared.Look.THEMES_NAME;
	/** The ready-made themes, whose colors are chosen one by one instead of made from a hue. */
	static final String[] READY = Shared.Themes.READY_ID,
		READY_NAMES = Shared.Themes.READY_NAME;
	/** The theme worn while Android is dark; nothing until the user chooses one, and the theme of the day then stays. */
	static final String NIGHT = "themeNight";
	/** The user's own color above the keys, where the background becomes the one below them. */
	static final String TOP = "cTop";
	/** The themes of one hue: that of the keys, then that of the accent, in degrees. */
	private static final int[][] HUES = Shared.Look.HUES;

	/** The theme the user chose, by day when the night has its own. */
	static String theme(SharedPreferences p) {
		return p.getString("theme", Shared.Defaults.THEME);
	}

	/** The theme to wear now. */
	static String theme(Context c) {
		SharedPreferences p = Store.prefs(c);
		String own = night(c) ? p.getString(NIGHT, Shared.Defaults.THEME_NIGHT) : "";
		return own.isEmpty() ? theme(p) : own;
	}

	/** The name of a theme, ready-made or not. */
	static String named(String theme) {
		int i = java.util.Arrays.asList(READY).indexOf(theme);
		return i >= 0 ? READY_NAMES[i] : THEME_NAMES[Math.max(0, java.util.Arrays.asList(THEMES).indexOf(theme))];
	}

	/** The themes this phone can show. */
	static int themes() {
		return THEMES.length - (Build.VERSION.SDK_INT >= 31 ? 0 : 1);
	}

	/** How far the keys that write nothing stand from the letters: under 0 to a shade below the background, else to the text. */
	static final String COMMANDS = "commands";
	/** The thin line around keys, suggestions and cards: a shade of what it surrounds. */
	static final String EDGE = "edge",
		EDGE_WIDTH = "edgeWidth";
	private static final float EDGE_LIGHTER = .12f,
		EDGE_DARKER = .18f;
	/** The choices of the line that code tells apart: the usual one, one that stands out, and no line. */
	private static final String AUTO = "auto",
		STRONG = "strong",
		NONE = "none";
	/** Android's own setting for texts of high contrast, which has no public name. */
	private static final String HIGH_CONTRAST = "high_text_contrast_enabled";
	boolean strongEdge;
	/** The width of the line in dp, 0 for none, and whether it is lighter than what it surrounds. */
	int edge;
	boolean lighter;
	/** Whether the line is as visible as it takes, where the user chose none of their own. */
	boolean standsOut;
	/** The ready-made theme whose drawing stands behind the user's own colors, or nothing. */
	static final String OWN_SCENE = "ownScene";
	/** How dark that shade is, on a dark background and on a light one. */
	private static final float BELOW_DARK = .55f,
		BELOW_LIGHT = .16f;
	private static final float LIGHTEST = .35f;
	private static final int SHADE_STEP = 5;
	/** How much of the accent the Enter key takes, in percent. */
	/** The color of Enter: a shade of the theme, so that the accent is left to ★ and to what is on. */
	static final String ENTER = "enterColor";
	static final String[] ENTERS = Shared.Choices.ENTER_COLOR_ID,
		ENTER_NAMES = Shared.Choices.ENTER_COLOR_NAME;
	/** The saturation and the brightness of each shade; on a light theme it is darker, to stand out as much. */
	private static final float[][] ENTER_SHADES = {
		{ .82f, .5f },
		{ .5f, .72f },
		{ .5f, .48f },
		{ .12f, .93f },
		{ .8f, .88f },
	};
	private static final float ENTER_BY_DAY = .66f;

	/** The shade of Enter; a theme without a hue gives a gray. */
	private int entering(String name) {
		int i = java.util.Arrays.asList(ENTERS).indexOf(name);
		if (i < 0 || i >= ENTER_SHADES.length) return deep;
		float[] hsv = new float[3];
		boolean day = luminance(back) > .18;
		Color.colorToHSV(day ? back : key, hsv);
		boolean gray = hsv[1] < .12f;
		return Color.HSVToColor(new float[] {
			hsv[0],
			gray ? hsv[1] : ENTER_SHADES[i][0],
			ENTER_SHADES[i][1] * (day ? ENTER_BY_DAY : 1),
		});
	}

	static final int VIVID = 100,
		VIVID_LEAST = 20;

	/** Ready-made sets of the user's own colors: background, keys, accent. */
	static final int[][] SETS = sets();

	private static int[][] sets() {
		int[][] l = new int[Shared.Look.SETS_BACK.length][];
		for (int i = 0; i < l.length; i++) l[i] = new int[] {
			Shared.Look.SETS_BACK[i],
			Shared.Look.SETS_KEY[i],
			Shared.Look.SETS_ACCENT[i],
		};
		return l;
	}

	/** The keyboard: background, keys, special keys, and what is written on each. */
	int vivid;
	/** The picture behind the keys (Scene.java), or nothing. */
	String scene = "";
	/** The accent dark enough to hold white, and light enough to hold a dark shade of itself. */
	int deep, pale, paleInk;
	private static final double DEEP = 5.5;
	/** What is written on the special keys, and on what wears the color of the letters. */
	int specialInk, onInk;
	/** The background: `back` below the keys and `top` above them, the same color unless the theme goes from one to the other. */
	int top;
	int back, key, special, ink, dim, pressed, accent, accentInk, enter, enterInk, mark, shadow;
	/** The settings: page, cards, lines, texts, and the accent as a text and as a tint. */
	int page, card, line, text, help, strong, strongInk, tint;

	static boolean night(Context c) {
		return (
			(c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
		);
	}

	static boolean dynamic(SharedPreferences p) {
		return Build.VERSION.SDK_INT >= 31 && theme(p).equals("dynamic");
	}

	/** How full the accent of a theme of one hue is. */
	private static final float ACCENT_FULL = .55f;

	static Palette of(Context c) {
		return of(c, theme(c));
	}

	static Palette of(Context c, String theme) {
		return of(c, theme, 0);
	}

	/** The theme with another accent, unless it is 0. */
	static Palette of(Context c, String theme, int instead) {
		SharedPreferences s = Store.prefs(c);
		int hue = Math.max(-1, java.util.Arrays.asList(THEMES).indexOf(theme));
		boolean tinted = hue >= 0 && hue < HUES.length;
		int ready = java.util.Arrays.asList(READY).indexOf(theme);
		boolean system = night(c),
			night = theme.equals("dark") || (!theme.equals("light") && system),
			own = theme.equals("custom");
		boolean wallpaper = theme.equals("dynamic") && Build.VERSION.SDK_INT >= 31;
		int neutral = NEUTRAL,
			usual =
				ready >= 0
					? Shared.Themes.READY_ACCENT[ready]
					: tinted
						? Color.HSVToColor(new float[] { HUES[hue][1], ACCENT_FULL, 1 })
						: ACCENT,
			accent = theme.equals(theme(s)) ? s.getInt("cHot", usual) : usual;
		if (wallpaper) {
			neutral = mix(BLACK, c.getColor(android.R.color.system_neutral1_900), .8f);
			accent = c.getColor(night ? android.R.color.system_accent1_200 : android.R.color.system_accent1_600);
		}
		if (instead != 0) accent = instead;
		Palette p = new Palette();
		p.settings(neutral, accent, system);
		if (own) {
			p.back = s.getInt("cBack", SETS[0][0]);
			p.key = s.getInt("cKey", SETS[0][1]);
			p.special = s.getInt("cFn", mix(p.key, p.back, .45f));
			p.ink = s.getInt("cText", ink(p.key));
			p.top = s.getInt(TOP, p.back);
			int drawn = java.util.Arrays.asList(READY).indexOf(s.getString(OWN_SCENE, Shared.Defaults.OWN_SCENE));
			if (drawn >= 0) p.scene = Shared.Themes.READY_SCENE[drawn];
		} else if (ready >= 0) {
			p.back = Shared.Themes.READY_BACK[ready];
			p.top = Shared.Themes.READY_TOP[ready];
			p.key = Shared.Themes.READY_KEY[ready];
			p.ink = Shared.Themes.READY_INK[ready];
			p.scene = Shared.Themes.READY_SCENE[ready];
		} else if (tinted) {
			p.back = Color.HSVToColor(new float[] { HUES[hue][0], .77f, .22f });
			p.key = Color.HSVToColor(new float[] { HUES[hue][0], .62f, .33f });
			p.ink = WHITE;
		} else if (wallpaper) {
			// The shades Android itself dresses its panels with: grays with a touch of the wallpaper looked like « Système ».
			p.back = c.getColor(night ? android.R.color.system_accent2_900 : android.R.color.system_accent2_100);
			p.key = c.getColor(night ? android.R.color.system_accent2_700 : android.R.color.system_accent2_10);
			p.ink = c.getColor(night ? android.R.color.system_accent2_50 : android.R.color.system_accent2_900);
		} else if (night) {
			p.back = mix(neutral, WHITE, .04f);
			p.key = mix(neutral, WHITE, .17f);
			p.ink = mix(neutral, WHITE, .95f);
		} else {
			p.back = mix(neutral, WHITE, .88f);
			p.key = WHITE;
			p.ink = neutral;
		}
		if (!own && ready < 0) p.top = p.back;
		int shade = s.getInt(COMMANDS, Shared.Defaults.COMMANDS);
		// Over a picture a command as far from the letters as usual would hide it whole to be read.
		if (!p.scene.isEmpty()) shade = Math.round(shade * (float) Shared.Tuning.PALETTE_OVER_PICTURE);
		int below = mix(p.back, BLACK, luminance(p.back) > .18 ? BELOW_LIGHT : BELOW_DARK);
		if (!own) p.special = shade < 0 ? mix(p.key, below, -shade / 100f) : mix(p.key, p.ink, (LIGHTEST * shade) / 100f);
		// Halfway between the key and its letters no text reads well enough, dark or light: the shade stops before.
		for (
			;
			!own && shade > 0 && contrast(readable(p.ink, p.special, TEXT), p.special) < TEXT;
			shade -= SHADE_STEP
		) p.special = mix(p.key, p.ink, (LIGHTEST * (shade - SHADE_STEP)) / 100f);
		// The user picks each color alone: a text too close to what it is written on moves to the nearest shade that reads.
		p.ink = readable(p.ink, p.key, TEXT);
		p.specialInk = readable(p.ink, p.special, TEXT);
		p.onInk = readable(p.back, p.ink, TEXT);
		p.accent = accent;
		p.accentInk = readable(ink(accent), accent, SIGN);
		p.deep = readable(accent, WHITE, DEEP);
		p.vivid = mix(
			p.key,
			p.entering(s.getString(ENTER, Shared.Defaults.ENTER_COLOR)),
			s.getInt("vivid", Shared.Defaults.VIVID) / 100f
		);
		p.pale = mix(WHITE, accent, .1f);
		p.paleInk = readable(accent, p.pale, TEXT);
		int enter = mix(p.key, accent, .32f);
		for (float t = .3f; t > 0 && contrast(readable(p.ink, enter, TEXT), enter) < TEXT; t -= .04f) enter = mix(
			p.key,
			accent,
			t
		);
		p.enter = own ? s.getInt("cEnter", enter) : enter;
		p.enterInk = readable(p.ink, p.enter, TEXT);
		p.dim = readable(mix(p.ink, p.key, .4f), p.key, TEXT);
		p.mark = readable(accent, p.key, SIGN);
		String edge = s.getString(EDGE, Shared.Defaults.EDGE);
		p.edge = edge.equals(NONE) ? 0 : s.getInt(EDGE_WIDTH, Shared.Defaults.EDGE_WIDTH);
		p.strongEdge = strongEdge(c) || (ready >= 0 && Shared.Themes.READY_STRONG[ready] && edge.equals(AUTO));
		p.standsOut = p.strongEdge || edge.equals(AUTO);
		p.lighter = edge.equals("lighter") || (edge.equals(AUTO) && luminance(p.back) <= .18);
		p.pressed = mix(p.key, p.ink, .3f);
		p.shadow = mix(p.back, BLACK, luminance(p.back) > .18 ? .28f : .55f);
		return p;
	}

	private void settings(int neutral, int accent, boolean night) {
		page = night ? neutral : mix(neutral, WHITE, .95f);
		card = night ? mix(neutral, WHITE, .07f) : WHITE;
		line = mix(card, night ? WHITE : neutral, .11f);
		text = night ? mix(neutral, WHITE, .95f) : neutral;
		help = readable(readable(mix(text, card, .3f), card, TEXT), page, TEXT);
		tint = mix(card, accent, .16f);
		strong = readable(accent, tint, TEXT);
		strongInk = ink(strong);
	}

	/** Whether the line must stand out: the user picked it, or picked none and has Android contrast its texts. */
	static boolean strongEdge(Context c) {
		String edge = Store.prefs(c).getString(EDGE, Shared.Defaults.EDGE);
		return (
			edge.equals(STRONG) ||
			(edge.equals(AUTO) && android.provider.Settings.Secure.getInt(c.getContentResolver(), HIGH_CONTRAST, 0) == 1)
		);
	}

	/** The picture behind the keys, or null. */
	private Behind behind;
	private final java.util.Map<Integer, Integer> lines = new java.util.HashMap<Integer, Integer>();

	/** Lays the keys over a picture, or over the background alone without any. */
	void over(Behind picture) {
		behind = picture;
		lines.clear();
	}

	/** The line around this fill. */
	int edge(int fill) {
		Integer known = lines.get(fill);
		if (known == null) lines.put(fill, (known = line(fill)));
		return known;
	}

	/**
	 * A key is seen by its shape: unless its color stands out from the background by itself, the line around it goes towards
	 * the letters until it stands out from one of the two. Over a picture, whose colors change from point to point, only the
	 * key can be measured. The same cases judge it on iOS (key_edge_vectors.json).
	 */
	private int line(int fill) {
		int line = mix(fill, lighter ? WHITE : BLACK, lighter ? EDGE_LIGHTER : EDGE_DARKER),
			percent = Math.round((fill >>> 24) / 2.55f);
		if (!standsOut) return clear(line, fill >>> 24);
		int[] sides = behind == null ? new int[] { top, back } : new int[] { behind.low, behind.high },
			seen = { Behind.veiled(fill, sides[0], percent), Behind.veiled(fill, sides[1], percent) };
		double least = strongEdge ? Shared.Tuning.PALETTE_EDGE_STRONG : Shared.Look.CONTRAST_EDGE;
		if (behind == null && !strongEdge && apart(seen[0], sides, least)) return clear(line, fill >>> 24);
		int end = readable(ink, seen[0], TEXT);
		for (int step = 1; step < Shared.Tuning.PALETTE_STEPS; step++) {
			line = mix(fill, end, (float) step / Shared.Tuning.PALETTE_STEPS);
			if ((behind == null && apart(line, sides, least)) || apart(line, seen, least)) return line;
		}
		return end;
	}

	private static boolean apart(int color, int[] others, double least) {
		return contrast(color, others[0]) >= least && contrast(color, others[1]) >= least;
	}

	/** A rounded shape with its line. */
	android.graphics.drawable.GradientDrawable edged(int fill, float round, float dp) {
		android.graphics.drawable.GradientDrawable g = Ui.shape(fill, round);
		if (edge > 0) g.setStroke(Math.round(edge * dp), edge(fill));
		return g;
	}

	/** The accent of what is chosen among parts of this color, light or dark enough to tell it to who sees no color. */
	int chosen(int beside) {
		return readable(accent, beside, SIGN);
	}

	/** What is written on it. */
	int chosenInk(int beside) {
		return readable(accentInk, chosen(beside), TEXT);
	}

	/** The color of a language on the keys: each has its hue, as far from the others as can be. */
	int language(String code) {
		float hue = (360f * Languages.place(code)) / Languages.ALL.length;
		return readable(Color.HSVToColor(new float[] { hue, ACCENT_FULL, 1 }), key, TEXT);
	}

	/** What reads best straight on the background. */
	int contrastOnBack() {
		return onGround(ink, TEXT);
	}

	/** The color itself, or its nearest shade that reads both above and below the keys. */
	int onGround(int color, double contrast) {
		int low = readable(color, back, contrast);
		if (top == back || contrast(low, top) >= contrast) return low;
		int high = readable(color, top, contrast);
		if (contrast(high, back) >= contrast) return high;
		// Two ends too far apart for any shade of it: the one of black and white that reads best where it reads worst.
		return worst(BLACK) >= worst(WHITE) ? BLACK : WHITE;
	}

	private double worst(int color) {
		return Math.min(contrast(color, back), contrast(color, top));
	}

	static int mix(int a, int b, float t) {
		int r = 0xff000000;
		for (int i = 0; i < 24; i += 8) r |= Math.round(((a >> i) & 255) * (1 - t) + ((b >> i) & 255) * t) << i;
		return r;
	}

	/** What a key would add to the letters typed, on an offer: gray beside them, and read as well as any text. */
	static int added(int ink, int back) {
		return readable(mix(ink, back, Shared.Tuning.PALETTE_GRAY_OFFER), back, TEXT);
	}

	static int clear(int color, int alpha) {
		return (color & 0xffffff) | (alpha << 24);
	}

	static double luminance(int c) {
		return .2126 * LIGHT[(c >> 16) & 255] + .7152 * LIGHT[(c >> 8) & 255] + .0722 * LIGHT[c & 255];
	}

	/** The light of each value of a channel: a theme asks some thousands of times how light a color is. */
	private static final double[] LIGHT = new double[256];

	static {
		for (int i = 0; i < LIGHT.length; i++) {
			double v = i / 255.0;
			LIGHT[i] = v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4);
		}
	}

	static double contrast(int a, int b) {
		double x = luminance(a),
			y = luminance(b);
		return (Math.max(x, y) + .05) / (Math.min(x, y) + .05);
	}

	/** The dark or the light text, whichever reads best on a color. */
	static int ink(int on) {
		return contrast(NEUTRAL, on) >= contrast(WHITE, on) ? NEUTRAL : WHITE;
	}

	/** The color itself, or its nearest shade that reaches this contrast. */
	static int readable(int color, int on, double contrast) {
		int to = contrast(BLACK, on) >= contrast(WHITE, on) ? BLACK : WHITE;
		for (float t = 0; t < 1; t += .04f) {
			int c = shade(color, to, t);
			if (contrast(c, on) >= contrast) return c;
		}
		return to;
	}

	/** A darker shade stays vivid, where black alone would turn orange into brown. */
	private static int shade(int color, int to, float t) {
		if (to == WHITE) return mix(color, to, t);
		float[] h = new float[3];
		Color.colorToHSV(color, h);
		if (h[1] > .1f) h[1] = Math.min(1, h[1] + t);
		h[2] *= 1 - t;
		return Color.HSVToColor(h);
	}
}

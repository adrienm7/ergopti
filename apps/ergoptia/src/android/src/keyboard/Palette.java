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

	static final int ACCENT = 0xff6cb6ff,
		ORANGE = 0xffff7a59,
		NEUTRAL = 0xff14171a,
		WHITE = 0xffffffff,
		BLACK = 0xff000000;
	/** Contrast of WCAG AAA for text, and what a small sign or a shape needs. */
	static final double TEXT = 7,
		SIGN = 4.5;
	/** Accents to try, each with its name; any other color can be chosen too. */
	static final int[] ACCENTS = {
		ACCENT,
		ORANGE,
		0xffffab91,
		0xffe8a87c,
		0xffe5b567,
		0xff8fbf9f,
		0xff7fb7be,
		0xffb9a7f0,
		0xffe6a0b4,
	};
	static final String[] ACCENT_NAMES = {
		"Bleu",
		"Orange",
		"Pêche",
		"Abricot",
		"Or",
		"Sauge",
		"Bleu-vert",
		"Lavande",
		"Rose",
	};
	/** The themes, the first one until the user chooses; the last one needs Android 12. */
	static final String[] THEMES = {
		"petrol",
		"blue",
		"violet",
		"rose",
		"red",
		"amber",
		"green",
		"light",
		"dark",
		"system",
		"custom",
		"dynamic",
	};
	static final String[] THEME_NAMES = {
		"Pétrole",
		"Bleu nuit",
		"Violet",
		"Rose",
		"Rouge",
		"Ambre",
		"Vert",
		"Clair",
		"Sombre",
		"Système",
		"Les miennes",
		"Fond d’écran",
	};
	/** The themes of one hue: that of the keys, then that of the accent, in degrees. */
	private static final float[][] HUES = {
		{ 187, 208 },
		{ 218, 208 },
		{ 265, 265 },
		{ 325, 325 },
		{ 355, 355 },
		{ 32, 38 },
		{ 150, 150 },
	};

	static String theme(SharedPreferences p) {
		return p.getString("theme", THEMES[0]);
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
	static final String[] EDGES = { "auto", "lighter", "darker", "strong", "none" },
		EDGE_NAMES = { "Automatique : claire en sombre, foncée en clair", "Plus claire", "Plus foncée", "Contrastée", "Aucune" };
	static final int EDGE_USUAL = 1;
	private static final float EDGE_LIGHTER = .12f,
		EDGE_DARKER = .18f;
	/** What the line that contrasts reaches against the background (WCAG 2.2, 1.4.11). */
	private static final double EDGE_STRONG = 3;
	/** Android's own setting for texts of high contrast, which has no public name. */
	private static final String HIGH_CONTRAST = "high_text_contrast_enabled";
	boolean strongEdge;
	/** The width of the line in dp, 0 for none, and whether it is lighter than what it surrounds. */
	int edge;
	private boolean lighter;
	static final int DARKER = -75;
	/** How dark that shade is, on a dark background and on a light one. */
	private static final float BELOW_DARK = .55f,
		BELOW_LIGHT = .16f;
	private static final float LIGHTEST = .35f;
	/** How much of the accent the Enter key takes, in percent. */
	/** The color of Enter: a shade of the theme, so that the accent is left to ★ and to what is on. */
	static final String ENTER = "enterColor";
	static final String[] ENTERS = { "deep", "soft", "lighter", "pale", "neon", "accent" },
		ENTER_NAMES = {
			"Couleur du thème, profonde",
			"Couleur du thème, douce",
			"Couleur du thème, un peu plus claire que les touches",
			"Couleur du thème, pâle",
			"Couleur du thème, néon",
			"Couleur d’accent",
		};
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
	static final int[][] SETS = {
		{ 0xff0d3338, 0xff1f4d53, ORANGE },
		{ BLACK, 0xff1c1c1e, 0xff8ab4f8 },
		{ 0xfff7f3ea, WHITE, 0xffb8451f },
		{ 0xff2b1b3d, 0xff47305f, 0xffffc857 },
		{ 0xffdcefe3, WHITE, 0xff1b7f4b },
		{ 0xff3a0d18, 0xff61202f, 0xffffa3b1 },
		{ 0xff10233f, 0xff20406b, 0xff7fd8ff },
		{ 0xffffe3ec, WHITE, 0xffc2185b },
		{ 0xff1a1a1a, 0xff2d2d2d, 0xffffd400 },
		{ 0xff282a36, 0xff44475a, 0xffbd93f9 },
		{ 0xff2e3440, 0xff4c566a, 0xff88c0d0 },
		{ 0xfffdf6e3, 0xffeee8d5, 0xff268bd2 },
	};

	/** The keyboard: background, keys, special keys, and what is written on each. */
	int vivid;
	/** The accent dark enough to hold white, and light enough to hold a dark shade of itself. */
	int deep, pale, paleInk;
	private static final double DEEP = 5.5;
	/** What is written on the special keys, and on what wears the color of the letters. */
	int specialInk, onInk;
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
		return of(c, theme(Store.prefs(c)));
	}

	static Palette of(Context c, String theme) {
		SharedPreferences s = Store.prefs(c);
		int hue = Math.max(-1, java.util.Arrays.asList(THEMES).indexOf(theme));
		boolean tinted = hue >= 0 && hue < HUES.length;
		boolean system = night(c),
			night = theme.equals("dark") || (!theme.equals("light") && system),
			own = theme.equals("custom");
		int neutral = NEUTRAL,
			usual = tinted ? Color.HSVToColor(new float[] { HUES[hue][1], ACCENT_FULL, 1 }) : ACCENT,
			accent = theme.equals(theme(s)) ? s.getInt("cHot", usual) : usual;
		if (theme.equals("dynamic") && Build.VERSION.SDK_INT >= 31) {
			neutral = mix(BLACK, c.getColor(android.R.color.system_neutral1_900), .8f);
			accent = c.getColor(night ? android.R.color.system_accent1_200 : android.R.color.system_accent1_600);
		}
		Palette p = new Palette();
		p.settings(neutral, accent, system);
		if (own) {
			p.back = s.getInt("cBack", SETS[0][0]);
			p.key = s.getInt("cKey", SETS[0][1]);
			p.special = s.getInt("cFn", mix(p.key, p.back, .45f));
			p.ink = s.getInt("cText", ink(p.key));
		} else if (tinted) {
			p.back = Color.HSVToColor(new float[] { HUES[hue][0], .77f, .22f });
			p.key = Color.HSVToColor(new float[] { HUES[hue][0], .62f, .33f });
			p.ink = WHITE;
		} else if (night) {
			p.back = mix(neutral, WHITE, .04f);
			p.key = mix(neutral, WHITE, .17f);
			p.ink = mix(neutral, WHITE, .95f);
		} else {
			p.back = mix(neutral, WHITE, .88f);
			p.key = WHITE;
			p.ink = neutral;
		}
		int shade = s.getInt(COMMANDS, DARKER);
		int below = mix(p.back, BLACK, luminance(p.back) > .18 ? BELOW_LIGHT : BELOW_DARK);
		if (!own) p.special = shade < 0 ? mix(p.key, below, -shade / 100f) : mix(p.key, p.ink, (LIGHTEST * shade) / 100f);
		// The user picks each color alone: a text too close to what it is written on moves to the nearest shade that reads.
		p.ink = readable(p.ink, p.key, TEXT);
		p.specialInk = readable(p.ink, p.special, TEXT);
		p.onInk = readable(p.back, p.ink, TEXT);
		p.accent = accent;
		p.accentInk = readable(ink(accent), accent, SIGN);
		p.deep = readable(accent, WHITE, DEEP);
		p.vivid = mix(p.key, p.entering(s.getString(ENTER, ENTERS[0])), s.getInt("vivid", VIVID) / 100f);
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
		p.dim = readable(mix(p.ink, p.key, .4f), p.key, SIGN);
		p.mark = readable(accent, p.key, SIGN);
		String edge = s.getString(EDGE, EDGES[0]);
		p.edge = edge.equals(EDGES[4]) ? 0 : s.getInt(EDGE_WIDTH, EDGE_USUAL);
		p.strongEdge = strongEdge(c);
		p.lighter = edge.equals(EDGES[1]) || (edge.equals(EDGES[0]) && luminance(p.back) <= .18);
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
		String edge = Store.prefs(c).getString(EDGE, EDGES[0]);
		return (
			edge.equals(EDGES[3]) ||
			(edge.equals(EDGES[0]) && android.provider.Settings.Secure.getInt(c.getContentResolver(), HIGH_CONTRAST, 0) == 1)
		);
	}

	/** The line around this fill, as see-through as it is, unless it must stand out. */
	int edge(int fill) {
		int line = mix(fill, lighter ? WHITE : BLACK, lighter ? EDGE_LIGHTER : EDGE_DARKER);
		return strongEdge ? readable(line, back, EDGE_STRONG) : clear(line, fill >>> 24);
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

	/** What reads best straight on the background. */
	int contrastOnBack() {
		return readable(ink, back, TEXT);
	}

	static int mix(int a, int b, float t) {
		int r = 0xff000000;
		for (int i = 0; i < 24; i += 8) r |= Math.round(((a >> i) & 255) * (1 - t) + ((b >> i) & 255) * t) << i;
		return r;
	}

	static int clear(int color, int alpha) {
		return (color & 0xffffff) | (alpha << 24);
	}

	static double luminance(int c) {
		double l = 0;
		double[] w = { .0722, .7152, .2126 };
		for (int i = 0; i < 3; i++) {
			double v = ((c >> (i * 8)) & 255) / 255.0;
			l += w[i] * (v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4));
		}
		return l;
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

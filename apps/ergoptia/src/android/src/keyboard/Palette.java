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

	static final int ACCENT = 0xffff7a59,
		NEUTRAL = 0xff14171a,
		WHITE = 0xffffffff,
		BLACK = 0xff000000;
	/** Contrast of WCAG AAA for text, and what a small sign or a shape needs. */
	static final double TEXT = 7,
		SIGN = 4.5;
	/** Ready-made sets of the user's own colors: background, keys, accent. */
	static final int[][] SETS = {
		{ 0xff0d3338, 0xff1f4d53, ACCENT },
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
	int back, key, special, ink, dim, pressed, accent, accentInk, enter, enterInk, mark, shadow;
	/** The settings: page, cards, lines, texts, and the accent as a text and as a tint. */
	int page, card, line, text, help, strong, strongInk, tint;

	static boolean night(Context c) {
		return (
			(c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
		);
	}

	static boolean dynamic(SharedPreferences p) {
		return Build.VERSION.SDK_INT >= 31 && p.getString("theme", "system").equals("dynamic");
	}

	static Palette of(Context c) {
		SharedPreferences s = Store.prefs(c);
		String theme = s.getString("theme", "system");
		boolean system = night(c),
			night = theme.equals("dark") || (!theme.equals("light") && system),
			own = theme.equals("custom");
		int neutral = NEUTRAL,
			accent = s.getInt("cHot", ACCENT);
		if (dynamic(s)) {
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
		} else if (night) {
			p.back = mix(neutral, WHITE, .04f);
			p.key = mix(neutral, WHITE, .17f);
			p.special = mix(neutral, WHITE, .10f);
			p.ink = mix(neutral, WHITE, .95f);
		} else {
			p.back = mix(neutral, WHITE, .88f);
			p.key = WHITE;
			p.special = mix(neutral, WHITE, .78f);
			p.ink = neutral;
		}
		p.accent = accent;
		p.accentInk = ink(accent);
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

package keyboard;

import android.content.SharedPreferences;

/**
 * Makes a theme from one color, which may be the one a photo shows most. In whole numbers, so that iOS makes the same one
 * (theme_maker_vectors.json); Palette then moves what would not read.
 */
final class ThemeMaker {

	/** The whole turn of the hues: six parts, each in as many steps as a channel has. */
	private static final int TURN = 6 * Shared.Tuning.CREATE_HUE_STEP;

	private ThemeMaker() {}

	private static int channel(int color, int i) {
		return (color >> (8 * i)) & 255;
	}

	private static int mix(int a, int b, int percent) {
		int r = Palette.BLACK,
			whole = Shared.Tuning.CREATE_WHOLE;
		for (int i = 0; i < 3; i++) r |=
			((channel(a, i) * (whole - percent) + channel(b, i) * percent + whole / 2) / whole) << (8 * i);
		return r;
	}

	/** Whether a color asks for a dark theme. */
	static boolean deep(int color) {
		return (
			(299 * channel(color, 2) + 587 * channel(color, 1) + 114 * channel(color, 0)) / 1000 <
			Shared.Tuning.CREATE_DARK_UNDER
		);
	}

	/** The colors of the theme, in the order of ThemeEditor.KEYS. */
	static int[] from(int color, boolean deep) {
		int far = deep ? Palette.BLACK : Palette.WHITE,
			near = deep ? Palette.WHITE : Palette.BLACK;
		return new int[] {
			mix(color, far, deep ? Shared.Tuning.CREATE_DEEP_TOP : Shared.Tuning.CREATE_PALE_TOP),
			mix(color, far, deep ? Shared.Tuning.CREATE_DEEP_BACK : Shared.Tuning.CREATE_PALE_BACK),
			mix(color, far, deep ? Shared.Tuning.CREATE_DEEP_KEY : Shared.Tuning.CREATE_PALE_KEY),
			mix(color, near, deep ? Shared.Tuning.CREATE_DEEP_INK : Shared.Tuning.CREATE_PALE_INK),
			mix(color, near, deep ? Shared.Tuning.CREATE_DEEP_ACCENT : Shared.Tuning.CREATE_PALE_ACCENT),
		};
	}

	/** The mean of the points of a photo. */
	static int mean(int[] points) {
		long[] sum = new long[3];
		for (int p : points) for (int i = 0; i < 3; i++) sum[i] += channel(p, i);
		return mean(sum, points.length);
	}

	private static int mean(long[] sum, long count) {
		int r = Palette.BLACK;
		for (int i = 0; i < 3; i++) r |= (int) ((sum[i] + count / 2) / count) << (8 * i);
		return r;
	}

	/** The color a photo shows most: the mean of its liveliest hue, or that of all its points when it is gray. */
	static int main(int[] points) {
		int hues = Shared.Tuning.CREATE_HUES,
			best = 0;
		long[] weights = new long[hues];
		long[][] sums = new long[hues][3];
		long lively = 0;
		for (int p : points) {
			int r = channel(p, 2),
				g = channel(p, 1),
				b = channel(p, 0),
				high = Math.max(r, Math.max(g, b)),
				width = high - Math.min(r, Math.min(g, b));
			if (width == 0) continue;
			int far = high == r ? g - b + (g < b ? 6 * width : 0) : high == g ? b - r + 2 * width : r - g + 4 * width,
				// Half a part further: the reds stand on both sides of 0, and are one hue.
				hue = ((((far * Shared.Tuning.CREATE_HUE_STEP) / width + TURN / hues / 2) % TURN) * hues) / TURN;
			lively += width;
			weights[hue] += width;
			for (int i = 0; i < 3; i++) sums[hue][i] += (long) channel(p, i) * width;
		}
		for (int i = 1; i < hues; i++) if (weights[i] > weights[best]) best = i;
		return lively < (long) Shared.Tuning.CREATE_GRAY * points.length ? mean(points) : mean(sums[best], weights[best]);
	}

	/** Wears these colors, each of which may then be changed; what they do not say comes from them. */
	static void wear(SharedPreferences s, int[] colors) {
		SharedPreferences.Editor e = plain(s.edit());
		for (int i = 0; i < colors.length; i++) e.putInt(ThemeEditor.KEYS[i], colors[i]);
		e.apply();
	}

	/** Makes the theme worn the user's own, drawing included. */
	static void own(SharedPreferences s, Palette p) {
		String theme = Palette.theme(s);
		plain(s.edit())
			.putInt(Palette.TOP, p.top)
			.putInt("cBack", p.back)
			.putInt("cKey", p.key)
			.putInt("cText", p.ink)
			.putInt("cHot", p.accent)
			.putInt("cFn", p.special)
			.putInt("cEnter", p.enter)
			.putString(Palette.OWN_SCENE, p.scene.isEmpty() ? "" : theme)
			.apply();
	}

	private static SharedPreferences.Editor plain(SharedPreferences.Editor e) {
		return e
			.putString("theme", "custom")
			.remove(Palette.NIGHT)
			.remove("cFn")
			.remove("cEnter")
			.remove(Palette.OWN_SCENE);
	}
}

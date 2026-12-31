package keyboard;

/**
 * The colors of a widget, made from the background, the key, the text and the accent of a theme by the rules of
 * widgets.md. Each text reads at AAA on the widget and on its tiles, whatever the wallpaper behind.
 */
final class Tones {

	private static final int WHOLE = 100;
	/** How many shades are tried between a color and white or black. */
	private static final int SHADES = 25;
	/** The share of the background that hides the wallpaper, in percent. */
	int opacity;
	/** The background, above and below, the tiles, what a chart has not reached yet, and the texts. */
	int top, back, tile, track, ink, dim, accentText;
	/** The marks of a chart, and the one that stands out. */
	int accent, warm;
	/** The other parts of a whole, and the days of a year from the least to the most. */
	final int[] series = new int[2 + Shared.Widgets.TONES_SERIES.length],
		levels = new int[1 + Shared.Widgets.TONES_LEVELS.length];

	/** The colors of a theme, as see-through as the user asks, in percent of what stays readable. */
	static Tones of(Palette p, int transparency) {
		return of(p.back, p.top, p.key, p.ink, p.accent, transparency);
	}

	static Tones of(int back, int top, int key, int ink, int accent, int transparency) {
		Tones t = new Tones();
		boolean light = Palette.contrast(Palette.BLACK, back) > Palette.contrast(Palette.WHITE, back);
		int end = light ? Palette.BLACK : Palette.WHITE;
		t.back = back;
		t.top =
			top != back ? top : Palette.mix(back, key, light ? Shared.Widgets.TONES_TOP_LIGHT : Shared.Widgets.TONES_TOP);
		// From the end nearer to the text: a tile shows on both.
		int near = light ? t.back : t.top;
		t.tile = Palette.mix(near, ink, Shared.Widgets.TONES_TILE);
		t.track = Palette.mix(near, ink, Shared.Widgets.TONES_TRACK);
		int least = WHOLE;
		while (
				least >= Shared.Widgets.TONES_OPACITY_STEP &&
				t.reads(end, least - Shared.Widgets.TONES_OPACITY_STEP, Palette.TEXT, false)
			)
			least -= Shared.Widgets.TONES_OPACITY_STEP;
		t.opacity = WHOLE - Math.round(((WHOLE - least) * transparency) / (float) WHOLE);
		t.ink = t.shade(ink, end, Palette.TEXT);
		t.dim = t.shade(Palette.mix(ink, t.top, Shared.Widgets.TONES_DIM), end, Palette.TEXT);
		t.accentText = t.shade(accent, end, Palette.TEXT);
		t.accent = t.shade(accent, end, Palette.SIGN);
		t.warm = t.shade(Palette.ORANGE, end, Palette.SIGN);
		t.series[0] = t.accent;
		t.series[1] = t.warm;
		for (int i = 0; i < Shared.Widgets.TONES_SERIES.length; i++) t.series[2 + i] = Palette.mix(
			t.top,
			t.ink,
			Shared.Widgets.TONES_SERIES[i]
		);
		t.levels[0] = t.track;
		for (int i = 0; i < Shared.Widgets.TONES_LEVELS.length; i++) t.levels[1 + i] = Palette.mix(
			t.track,
			t.accent,
			Shared.Widgets.TONES_LEVELS[i]
		);
		return t;
	}

	/** The color itself, or its nearest shade toward this end that reads on every ground. */
	private int shade(int color, int end, double contrast) {
		for (int i = 0; i < SHADES; i++) {
			int c = Palette.shade(color, end, i / (float) SHADES);
			if (reads(c, opacity, contrast, true)) return c;
		}
		return end;
	}

	/** Whether a color reads over a white and a black wallpaper, and on a tile. */
	private boolean reads(int c, int opacity, double contrast, boolean tiles) {
		float through = 1 - opacity / (float) WHOLE;
		for (int wall : new int[] { Palette.WHITE, Palette.BLACK })
			for (int ground : new int[] { top, back })
				if (Palette.contrast(c, Palette.mix(ground, wall, through)) < contrast) return false;
		return !tiles || Palette.contrast(c, tile) >= contrast;
	}

	/** What is written on one of the marks. */
	static int on(int mark) {
		return Palette.contrast(Palette.NEUTRAL, mark) >= Palette.contrast(Palette.WHITE, mark)
			? Palette.NEUTRAL
			: Palette.WHITE;
	}
}

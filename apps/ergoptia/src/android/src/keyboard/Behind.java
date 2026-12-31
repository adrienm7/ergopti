package keyboard;

import android.graphics.Bitmap;

/**
 * How dark and how bright a picture is behind each key, so that a key hides no more of it than its letter needs to read.
 * The same cases judge it on iOS (key-opacity.json).
 */
final class Behind {

	/** The picture is read once, by squares: this many across. */
	private static final int CELLS = Shared.Tuning.SCENE_CELLS;
	/** A key shows its shape even where the picture is calm: it is never less opaque than this, in percent. */
	static final int LEAST = Shared.Tuning.SCENE_LEAST_OPAQUE;
	private final int[] low, high;
	private final int across, down;
	private final float cell;

	/**
	 * @param pixels The picture, line by line.
	 * @param wide How wide the keyboard over it is, which may be larger: a card of a theme draws its picture small.
	 */
	Behind(int[] pixels, int w, int h, int wide) {
		across = Math.min(CELLS, w);
		float cell = w / (float) across;
		this.cell = wide / (float) across;
		down = (int) Math.ceil(h / cell);
		low = new int[across * down];
		high = new int[across * down];
		java.util.Arrays.fill(low, 0xffffff);
		int[] column = new int[w];
		for (int x = 0; x < w; x++) column[x] = Math.min(across - 1, (int) (x / cell));
		for (int y = 0, i = 0; y < h; y++) {
			int row = Math.min(down - 1, (int) (y / cell)) * across;
			for (int x = 0; x < w; x++, i++) {
				// Most points are the color of the one before them.
				if (x > 0 && pixels[i] == pixels[i - 1] && column[x] == column[x - 1]) continue;
				int at = row + column[x];
				low[at] = least(low[at], pixels[i]);
				high[at] = most(high[at], pixels[i]);
			}
		}
	}

	static Behind of(Bitmap b) {
		return of(b, b.getWidth());
	}

	static Behind of(Bitmap b, int wide) {
		int w = b.getWidth(),
			h = b.getHeight();
		int[] pixels = new int[w * h];
		b.getPixels(pixels, 0, w, 0, 0, w, h);
		return new Behind(pixels, w, h, wide);
	}

	/**
	 * How opaque a key must be there for its sign to read, in percent; 100 when nothing less is enough.
	 * @param contrast The contrast the sign must have with whatever is seen through the key.
	 */
	int opacity(float left, float top, float right, float bottom, int fill, int sign, double contrast) {
		int dark = 0xffffff,
			bright = 0;
		for (int y = cell(top, down); y <= cell(bottom, down); y++) for (
			int x = cell(left, across);
			x <= cell(right, across);
			x++
		) {
			dark = least(dark, low[y * across + x]);
			bright = most(bright, high[y * across + x]);
		}
		for (int percent = LEAST; percent < 100; percent++) if (
			Palette.contrast(sign, veiled(fill, dark, percent)) >= contrast &&
			Palette.contrast(sign, veiled(fill, bright, percent)) >= contrast
		) return percent;
		return 100;
	}

	private int cell(float at, int count) {
		return Math.max(0, Math.min(count - 1, (int) Math.floor(at / cell)));
	}

	/** What is seen where the key covers this color. */
	private static int veiled(int fill, int under, int percent) {
		int seen = 0;
		for (int i = 0; i < 24; i += 8) seen |=
			(int) Math.round((((fill >> i) & 255) * percent + ((under >> i) & 255) * (100 - percent)) / 100.0) << i;
		return seen;
	}

	private static int least(int a, int b) {
		return Math.min(a & 0xff0000, b & 0xff0000) | Math.min(a & 0xff00, b & 0xff00) | Math.min(a & 0xff, b & 0xff);
	}

	private static int most(int a, int b) {
		return Math.max(a & 0xff0000, b & 0xff0000) | Math.max(a & 0xff00, b & 0xff00) | Math.max(a & 0xff, b & 0xff);
	}
}

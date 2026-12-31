package keyboard;

import android.graphics.Bitmap;

/**
 * How dark and how bright a picture gets behind the keys. Every key of a board hides it alike, as much as the spot where
 * it is hardest to read asks for: neighbors that differ would look broken. The same cases judge it on iOS
 * (key_opacity_vectors.json).
 */
final class Behind {

	/** A film or an animation, of which nothing is known. */
	static final Behind ANY = new Behind(Palette.BLACK, Palette.WHITE);
	/** The darkest and the brightest value of each channel. */
	final int low, high;

	Behind(int low, int high) {
		this.low = low;
		this.high = high;
	}

	static Behind of(Bitmap b) {
		int w = b.getWidth(),
			h = b.getHeight();
		int[] pixels = new int[w * h];
		b.getPixels(pixels, 0, w, 0, 0, w, h);
		return of(pixels);
	}

	static Behind of(int[] pixels) {
		int low = Palette.WHITE,
			high = Palette.BLACK,
			last = pixels[0] + 1;
		for (int color : pixels) {
			// Most points are the color of the one before them.
			if (color == last) continue;
			last = color;
			low = least(low, color);
			high = most(high, color);
		}
		return new Behind(Palette.BLACK | low, Palette.BLACK | high);
	}

	/**
	 * How opaque a key must be for its sign to read wherever it is, in percent; 100 when nothing less is enough.
	 * @param from Never less than this.
	 * @param contrast The contrast the sign must have with whatever is seen through the key.
	 */
	int opacity(int fill, int sign, double contrast, int from) {
		for (int percent = from; percent < 100; percent++) if (
			Palette.contrast(sign, veiled(fill, low, percent)) >= contrast &&
			Palette.contrast(sign, veiled(fill, high, percent)) >= contrast
		) return percent;
		return 100;
	}

	/** What is seen where the key covers this color. */
	static int veiled(int fill, int under, int percent) {
		int seen = Palette.BLACK;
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

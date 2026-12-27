package keyboard;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.Arrays;

/**
 * A sticker made of a picture, on the phone and without any library: the plain background around the subject goes, the
 * subject gets a white edge, and the whole takes the size and the weight the applications of messages ask for. A
 * background that is not plain stays: telling a subject from a landscape would take a model of tens of megabytes.
 */
final class Sticker {

	/** The type under which the applications of messages take a sticker, and not a picture. */
	static final String TYPE = "image/webp.wasticker";
	/** Its side, and the most it weighs. */
	static final int SIDE = 512,
		HEAVIEST = 100 << 10;
	/** The empty room around the subject and the width of its white edge. */
	private static final int ROOM = 10,
		EDGE = 7;
	private static final int WHITE = 0xffffffff;
	/** How far from the color of the background a pixel still is one, from 0 to 441; under half of it, it is one for sure. */
	private static final int NEAR = 60;
	/** The share of the border that must have one color for the background to be plain. */
	private static final float PLAIN = .7f;
	/** The least share of the picture a subject takes: under it, the background was the subject. */
	private static final float SUBJECT = .02f;
	/** Under this share of the picture in both directions, a subject is made larger; and the background kept around it then. */
	private static final float CLOSE = .8f;
	private static final int BORDER = 6;
	private static final int FINEST = 90,
		COARSEST = 10,
		STEP = 20;

	private Sticker() {}

	/** The bytes of the sticker made of this picture. */
	static byte[] of(Bitmap picture) throws IOException {
		Rect subject = new Rect(0, 0, picture.getWidth(), picture.getHeight());
		Bitmap all = cut(picture, subject);
		// A subject lost in its background is made larger, from the whole picture and not from its small copy.
		boolean small = subject.width() < CLOSE * picture.getWidth() && subject.height() < CLOSE * picture.getHeight();
		Bitmap near = small
			? cut(Bitmap.createBitmap(picture, subject.left, subject.top, subject.width(), subject.height()), null)
			: null;
		return packed(near == null ? all : near);
	}

	/**
	 * The sticker of a picture before it is packed.
	 *
	 * @param subject Receives where the subject is in the picture, with a thin border of background; null when nobody asks,
	 *     and then the answer is null for a picture whose background stays.
	 */
	private static Bitmap cut(Bitmap picture, Rect subject) {
		int most = SIDE - 2 * (ROOM + EDGE);
		float scale = Math.min(most / (float) picture.getWidth(), most / (float) picture.getHeight());
		int w = Math.max(1, Math.round(picture.getWidth() * scale)),
			h = Math.max(1, Math.round(picture.getHeight() * scale));
		Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		new Canvas(b).drawBitmap(picture, null, new Rect(0, 0, w, h), new Paint(Paint.FILTER_BITMAP_FLAG));
		int[] p = new int[w * h];
		b.getPixels(p, 0, w, 0, 0, w, h);
		boolean plain = cut(p, w, h);
		if (!plain && subject == null) return null;
		if (plain && subject != null) bounds(p, w, h, scale, subject);
		return edged(p, w, h);
	}

	/** Where what is left stands in the picture, which was drawn this many times its size. */
	private static void bounds(int[] p, int w, int h, float scale, Rect to) {
		int left = w,
			top = h,
			right = 0,
			bottom = 0;
		for (int i = 0; i < p.length; i++) {
			if (p[i] >>> 24 < 128) continue;
			left = Math.min(left, i % w);
			right = Math.max(right, i % w);
			top = Math.min(top, i / w);
			bottom = Math.max(bottom, i / w);
		}
		to.intersect(
			(int) ((left - BORDER) / scale),
			(int) ((top - BORDER) / scale),
			(int) ((right + 1 + BORDER) / scale),
			(int) ((bottom + 1 + BORDER) / scale)
		);
	}

	/** Empties the plain background that touches the border; tells whether there was one. */
	static boolean cut(int[] p, int w, int h) {
		int[] border = new int[2 * (w + h)];
		int n = 0;
		for (int x = 0; x < w; x++) {
			border[n++] = x;
			border[n++] = (h - 1) * w + x;
		}
		for (int y = 0; y < h; y++) {
			border[n++] = y * w;
			border[n++] = y * w + w - 1;
		}
		int back = usual(p, border),
			same = 0;
		for (int i : border) if (p[i] >>> 24 < 128 || away(p[i], back) < NEAR / 2) same++;
		if (same < PLAIN * n) return false;
		int[] was = p.clone(),
			line = new int[w * h];
		boolean[] seen = new boolean[w * h];
		int from = 0,
			to = 0;
		for (int i : border)
			if (!seen[i] && outside(p[i], back)) {
				seen[i] = true;
				line[to++] = i;
			}
		while (from < to) {
			int i = line[from++],
				x = i % w;
			p[i] = faded(p[i], back);
			// A pixel half of the subject is softened, and stops there.
			if (p[i] >>> 24 > 0) continue;
			int[] next = { x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w };
			for (int k : next)
				if (k >= 0 && k < p.length && !seen[k] && outside(p[k], back)) {
					seen[k] = true;
					line[to++] = k;
				}
		}
		int left = 0;
		for (int c : p) if (c >>> 24 > 128) left++;
		if (left >= SUBJECT * p.length) return true;
		System.arraycopy(was, 0, p, 0, p.length);
		return false;
	}

	private static boolean outside(int c, int back) {
		return c >>> 24 < 128 || away(c, back) < NEAR;
	}

	private static int faded(int c, int back) {
		if (c >>> 24 < 128) return 0;
		int over = away(c, back) - NEAR / 2;
		return over <= 0 ? 0 : (c & 0xffffff) | (((255 * over) / (NEAR / 2)) << 24);
	}

	/** The color in the middle of those of the border, each part by itself. */
	private static int usual(int[] p, int[] at) {
		int c = 0;
		int[] part = new int[at.length];
		for (int shift = 0; shift < 24; shift += 8) {
			for (int i = 0; i < at.length; i++) part[i] = (p[at[i]] >> shift) & 255;
			Arrays.sort(part);
			c |= part[at.length / 2] << shift;
		}
		return c;
	}

	private static int away(int a, int b) {
		int r = ((a >> 16) & 255) - ((b >> 16) & 255),
			g = ((a >> 8) & 255) - ((b >> 8) & 255),
			u = (a & 255) - (b & 255);
		return (int) Math.sqrt(r * r + g * g + u * u);
	}

	/** The subject in the middle of an empty square, with a white edge all around. */
	static Bitmap edged(int[] p, int w, int h) {
		Bitmap subject = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		subject.setPixels(p, 0, w, 0, 0, w, h);
		Bitmap out = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(out);
		int left = (SIDE - w) / 2,
			top = (SIDE - h) / 2;
		Paint white = new Paint(Paint.ANTI_ALIAS_FLAG);
		white.setColor(WHITE);
		Bitmap shape = subject.extractAlpha();
		// The shape of the subject, drawn all around it: as many times as the edge needs to be round.
		int turns = 4 * EDGE;
		for (int i = 0; i < turns; i++) {
			double a = (2 * Math.PI * i) / turns;
			c.drawBitmap(shape, left + (float) (EDGE * Math.cos(a)), top + (float) (EDGE * Math.sin(a)), white);
		}
		c.drawBitmap(subject, left, top, null);
		return out;
	}

	/** As fine as its weight allows. */
	private static byte[] packed(Bitmap b) throws IOException {
		for (int quality = FINEST; quality >= COARSEST; quality -= STEP) {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			b.compress(Bitmap.CompressFormat.WEBP, quality, out);
			if (out.size() <= HEAVIEST) return out.toByteArray();
		}
		throw new IOException("image trop détaillée pour un autocollant");
	}

	/** Whether these bytes are one: an application that takes stickers then gets it as such. */
	static boolean is(byte[] b) {
		if (b.length > HEAVIEST || !Web.mime(b).equals("image/webp")) return false;
		android.graphics.BitmapFactory.Options o = new android.graphics.BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		android.graphics.BitmapFactory.decodeByteArray(b, 0, b.length, o);
		return o.outWidth == SIDE && o.outHeight == SIDE;
	}
}

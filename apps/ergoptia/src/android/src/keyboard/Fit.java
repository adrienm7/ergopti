package keyboard;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;

/** A picture in a form the field takes, when it does not take its own: a messenger refuses WebP and takes PNG, a form only JPEG. */
final class Fit {

	/** Told on the thread that draws. */
	interface Then {
		void fits(File f, String mime);
		/** It could not be read. */
		void lost();
	}

	private static final String PNG = "image/png",
		JPEG = "image/jpeg";
	/** The longest side of the copy, in pixels, and its quality. */
	private static final int SIDE = 2048,
		QUALITY = 90;

	private Fit() {}

	/** The type to turn a picture into for this field, or null when it takes it as it is, or takes none. */
	static String asked(ClipTips.To field, String mime) {
		if (field.takes(mime)) return null;
		// A photo is ten times lighter in JPEG; a drawing keeps its edges and its holes in PNG.
		boolean photo = mime.equals("image/heic") || mime.equals("image/avif");
		String first = photo ? JPEG : PNG,
			other = photo ? PNG : JPEG;
		return field.takes(first) ? first : field.takes(other) ? other : null;
	}

	/** Makes that copy on a thread of its own, where an application may read it. */
	static void make(final Context c, final File from, final String mime, final Then then) {
		final Handler hand = new Handler(Looper.getMainLooper());
		new Thread("picture") {
			@Override
			public void run() {
				File to = null;
				try {
					to = turned(c, from, mime);
				} catch (IOException e) {
					Log.w("Clavier", "picture", e);
				}
				final File made = to;
				hand.post(
					new Runnable() {
						public void run() {
							if (made == null) then.lost();
							else then.fits(made, mime);
						}
					}
				);
			}
		}.start();
	}

	private static File turned(Context c, File from, String mime) throws IOException {
		boolean sealed = Sealed.is(from);
		Bitmap b = sealed ? Sealed.small(Sealed.read(from), SIDE) : ClipPictures.small(from, SIDE);
		if (b == null) throw new IOException("no picture");
		boolean jpeg = mime.equals(JPEG);
		if (jpeg && b.hasAlpha()) {
			// JPEG has no holes: what was empty would turn black.
			Bitmap full = Bitmap.createBitmap(b.getWidth(), b.getHeight(), Bitmap.Config.ARGB_8888);
			Canvas on = new Canvas(full);
			on.drawColor(Color.WHITE);
			on.drawBitmap(b, 0, 0, null);
			b = full;
		}
		String end = jpeg ? "jpg" : "png";
		Bitmap.CompressFormat how = jpeg ? Bitmap.CompressFormat.JPEG : Bitmap.CompressFormat.PNG;
		if (sealed) {
			ByteArrayOutputStream clear = new ByteArrayOutputStream();
			b.compress(how, QUALITY, clear);
			File to = Partage.fresh(c, Sealed.GIVEN, end);
			Sealed.write(to, clear.toByteArray());
			return to;
		}
		File to = Partage.fresh(c, end);
		OutputStream out = new FileOutputStream(to);
		try {
			b.compress(how, QUALITY, out);
		} finally {
			out.close();
		}
		return to;
	}
}

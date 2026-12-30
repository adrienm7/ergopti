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
import java.util.List;

/** A picture in a form the field takes, when it does not take its own: a messenger refuses WebP and takes PNG, a form only JPEG. */
final class Fit {

	/** A picture about to be given: its file, its type, and whether the field takes it in that form. */
	static final class Ready {

		File file;
		String mime;
		boolean taken;

		Ready(File file, String mime) {
			this.file = file;
			this.mime = mime;
		}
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

	/**
	 * Turns those that need it, all of them before any is given: what the first does to the field must not stop the others.
	 * One that cannot be read keeps its own form.
	 *
	 * @param then Told on the thread that draws; at once when every picture is ready as it is.
	 */
	static void ready(final Context c, ClipTips.To field, final List<Ready> all, final Runnable then) {
		final String[] into = new String[all.size()];
		boolean turns = false;
		for (int i = 0; i < into.length; i++) {
			Ready r = all.get(i);
			r.taken = field.takes(r.mime);
			into[i] = asked(field, r.mime);
			turns |= into[i] != null;
		}
		if (!turns) {
			then.run();
			return;
		}
		final Handler hand = new Handler(Looper.getMainLooper());
		new Thread("picture") {
			@Override
			public void run() {
				boolean first = true;
				for (int i = 0; i < into.length; i++) {
					if (into[i] == null) continue;
					Ready r = all.get(i);
					try {
						r.file = turned(c, r.file, into[i], first);
						r.mime = into[i];
						r.taken = true;
						first = false;
					} catch (IOException e) {
						Log.w("Clavier", "picture", e);
					}
				}
				hand.post(then);
			}
		}.start();
	}

	private static File turned(Context c, File from, String mime, boolean alone) throws IOException {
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
			File to = Partage.fresh(c, Sealed.GIVEN, end, alone);
			Sealed.write(to, clear.toByteArray());
			return to;
		}
		File to = Partage.fresh(c, Partage.GIVEN, end, alone);
		OutputStream out = new FileOutputStream(to);
		try {
			b.compress(how, QUALITY, out);
		} finally {
			out.close();
		}
		return to;
	}
}

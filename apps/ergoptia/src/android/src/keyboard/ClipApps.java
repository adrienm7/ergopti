package keyboard;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.Drawable;
import android.util.LruCache;
import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The drawings of the page of copies, read once while it is open: the icons of the applications, and the small pictures.
 * Android only shows some applications, and none is asked for beyond those.
 */
final class ClipApps {

	private final PackageManager packages;
	private final Map<String, Drawable> icons = new HashMap<String, Drawable>();

	/** The small pictures already read, up to this many bytes: going back up a list reads nothing again. */
	private static final int PICTURES = 12 << 20;
	private final LruCache<String, Bitmap> pictures = new LruCache<String, Bitmap>(PICTURES) {
		@Override
		protected int sizeOf(String path, Bitmap b) {
			return b.getAllocationByteCount();
		}
	};

	/** The picture of this file, or null when it cannot be read. */
	Bitmap picture(File f) {
		Bitmap b = pictures.get(f.getPath());
		if (b != null) return b;
		b = BitmapFactory.decodeFile(f.getPath());
		if (b != null) pictures.put(f.getPath(), b);
		return b;
	}

	/** What is shown once an encrypted picture is read. */
	interface Seen {
		void picture(Bitmap b);
	}

	/** Reads the encrypted ones: the Keystore answers too slowly for the thread that draws. */
	private static final java.util.concurrent.ExecutorService READER =
		java.util.concurrent.Executors.newSingleThreadExecutor();
	private final android.os.Handler hand = new android.os.Handler(android.os.Looper.getMainLooper());

	/** The picture of an encrypted file, now if it is known, else in a moment. */
	void picture(final File f, final Seen then) {
		Bitmap b = pictures.get(f.getPath());
		if (b != null) {
			then.picture(b);
			return;
		}
		READER.execute(
			new Runnable() {
				public void run() {
					final Bitmap read = Sealed.picture(f);
					if (read == null) return;
					hand.post(
						new Runnable() {
							public void run() {
								pictures.put(f.getPath(), read);
								then.picture(read);
							}
						}
					);
				}
			}
		);
	}

	ClipApps(Context c) {
		packages = c.getPackageManager();
	}

	/** These applications, those of messages and networks first, each kind in its order. */
	static List<String> social(Context c, List<String> apps) {
		List<String> first = new ArrayList<String>(),
			others = new ArrayList<String>();
		for (String a : apps) (isSocial(c.getPackageManager(), a) ? first : others).add(a);
		first.addAll(others);
		return first;
	}

	private static boolean isSocial(PackageManager p, String app) {
		try {
			return p.getApplicationInfo(app, 0).category == ApplicationInfo.CATEGORY_SOCIAL;
		} catch (PackageManager.NameNotFoundException e) {
			return false;
		}
	}

	/** The name of the application, or its package when Android hides it. */
	static String label(Context c, String app) {
		if (app.isEmpty()) return "";
		PackageManager p = c.getPackageManager();
		try {
			return p.getApplicationLabel(p.getApplicationInfo(app, 0)).toString();
		} catch (PackageManager.NameNotFoundException e) {
			return app;
		}
	}

	/** Its icon at this size, or null when Android hides it. */
	Drawable icon(String app, int size) {
		if (app.isEmpty()) return null;
		if (!icons.containsKey(app)) {
			Drawable d = null;
			try {
				d = packages.getApplicationIcon(app);
			} catch (PackageManager.NameNotFoundException e) {
				// Uninstalled, or hidden: the name kept with the text is enough.
			}
			icons.put(app, d);
		}
		Drawable d = icons.get(app);
		if (d == null) return null;
		Drawable one = d.getConstantState() == null ? d : d.getConstantState().newDrawable();
		one.setBounds(0, 0, size, size);
		return one;
	}
}

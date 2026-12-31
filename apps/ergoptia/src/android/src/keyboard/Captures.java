package keyboard;

import android.Manifest;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.ContentObserver;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.ThumbnailUtils;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.provider.MediaStore;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;

/** Watches for a new screenshot while the keyboard is on screen, and keeps the copy it offers. */
final class Captures {

	interface Host {
		void captured();
	}

	private static final int THUMB = 96,
		SMALLER = 8,
		SECOND_MS = 1000;
	/** A picture still being written is asked for again, some times. */
	private static final int RETRY_MS = Shared.Tuning.CLIPS_CAPTURE_RETRY_MS,
		RETRIES = Shared.Tuning.CLIPS_CAPTURE_TRIES;
	static final String PERMISSION =
		Build.VERSION.SDK_INT >= 33 ? "android.permission.READ_MEDIA_IMAGES" : Manifest.permission.READ_EXTERNAL_STORAGE;

	/**
	 * What to ask for. Since Android 14 the second one must be named, or a choice of some photos would pass for a full
	 * access that Android then takes back.
	 */
	static String[] asked() {
		return Build.VERSION.SDK_INT >= 34
			? new String[] { PERMISSION, "android.permission.READ_MEDIA_VISUAL_USER_SELECTED" }
			: new String[] { PERMISSION };
	}

	private final Context c;
	private final Host host;
	private final Handler hand = new Handler();
	private ContentObserver observer;
	/** The times a picture that could not be read may still be asked for. */
	private int left;
	Bitmap picture;
	/** When it was taken. */
	long at;
	Uri uri;
	String mime;

	Captures(Context c, Host host) {
		this.c = c;
		this.host = host;
	}

	static boolean allowed(Context c) {
		return (
			Store.prefs(c).getBoolean("captures", Shared.Defaults.CAPTURES) &&
			c.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED
		);
	}

	void start() {
		stop();
		if (!allowed(c)) {
			// The bar was made just before.
			boolean offered = picture != null;
			drop();
			if (offered) host.captured();
			return;
		}
		observer = new ContentObserver(hand) {
			@Override
			public void onChange(boolean self) {
				look();
			}
		};
		left = RETRIES;
		c.getContentResolver().registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, observer);
		look();
	}

	void stop() {
		if (observer != null) {
			c.getContentResolver().unregisterContentObserver(observer);
			observer = null;
		}
		hand.removeCallbacks(again);
	}

	private final Runnable again = new Runnable() {
		public void run() {
			look();
		}
	};

	/** Whether there is one to offer, neither used, nor refused, nor too old. */
	boolean offers() {
		return picture != null && Offered.lives(Store.prefs(c), at, false);
	}

	private void drop() {
		picture = null;
		uri = null;
	}

	/** The offered screenshot was used or refused: it is not offered again. */
	void done() {
		if (uri != null) Offered.close(Store.prefs(c), at);
		drop();
	}

	/** Names the thread. Static: Java keeps it as long as the pool, and it would keep the whole keyboard with it. */
	private static final java.util.concurrent.ThreadFactory NAMED = new java.util.concurrent.ThreadFactory() {
		public Thread newThread(Runnable r) {
			return new Thread(r, "captures");
		}
	};
	/** One thread reads the photos, whatever their number: a synchronization changes hundreds of them at once. */
	private final ExecutorService work = Executors.newSingleThreadExecutor(NAMED);
	/** Whether a look is already waiting for its turn. */
	private final AtomicBoolean waiting = new AtomicBoolean();

	/** The keyboard goes away for good. */
	void close() {
		stop();
		work.shutdown();
	}

	private void look() {
		if (work.isShutdown() || !waiting.compareAndSet(false, true)) return;
		work.execute(
			new Runnable() {
				@Override
				public void run() {
					waiting.set(false);
					final ContentResolver r = c.getContentResolver();
					String[] cols = {
						MediaStore.Images.Media._ID,
						MediaStore.Images.Media.DATA,
						MediaStore.Images.Media.MIME_TYPE,
						MediaStore.Images.Media.DATE_ADDED,
					};
					Cursor q = null;
					Uri found = null;
					String type = null;
					long taken = 0;
					try {
						q = r.query(
							MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
							cols,
							MediaStore.Images.Media.DATE_ADDED + " > ?",
							new String[] { String.valueOf((ClipTimes.now() - Offered.life(Store.prefs(c), false)) / SECOND_MS) },
							MediaStore.Images.Media.DATE_ADDED + " DESC"
						);
						while (q != null && q.moveToNext() && found == null) {
							String path = String.valueOf(q.getString(1)).toLowerCase(java.util.Locale.ROOT);
							if (path.contains("screenshot") || path.contains("screen_shot") || path.contains("capture")) {
								taken = q.getLong(3) * SECOND_MS;
								// The last one alone is offered: once used or refused, none before it is.
								if (!Offered.lives(Store.prefs(c), taken, false)) break;
								found = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, q.getLong(0));
								type = q.getString(2);
							}
						}
					} catch (SecurityException e) {
						Log.w("Clavier", "screenshots", e);
					} finally {
						if (q != null) q.close();
					}
					final Uri u = found;
					final String m = type == null ? "image/png" : type;
					final long when = taken;
					final Bitmap b = u == null || u.equals(uri) ? picture : thumb(r, u);
					hand.post(
						new Runnable() {
							public void run() {
								if (u == null) drop();
								// Still being written: the one before is offered meanwhile.
								else if (b == null) {
									if (observer != null && left-- > 0) hand.postDelayed(again, RETRY_MS);
								} else {
									uri = u;
									mime = m;
									picture = b;
									at = when;
									left = RETRIES;
								}
								host.captured();
							}
						}
					);
				}
			}
		);
	}

	private Bitmap thumb(ContentResolver r, Uri u) {
		try {
			return ThumbnailUtils.extractThumbnail(small(open(r, u), SMALLER), THUMB, THUMB);
		} catch (IOException e) {
			return null;
		}
	}

	/** Opens a photo; the store of photos has several ways to refuse, all told as one. */
	static InputStream open(ContentResolver r, Uri u) throws IOException {
		InputStream in;
		try {
			in = r.openInputStream(u);
		} catch (SecurityException e) {
			throw new IOException("no right to read", e);
		} catch (IllegalStateException e) {
			throw new IOException("still being written", e);
		}
		if (in == null) throw new IOException("no content");
		return in;
	}

	/** Reads a picture this many times smaller, and closes it; null when it cannot be read. */
	static Bitmap small(InputStream in, int times) throws IOException {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inSampleSize = times;
		try {
			return BitmapFactory.decodeStream(in, null, o);
		} finally {
			in.close();
		}
	}

	static void copy(InputStream in, File to) throws IOException {
		try {
			OutputStream out = new FileOutputStream(to);
			try {
				byte[] b = new byte[65536];
				int n;
				while ((n = in.read(b)) > 0) out.write(b, 0, n);
			} finally {
				out.close();
			}
		} finally {
			in.close();
		}
	}

	/** What becomes of a screenshot the user took, told on the main thread. */
	interface Given {
		void got(File f, String mime);
		void lost();
	}

	/** The same as `keep`, for who uses it: it is offered no more. */
	void take(Clips clips, Given then) {
		Uri from = uri;
		String type = mime;
		long when = at;
		done();
		keep(clips, from, type, when, then);
	}

	/** Keeps the screenshot offered with the copied texts, where it is not yet, and leaves it offered. */
	void keep(Clips clips, Given then) {
		if (offers() && clips.captured(at) == null) keep(clips, uri, mime, at, then);
	}

	/** Copies the screenshot where Partage may hand it to the application being typed in, and keeps it with the copied texts. */
	private void keep(final Clips clips, final Uri from, final String type, long when, final Given then) {
		final File f = Partage.fresh(c, type.endsWith("jpeg") ? "jpg" : type.endsWith("webp") ? "webp" : "png");
		final Clips.Clip k = clips.captured(when) != null ? null : clips.expect(f, type, when);
		work.execute(
			new Runnable() {
				@Override
				public void run() {
					Runnable told;
					try {
						copy(open(c.getContentResolver(), from), f);
						final boolean kept = k != null && clips.fill(k, f);
						told = new Runnable() {
							public void run() {
								if (kept) clips.keep(k);
								then.got(f, type);
							}
						};
					} catch (IOException e) {
						Log.w("Clavier", "screenshot", e);
						told = new Runnable() {
							public void run() {
								then.lost();
							}
						};
					}
					hand.post(told);
				}
			}
		);
	}
}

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

/** Watches for a new screenshot while the keyboard is on screen, and keeps the copy it offers. */
final class Captures {

	interface Host {
		void captured();
	}

	private static final int FRESH_S = 180,
		THUMB = 96;
	static final String PERMISSION =
		Build.VERSION.SDK_INT >= 33 ? "android.permission.READ_MEDIA_IMAGES" : Manifest.permission.READ_EXTERNAL_STORAGE;

	private final Context c;
	private final Host host;
	private final Handler hand = new Handler();
	private ContentObserver observer;
	private long seen;
	Bitmap picture;
	Uri uri;
	String mime;

	Captures(Context c, Host host) {
		this.c = c;
		this.host = host;
		seen = Store.prefs(c).getLong("captureSeen", 0);
	}

	static boolean allowed(Context c) {
		return (
			Store.prefs(c).getBoolean("captures", false) &&
			c.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED
		);
	}

	void start() {
		stop();
		if (!allowed(c)) {
			drop();
			return;
		}
		observer = new ContentObserver(hand) {
			@Override
			public void onChange(boolean self) {
				look();
			}
		};
		c.getContentResolver().registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, observer);
		look();
	}

	void stop() {
		if (observer != null) {
			c.getContentResolver().unregisterContentObserver(observer);
			observer = null;
		}
	}

	private void drop() {
		picture = null;
		uri = null;
	}

	/** The offered screenshot was used or refused: it is not offered again. */
	void done() {
		if (uri != null) {
			seen = ContentUris.parseId(uri);
			Store.prefs(c).edit().putLong("captureSeen", seen).apply();
		}
		drop();
	}

	private void look() {
		new Thread("captures") {
			@Override
			public void run() {
				final ContentResolver r = c.getContentResolver();
				String[] cols = {
					MediaStore.Images.Media._ID,
					MediaStore.Images.Media.DATA,
					MediaStore.Images.Media.MIME_TYPE,
				};
				Cursor q = null;
				Uri found = null;
				String type = null;
				try {
					q = r.query(
						MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
						cols,
						MediaStore.Images.Media.DATE_ADDED + " > ?",
						new String[] { String.valueOf(System.currentTimeMillis() / 1000 - FRESH_S) },
						MediaStore.Images.Media.DATE_ADDED + " DESC"
					);
					while (q != null && q.moveToNext() && found == null) {
						String path = String.valueOf(q.getString(1)).toLowerCase(java.util.Locale.ROOT);
						if (path.contains("screenshot") || path.contains("screen_shot") || path.contains("capture")) {
							if (q.getLong(0) != seen) {
								found = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, q.getLong(0));
								type = q.getString(2);
							} else break;
						}
					}
				} catch (SecurityException e) {
					Log.w("Clavier", "screenshots", e);
				} finally {
					if (q != null) q.close();
				}
				final Uri u = found;
				final String m = type == null ? "image/png" : type;
				final Bitmap b = u == null || u.equals(uri) ? picture : thumb(r, u);
				hand.post(
					new Runnable() {
						public void run() {
							if (u == null || b == null) drop();
							else {
								uri = u;
								mime = m;
								picture = b;
							}
							host.captured();
						}
					}
				);
			}
		}.start();
	}

	private Bitmap thumb(ContentResolver r, Uri u) {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inSampleSize = 8;
		InputStream in = null;
		try {
			in = r.openInputStream(u);
			return ThumbnailUtils.extractThumbnail(BitmapFactory.decodeStream(in, null, o), THUMB, THUMB);
		} catch (IOException e) {
			return null;
		} finally {
			// Still being written: the observer calls again.
			if (in != null) try {
				in.close();
			} catch (IOException e) {
				Log.w("Clavier", "screenshot", e);
			}
		}
	}

	/** Copies the screenshot where Partage may hand it to the application being typed in. */
	Uri copy() throws IOException {
		String name = "capture." + (mime.endsWith("jpeg") ? "jpg" : mime.endsWith("webp") ? "webp" : "png");
		File f = new File(c.getCacheDir(), name);
		InputStream in = c.getContentResolver().openInputStream(uri);
		OutputStream out = new FileOutputStream(f);
		try {
			byte[] b = new byte[65536];
			int n;
			while ((n = in.read(b)) > 0) out.write(b, 0, n);
		} finally {
			in.close();
			out.close();
		}
		return new Uri.Builder()
			.scheme("content")
			.authority(Partage.authority(c))
			.appendPath(name)
			.appendQueryParameter("t", String.valueOf(f.lastModified()))
			.build();
	}
}

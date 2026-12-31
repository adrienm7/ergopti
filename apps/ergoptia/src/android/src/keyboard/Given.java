package keyboard;

import android.content.ContentResolver;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;

/** A file another application gives: it may answer nothing, refuse, or never end. */
final class Given {

	/** A file of settings, of words or of a layout is never this large. */
	static final int MOST = 8 << 20;

	private Given() {}

	static InputStream open(ContentResolver from, Uri u) throws IOException {
		InputStream in;
		try {
			in = from.openInputStream(u);
		} catch (SecurityException e) {
			throw new IOException("accès refusé", e);
		}
		if (in == null) throw new IOException("fichier inaccessible");
		return in;
	}

	static byte[] read(ContentResolver from, Uri u) throws IOException {
		return whole(open(from, u));
	}

	/** All of it, then closes it. */
	static byte[] whole(InputStream in) throws IOException {
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		byte[] b = new byte[65536];
		int n;
		try {
			while ((n = in.read(b)) > 0) {
				o.write(b, 0, n);
				if (o.size() > MOST) throw new IOException("fichier trop gros");
			}
		} finally {
			in.close();
		}
		return o.toByteArray();
	}

	/** The name of the file as its application shows it, or the end of its address. */
	static String name(ContentResolver from, Uri u) {
		String last = u.getLastPathSegment();
		try {
			Cursor c = from.query(u, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null);
			if (c != null) try {
				if (c.moveToFirst() && !c.isNull(0)) return c.getString(0);
			} finally {
				c.close();
			}
		} catch (RuntimeException e) {
			// An application that does not say it may still give its file.
			android.util.Log.i("Clavier", "name of a file: " + e);
		}
		return last == null ? "" : last.substring(last.lastIndexOf('/') + 1);
	}
}

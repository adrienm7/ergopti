package keyboard;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;

/** Lets one application read the screenshot or the logs the user sent to it, and nothing else. */
public final class Partage extends ContentProvider {

	/** The authority of the manifest: the application's identifier and this suffix. */
	static String authority(android.content.Context c) {
		return c.getPackageName() + ".partage";
	}

	static final String GIVEN = "given-";

	/**
	 * A file for the picture about to be given, under a name that never served: the address an application received for
	 * one picture never opens another. The one before goes away.
	 */
	static File fresh(android.content.Context c, String type) {
		return fresh(c, GIVEN, type);
	}

	static File fresh(android.content.Context c, String name, String type) {
		return fresh(c, name, type, true);
	}

	/**
	 * The same.
	 *
	 * @param name Says whether what it will hold is encrypted (Sealed).
	 * @param alone Whether those before go away: the pictures given together stay together.
	 */
	static File fresh(android.content.Context c, String name, String type, boolean alone) {
		File[] old = c.getCacheDir().listFiles();
		long at = System.currentTimeMillis();
		if (old != null) for (File f : old) {
			String n = f.getName();
			if (!n.startsWith(GIVEN) && !n.startsWith(Sealed.GIVEN)) continue;
			at = Math.max(at, Long.parseLong(n.substring(n.indexOf('-') + 1, n.indexOf('.'))) + 1);
			if (alone && !f.delete()) Logger.warn("share", "picture not deleted");
		}
		return new File(c.getCacheDir(), name + at + "." + type);
	}

	private File file(Uri u) throws FileNotFoundException {
		String n = u.getLastPathSegment();
		if (
			n == null ||
			!(n.matches("(capture|image|given|sealed|lent)-\\d+\\.(png|jpe?g|webp|gif|heic|avif)") || LogsPage.names(n))
		) throw new FileNotFoundException("unknown file");
		// The one just taken, or one kept with the copied texts.
		return new File(
			n.startsWith(GIVEN) || n.startsWith(Sealed.GIVEN) || LogsPage.names(n)
				? getContext().getCacheDir()
				: Clips.pictures(getContext()),
			n
		);
	}

	/** The address of a screenshot, that an application may read once it is given to it. */
	static Uri uri(android.content.Context c, File f) {
		return new Uri.Builder()
			.scheme("content")
			.authority(authority(c))
			.appendPath(f.getName())
			.appendQueryParameter("t", String.valueOf(f.lastModified()))
			.build();
	}

	@Override
	public boolean onCreate() {
		return true;
	}

	@Override
	public String getType(Uri u) {
		String n = String.valueOf(u.getLastPathSegment());
		return LogsPage.names(n) ? LogsPage.MIME : ClipPictures.mime(n);
	}

	@Override
	public ParcelFileDescriptor openFile(Uri u, String mode) throws FileNotFoundException {
		File f = file(u);
		return Sealed.is(f) ? Sealed.piped(f) : ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY);
	}

	@Override
	public Cursor query(Uri u, String[] cols, String s, String[] a, String o) {
		try {
			File f = file(u);
			MatrixCursor c = new MatrixCursor(new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE });
			// Nobody knows the length of an encrypted one before it is read.
			c.addRow(new Object[] { f.getName(), Sealed.is(f) ? null : (Long) f.length() });
			return c;
		} catch (FileNotFoundException e) {
			return null;
		}
	}

	@Override
	public Uri insert(Uri u, ContentValues v) {
		throw new UnsupportedOperationException();
	}

	@Override
	public int delete(Uri u, String s, String[] a) {
		throw new UnsupportedOperationException();
	}

	@Override
	public int update(Uri u, ContentValues v, String s, String[] a) {
		throw new UnsupportedOperationException();
	}
}

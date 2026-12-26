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

/** Lets one application read the screenshot the user sent to it, and nothing else. */
public final class Partage extends ContentProvider {

	/** The authority of the manifest: the application's identifier and this suffix. */
	static String authority(android.content.Context c) {
		return c.getPackageName() + ".partage";
	}

	private File file(Uri u) throws FileNotFoundException {
		String n = u.getLastPathSegment();
		if (
			n == null || !n.matches("capture(-\\d+)?\\.(png|jpg|webp)|web\\.(gif|png|jpeg|webp)")
		) throw new FileNotFoundException("unknown file");
		// The one just taken, or one kept with the copied texts.
		return new File(n.indexOf('-') < 0 ? getContext().getCacheDir() : Clips.pictures(getContext()), n);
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
		return n.endsWith("gif")
			? "image/gif"
			: n.endsWith("jpg") || n.endsWith("jpeg")
				? "image/jpeg"
				: n.endsWith("webp")
					? "image/webp"
					: "image/png";
	}

	@Override
	public ParcelFileDescriptor openFile(Uri u, String mode) throws FileNotFoundException {
		return ParcelFileDescriptor.open(file(u), ParcelFileDescriptor.MODE_READ_ONLY);
	}

	@Override
	public Cursor query(Uri u, String[] cols, String s, String[] a, String o) {
		try {
			File f = file(u);
			MatrixCursor c = new MatrixCursor(new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE });
			c.addRow(new Object[] { f.getName(), f.length() });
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

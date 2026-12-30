package keyboard;

import android.content.Context;
import java.io.ByteArrayOutputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import org.json.JSONException;

/**
 * The layouts of the library, a file for each first letter of their names. Alone, each is too short to be compressed well,
 * and eight hundred files weigh on the APK by their names alone; all together, choosing one would read them all. A line of
 * a file is « name, tab, layout ».
 */
final class Packs {

	/** Where the files come from: the application, or a folder for a test without a phone. */
	interface Files {
		InputStream open(String path) throws IOException;
	}

	private static final String FOLDER = "layouts/";

	private Packs() {}

	static Layout layout(final Context c, String id) throws IOException {
		return layout(
			new Files() {
				public InputStream open(String path) throws IOException {
					return c.getAssets().open(path);
				}
			},
			id
		);
	}

	static Layout layout(Files from, String id) throws IOException {
		if (!id.isEmpty()) try {
			InputStream in = from.open(FOLDER + id.charAt(0) + ".txt");
			try {
				String found = line(in, (id + '\t').getBytes("UTF-8"));
				// A board of big keys comes as JSON, with the places of its keys.
				if (found != null) return found.startsWith("{") ? Layout.parse(id, found) : Layout.carried(id, found);
			} finally {
				in.close();
			}
		} catch (JSONException e) {
			throw new IOException("layout " + id, e);
		} catch (FileNotFoundException e) {
			// No layout begins with this letter.
		}
		throw new FileNotFoundException("layout " + id);
	}

	private static final int BUFFER = 8192;

	/** The rest of the line that begins so, or null. Its neighbors go by as bytes: as texts they would cost more than it. */
	private static String line(InputStream in, byte[] begins) throws IOException {
		ByteArrayOutputStream kept = new ByteArrayOutputStream(BUFFER);
		byte[] b = new byte[BUFFER];
		// How many bytes of the beginning this line has so far, or -1 once it has another one.
		int same = 0;
		for (int n = in.read(b); n > 0; n = in.read(b)) for (int i = 0; i < n; ) {
			int end = i;
			while (end < n && b[end] != '\n') end++;
			for (; same >= 0 && same < begins.length && i < end; i++) same = b[i] == begins[same] ? same + 1 : -1;
			if (same == begins.length) kept.write(b, i, end - i);
			if (end < n) {
				if (same == begins.length) return kept.toString("UTF-8");
				same = 0;
			}
			i = end + 1;
		}
		return null;
	}
}

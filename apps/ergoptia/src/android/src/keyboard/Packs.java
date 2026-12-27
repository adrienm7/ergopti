package keyboard;

import android.content.Context;
import java.io.BufferedReader;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * The layouts of the library, several to a file. Alone, each is too short to be compressed well, and eight hundred files
 * weigh on the APK by their names alone; all together, choosing one would read them all. A pack holds a few neighbors by
 * name, one « name, tab, layout » to a line, and packs.txt the first name of each pack.
 */
final class Packs {

	/** Where the files come from: the application, or a folder for a test without a phone. */
	interface Files {
		InputStream open(String path) throws IOException;
	}

	private static final String FOLDER = "layouts/",
		FIRSTS = FOLDER + "packs.txt";

	private Packs() {}

	static String layout(final Context c, String id) throws IOException {
		return layout(
			new Files() {
				public InputStream open(String path) throws IOException {
					return c.getAssets().open(path);
				}
			},
			id
		);
	}

	static String layout(Files from, String id) throws IOException {
		int at = Collections.binarySearch(lines(from, FIRSTS), id);
		// Between two first names, the layout is in the pack of the one before.
		if (at < 0) at = -at - 2;
		if (at >= 0) {
			BufferedReader r = reader(from, FOLDER + at + ".txt");
			try {
				for (String l = r.readLine(); l != null; l = r.readLine()) if (
					l.length() > id.length() && l.charAt(id.length()) == '\t' && l.startsWith(id)
				) return l.substring(id.length() + 1);
			} finally {
				r.close();
			}
		}
		throw new FileNotFoundException("layout " + id);
	}

	private static List<String> lines(Files from, String path) throws IOException {
		List<String> all = new ArrayList<String>();
		BufferedReader r = reader(from, path);
		try {
			for (String l = r.readLine(); l != null; l = r.readLine()) all.add(l);
		} finally {
			r.close();
		}
		return all;
	}

	private static BufferedReader reader(Files from, String path) throws IOException {
		return new BufferedReader(new InputStreamReader(from.open(path), "UTF-8"));
	}
}

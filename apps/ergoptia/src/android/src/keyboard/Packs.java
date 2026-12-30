package keyboard;

import android.content.Context;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import org.json.JSONException;

/**
 * The layouts, a line for each: « name, tab, layout ». The usual ones are in the application, a file for each first
 * letter of their names: all together, each opening would unpack them all to find one. The hundreds of
 * others come in one file (LanguageFiles.java): the one in use is then kept apart, or each opening would unpack them all.
 */
final class Packs {

	private static final String USUAL = "layouts/",
		KEPT = "layout.",
		KIND = "layouts";
	/** The parts of the file of the others: the list of all, their scores, then the layouts. */
	static final int INDEX = 0,
		SCORES = 1,
		LAYOUTS = 2;

	private Packs() {}

	/** The file of the layouts the application does not carry; null until it is there. */
	static File others(Context c) {
		return LanguageFiles.stored(c, KIND, FileCatalog.ALL);
	}

	static Layout layout(Context c, String id) throws IOException {
		String found = usual(c, id);
		if (found == null) found = other(c, id);
		if (found == null) throw new FileNotFoundException("layout " + id);
		return parsed(id, found);
	}

	/** A layout of the application, or null. */
	private static String usual(Context c, String id) throws IOException {
		if (id.isEmpty()) return null;
		try {
			return line(c.getAssets().open(USUAL + id.charAt(0) + ".txt"), id);
		} catch (FileNotFoundException e) {
			// None of them begins with this letter.
			return null;
		}
	}

	/** Our own layout under the name of one that is still to come: the keys write meanwhile. */
	static Layout standIn(Context c, String id) throws IOException {
		return parsed(id, usual(c, Store.LAYOUT));
	}

	static Layout parsed(String id, String found) throws IOException {
		try {
			// A board of big keys comes as JSON, with the places of its keys.
			return found.startsWith("{") ? Layout.parse(id, found) : Layout.carried(id, found);
		} catch (JSONException e) {
			throw new IOException("layout " + id, e);
		}
	}

	/** A layout of the file that came, kept apart once found. */
	private static String other(Context c, String id) throws IOException {
		File all = others(c);
		if (all == null || !id.matches("[\\w.-]+")) return null;
		File apart = new File(c.getCodeCacheDir(), KEPT + all.getName() + "." + id);
		if (apart.isFile()) return Store.text(apart);
		String found = line(LanguageFile.from(all, LAYOUTS), id);
		if (found == null) return null;
		LanguageFiles.keep(c, apart, found);
		return found;
	}

	/** Deletes the layouts kept from a file that left. */
	static void clean(Context c) {
		File all = others(c);
		for (File f : LanguageFiles.in(c.getCodeCacheDir())) {
			boolean stays = all != null && f.getName().startsWith(KEPT + all.getName());
			if (f.getName().startsWith(KEPT) && !stays) LanguageFiles.delete(f);
		}
	}

	/** The layout of this name in a list, or null. */
	static String line(InputStream in, String id) throws IOException {
		try {
			return line(in, (id + '\t').getBytes("UTF-8"));
		} finally {
			in.close();
		}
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

package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipInputStream;

/**
 * The pictures of the themes and of the styles of emojis, in one small file. The complete app holds it and asks nobody.
 * The light one takes it from the release, once a page shows them or a theme with a picture is worn; until then a theme
 * has its colors alone.
 */
final class Drawings {

	private static final String NAMED = "pictures-",
		ENDING = ".zip";
	/** Enough of the digest to tell the files of two versions apart. */
	private static final int DIGITS = Shared.Tuning.SCENE_NAMED;

	/** The file inside the complete app, as make-assets.mjs names it. */
	private static final String INSIDE = "pictures.zip";

	/** Opens the file inside the app. */
	interface Within {
		/** Throws FileNotFoundException in the light app. */
		InputStream open(Context c) throws IOException;
	}

	private static final Within ASSET = new Within() {
		public InputStream open(Context c) throws IOException {
			return c.getAssets().open(INSIDE);
		}
	};
	/** A test gives its own; null, that of the app. */
	static Within within;

	/** The list of the app: where the file is, then its line. A test gives its own. */
	static String list;
	/** Told on the main thread: a status changed, for the page that shows it, and the pictures came, for the keyboard. */
	static Runnable changed, arrived;
	/** Whether a page showed them since this program began. */
	private static boolean shown;

	private Drawings() {}

	static final Downloads FILES = new Downloads("Dessins", "pictures.part") {
		@Override
		List<Offer> offers(Context c) {
			return complete(c) ? new ArrayList<Offer>() : read(list == null ? Store.asset(c, "pictures.tsv") : list);
		}

		@Override
		boolean wanted(Context c, String code) {
			return shown || worn(c);
		}

		@Override
		File file(Context c, Offer o) {
			return new File(c.getFilesDir(), NAMED + o.digest.substring(0, DIGITS) + ENDING);
		}

		/** They stay once they came: they weigh less than a photo. Those of an earlier version leave. */
		@Override
		void clear(Context c, String code, File but) {
			if (but != null) for (File f : stored(c)) if (!f.equals(but)) Store.drop(f);
		}

		@Override
		byte[] carried(Context c, String name, int most) throws IOException {
			return Store.bytes(c, name);
		}

		@Override
		void changed() {
			if (changed != null) changed.run();
		}

		@Override
		void arrived() {
			if (arrived != null) arrived.run();
		}
	};

	/** A page shows them: they come if they are not there. */
	static void show(Context c) {
		shown = true;
		FILES.sync(c.getApplicationContext());
	}

	/** Forgets that a page showed them, for a test. */
	static void unseen() {
		shown = false;
	}

	private static boolean worn(Context c) {
		SharedPreferences p = Store.prefs(c);
		return drawn(Palette.theme(p)) || drawn(p.getString(Palette.NIGHT, Shared.Defaults.THEME_NIGHT));
	}

	/** Whether a theme has a picture. */
	private static boolean drawn(String theme) {
		int i = Arrays.asList(Palette.READY).indexOf(theme);
		return i >= 0 && !Shared.Themes.READY_SCENE[i].isEmpty();
	}

	private static InputStream inside(Context c) throws IOException {
		return (within == null ? ASSET : within).open(c);
	}

	/** Whether the app holds the pictures: it then never asks the network for them. */
	static boolean complete(Context c) {
		try {
			inside(c).close();
			return true;
		} catch (IOException e) {
			return false;
		}
	}

	private static List<File> stored(Context c) {
		List<File> all = new ArrayList<File>();
		for (String n : c.fileList()) if (n.startsWith(NAMED)) all.add(new File(c.getFilesDir(), n));
		return all;
	}

	/** The file on the phone: this version's, or that of an earlier one until it comes; null without any. */
	private static File file(Context c) {
		for (Downloads.Offer o : FILES.offers(c)) if (FILES.file(c, o).isFile()) return FILES.file(c, o);
		List<File> former = stored(c);
		return former.isEmpty() ? null : former.get(0);
	}

	/** Which file is there, for who keeps what it drew from it; nothing until one came. */
	static String version(Context c) {
		if (complete(c)) return INSIDE;
		File f = file(c);
		return f == null ? "" : f.getName();
	}

	/** A picture by its name; null while it is not on the phone. */
	static byte[] read(Context c, String name) throws IOException {
		return complete(c) ? found(inside(c), name) : came(c, name);
	}

	/** Reads the file of the app from its beginning: it is small, and nothing copies it on the phone. */
	private static byte[] found(InputStream file, String name) throws IOException {
		ZipInputStream all = new ZipInputStream(file);
		try {
			for (ZipEntry one = all.getNextEntry(); one != null; one = all.getNextEntry()) if (one.getName().equals(name)) {
				ByteArrayOutputStream bytes = new ByteArrayOutputStream();
				byte[] part = new byte[1 << 13];
				for (int n = all.read(part); n > 0; n = all.read(part)) bytes.write(part, 0, n);
				return bytes.toByteArray();
			}
			return null;
		} finally {
			all.close();
		}
	}

	private static byte[] came(Context c, String name) throws IOException {
		File f = file(c);
		if (f == null) return null;
		ZipFile all = new ZipFile(f);
		try {
			ZipEntry one = all.getEntry(name);
			if (one == null) return null;
			byte[] bytes = new byte[(int) one.getSize()];
			InputStream in = all.getInputStream(one);
			for (int at = 0; at < bytes.length; ) at += in.read(bytes, at, bytes.length - at);
			return bytes;
		} finally {
			all.close();
		}
	}
}

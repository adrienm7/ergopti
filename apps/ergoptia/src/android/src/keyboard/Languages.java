package keyboard;

import android.content.Context;
import android.util.Log;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.GZIPInputStream;

/**
 * The words of the languages the user writes. The app carries none: each is a file published beside it, in the same
 * release, that comes by itself once its language is chosen, and goes when it no longer is. Downloads.java brings them.
 * The words of an earlier version serve until those of this one are there: the engine refuses a format it does not know.
 */
final class Languages {

	/** Their code and name, in the order of the list. */
	static final String[][] ALL = {
		{ "fr", "Français" },
		{ "en", "Anglais" },
		{ "de", "Allemand" },
		{ "es", "Espagnol" },
		{ "it", "Italien" },
		{ "pt", "Portugais" },
		{ "nl", "Néerlandais" },
	};

	/** Where a language stands in the list. */
	static int place(String code) {
		for (int i = 0; i < ALL.length; i++) if (ALL[i][0].equals(code)) return i;
		throw new IllegalArgumentException(code);
	}

	/** Whether this version knows a language. */
	static boolean has(String code) {
		for (String[] l : ALL) if (l[0].equals(code)) return true;
		return false;
	}

	static String named(String code) {
		return ALL[place(code)][1];
	}

	/** The most a file may hold once unpacked. */
	private static final int UNPACKED_MOST = 16 << 20;
	private static final int LENGTH_MOST = String.valueOf(UNPACKED_MOST).length();
	/** Bytes of a packed file read at once: 512 without it, thousands of calls. */
	private static final int READ_AT_ONCE = 1 << 16;
	private static final String PACKED = ".gz",
		PREPARED = ".bin";
	/** Enough of the digest to tell the files of two versions apart. */
	private static final int NAMED = 16;

	/** The list of the app: where the files are, then one line for each. A test gives its own. */
	static String list;
	/** Reads a file the app carries; a test gives its own. */
	static Web.Net carried;
	/** Told on the main thread: a status changed, for the page that shows them, and words came, for the keyboard. */
	static Runnable changed, arrived;

	private Languages() {}

	/** What this version offers; nothing in a build that no release publishes. */
	static List<Downloads.Offer> offers(Context c) {
		String text = list;
		try {
			if (text == null) text = Store.asset(c, "words/downloads.tsv");
		} catch (IOException e) {
			throw new IllegalStateException("downloads", e);
		}
		return Downloads.read(text);
	}

	// ----- The files -----

	private static String name(String code) {
		return "words-" + code + "-";
	}

	private static File file(Context c, Downloads.Offer o) {
		return new File(c.getFilesDir(), name(o.code) + o.digest.substring(0, NAMED) + PACKED);
	}

	/** The files of a folder that hold the words of a language, whole. */
	private static List<File> of(File folder, String code, String end) {
		List<File> r = new ArrayList<File>();
		File[] all = folder.listFiles();
		if (all != null) for (File f : all) if (f.getName().startsWith(name(code)) && f.getName().endsWith(end)) r.add(f);
		return r;
	}

	/** The words of a language on the phone, those of an earlier version included; null without any. */
	static File stored(Context c, String code) {
		List<File> all = of(c.getFilesDir(), code, PACKED);
		return all.isEmpty() ? null : all.get(0);
	}

	/** Where the form the engine opens in a moment goes: a name for each version of the words, so none is taken for another. */
	static File prepared(Context c, File words) {
		return new File(c.getCodeCacheDir(), words.getName().replace(PACKED, PREPARED));
	}

	/** Deletes the words of a language, but this file. */
	private static void clear(Context c, String code, File but) {
		List<File> all = of(c.getFilesDir(), code, PACKED);
		all.addAll(of(c.getCodeCacheDir(), code, PREPARED));
		for (File f : all) if (!f.equals(but) && !f.delete()) Log.w("Clavier", f + " not deleted");
	}

	/**
	 * The words of a file, then those it expects after others. Each part is unpacked where it stays: megabytes that no copy
	 * passes through, since this is most of what the first opening after an install waits for.
	 */
	static byte[][] read(File words) throws IOException {
		int all = unpacked(words);
		DataInputStream in = new DataInputStream(new GZIPInputStream(new FileInputStream(words), READ_AT_ONCE));
		try {
			String length = line(in);
			int one = Integer.parseInt(length),
				two = all - length.length() - 1 - one;
			if (one < 0 || two < 0) throw new IOException("cut short");
			byte[] first = new byte[one],
				second = new byte[two];
			in.readFully(first);
			in.readFully(second);
			// Reading past the end is what checks the sum of the whole file.
			if (in.read() >= 0) throw new IOException("longer than it says");
			return new byte[][] { first, second };
		} catch (NumberFormatException e) {
			throw new IOException("no length", e);
		} finally {
			in.close();
		}
	}

	/** How long a file is once unpacked, which its last bytes tell. */
	private static int unpacked(File words) throws IOException {
		RandomAccessFile f = new RandomAccessFile(words, "r");
		try {
			f.seek(Math.max(0, f.length() - Integer.BYTES));
			int bytes = Integer.reverseBytes(f.readInt());
			if (bytes < 0 || bytes > UNPACKED_MOST) throw new IOException("too large");
			return bytes;
		} finally {
			f.close();
		}
	}

	/** A file starts with the length of its first part, on a line. */
	private static String line(DataInputStream in) throws IOException {
		StringBuilder r = new StringBuilder();
		for (int b; (b = in.readUnsignedByte()) != '\n'; ) {
			if (r.length() == LENGTH_MOST) throw new IOException("no length");
			r.append((char) b);
		}
		return r.toString();
	}

	// ----- The downloads -----

	static final Downloads FILES = new Downloads("Mots", "words.part") {
		@Override
		List<Offer> offers(Context c) {
			return Languages.offers(c);
		}

		@Override
		boolean wanted(Context c, String code) {
			return Predictor.uses(c, code);
		}

		@Override
		File file(Context c, Offer o) {
			return Languages.file(c, o);
		}

		@Override
		void clear(Context c, String code, File but) {
			Languages.clear(c, code, but);
		}

		@Override
		byte[] carried(Context c, String name, int most) throws IOException {
			return carried == null ? Store.bytes(c, name) : carried.read(name, most);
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

	/** Makes the files follow the languages the user chose: the missing ones start to come, the others leave. */
	static void sync(Context any) {
		Context c = any.getApplicationContext();
		for (String[] g : ALL) if (!Predictor.uses(c, g[0])) clear(c, g[0], null);
		FILES.sync(c);
	}

	/** What to say under the name of a language: how far it is, or what it waits for. Nothing once its words are there. */
	static String status(Context c, String code) {
		String s = FILES.status(c, code);
		return s.isEmpty() && Predictor.uses(c, code) && stored(c, code) == null && offers(c).isEmpty()
			? "Cette version d’essai n’a pas ces mots"
			: s;
	}
}

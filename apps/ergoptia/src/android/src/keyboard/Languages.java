package keyboard;

import android.content.Context;
import java.io.File;
import java.io.IOException;

/**
 * The words of the languages the user writes. Each language is a file of its own, that comes by itself once it is chosen
 * and goes when it no longer is (LanguageFiles.java). The words of an earlier version serve until those of the signed list
 * are there: the engine refuses a format it does not know.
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

	static String named(String code) {
		return ALL[place(code)][1];
	}

	private static final String KIND = "words",
		PACKED = ".gz",
		PREPARED = ".bin",
		REFUSED = ".refused";
	/** The parts of a file: its words, those it expects after others, and those it never offers. */
	private static final int NEVER_OFFERED = 2;

	private Languages() {}

	/** How the versions before the signed list named the words: they serve until those of the list are there. */
	private static String former(String code) {
		return "words-" + code + "-";
	}

	private static File first(File folder, String begins) {
		for (File f : LanguageFiles.in(folder))
			if (f.getName().startsWith(begins) && f.getName().endsWith(PACKED)) return f;
		return null;
	}

	/** The words of a language on the phone, those of an earlier version included; null without any. */
	static File stored(Context c, String code) {
		File now = LanguageFiles.stored(c, KIND, code);
		return now == null ? first(c.getFilesDir(), former(code)) : now;
	}

	/** Where the form the engine opens in a moment goes: a name for each version of the words, so none is taken for another. */
	static File prepared(Context c, File words) {
		return new File(c.getCodeCacheDir(), words.getName().replace(PACKED, PREPARED));
	}

	/** Deletes the words of an earlier version that no longer serve, and what was made from words that left. */
	static void clean(Context c) {
		for (String[] l : ALL) {
			File old = first(c.getFilesDir(), former(l[0]));
			if (
				old != null && (!Predictor.uses(c, l[0]) || LanguageFiles.stored(c, KIND, l[0]) != null)
			) LanguageFiles.delete(old);
			File words = stored(c, l[0]);
			String kept = words == null ? null : words.getName().replace(PACKED, "");
			for (File f : LanguageFiles.in(c.getCodeCacheDir())) {
				String name = f.getName();
				boolean its = name.startsWith(KIND + "." + l[0] + ".") || name.startsWith(former(l[0]));
				boolean ends = name.endsWith(PREPARED) || name.endsWith(REFUSED);
				if (its && ends && (kept == null || !name.startsWith(kept))) LanguageFiles.delete(f);
			}
		}
	}

	/** The words of a file, those it expects after others, and those it never offers unless they are asked for. */
	static byte[][] read(File words) throws IOException {
		return LanguageFile.read(words);
	}

	/**
	 * The coarse words of a language, one to a line. They are kept apart once read: they come after megabytes, which every
	 * start would unpack for a few hundred words.
	 */
	static String refused(Context c, File words) throws IOException {
		File apart = new File(c.getCodeCacheDir(), words.getName().replace(PACKED, REFUSED));
		if (apart.isFile()) return Store.text(apart);
		String all = new String(LanguageFile.part(words, NEVER_OFFERED), "UTF-8");
		LanguageFiles.keep(c, apart, all);
		return all;
	}

	/** What to say under the name of a language: how far it is, or what it waits for. Nothing once its words are there. */
	static String status(Context c, String code) {
		return Predictor.uses(c, code) ? LanguageFiles.status(c, KIND, code) : "";
	}
}

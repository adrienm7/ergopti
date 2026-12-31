package keyboard;

import android.content.Context;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;

/** What the site's analyzer measures on every layout, in French and in English: ten fingers on a computer keyboard. */
final class Scores {

	/** The columns of scores.tsv: the overall score, then what makes it. */
	static final int TOTAL = 0,
		UNSUPPORTED = 6;
	/** What a list can be sorted by after the last used and the name: its column, its name, and whether less is better. */
	static final int[] COLUMNS = { TOTAL, 1, 2, 3, 4, 5 };
	static final String[] NAMES = {
		"Performance",
		"Doigts répétés",
		"Écarts latéraux",
		"Distance",
		"Alternance",
		"Roulements",
	};
	/** What each says, and which end is the better one. */
	static final String[] HELP = {
		"Note de l’ensemble : plus elle est haute, mieux c’est",
		"Moins le même doigt tape deux fois de suite, mieux c’est",
		"Moins l’index s’écarte de sa colonne, mieux c’est",
		"Moins les doigts font de chemin, mieux c’est",
		"Plus les deux mains tapent à tour de rôle, mieux c’est",
		"Plus les doigts d’une main s’enchaînent, mieux c’est",
	};
	private static final boolean[] LESS = { false, true, true, true, false, false };
	private static final String[] UNITS = { "", " %", " %", " mm", " %", " %" };
	/** A layout writes a language when it lacks at most this share of its characters, in percent. */
	private static final float LACKING = .1f;

	private static Scores loaded;
	/** The file they were read from; null for those of the application, which has the usual layouts alone. */
	private static File from;
	private final Map<String, float[]> all = new HashMap<String, float[]>();

	static synchronized Scores of(Context c) {
		File others = Packs.others(c);
		if (loaded != null && (others == null ? from == null : others.equals(from))) return loaded;
		loaded = new Scores(text(c, others));
		from = others;
		return loaded;
	}

	/** The scores that came with the layouts; those of the application when that file cannot be read, until it comes again. */
	private static String text(Context c, File others) {
		if (others != null) try {
			return new String(LanguageFile.part(others, Shared.LanguageFiles.PART_LAYOUTS_SCORES), "UTF-8");
		} catch (IOException e) {
			Log.w("Clavier", "scores", e);
		}
		try {
			return Store.asset(c, "scores.tsv");
		} catch (IOException e) {
			throw new IllegalStateException("scores", e);
		}
	}

	private Scores(String tsv) {
		for (String line : tsv.split("\n")) {
			String[] f = line.split("\t");
			float[] v = new float[f.length - 2];
			for (int i = 0; i < v.length; i++) v[i] = Float.parseFloat(f[i + 2]);
			all.put(f[0] + " " + f[1], v);
		}
	}

	/** A measure in one language, or the mean of both; NaN for a layout nobody measured. */
	float value(String id, String language, int column) {
		if (language.isEmpty()) return (value(id, "fr", column) + value(id, "en", column)) / 2;
		float[] v = all.get(id + " " + language);
		return v == null ? Float.NaN : v[column];
	}

	boolean writes(String id, String language) {
		return value(id, language, UNSUPPORTED) <= LACKING;
	}

	/** The order of two layouts for a sort, the best first and the unmeasured last. */
	int compare(String a, String b, String language, int sort) {
		float x = value(a, language, COLUMNS[sort]),
			y = value(b, language, COLUMNS[sort]);
		if (Float.isNaN(x) || Float.isNaN(y)) return Float.isNaN(x) == Float.isNaN(y) ? 0 : Float.isNaN(x) ? 1 : -1;
		return LESS[sort] ? Float.compare(x, y) : Float.compare(y, x);
	}

	/** A measure as it is shown beside a layout, without its name. */
	String figure(String id, String language, int sort) {
		float v = value(id, language, COLUMNS[sort]);
		return Float.isNaN(v)
			? "non mesurée"
			: String.format(java.util.Locale.FRANCE, COLUMNS[sort] == TOTAL ? "%.0f" : "%.1f", v) + UNITS[sort];
	}
}

package keyboard;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.fonts.Font;
import android.graphics.fonts.FontStyle;
import android.graphics.fonts.SystemFonts;
import android.graphics.text.PositionedGlyphs;
import android.graphics.text.TextRunShaper;
import android.os.Build;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * The fonts of the keys. The usual one is that of the device, whichever its user chose in the settings of Android; the
 * others are the styles of Android, those the app carries, every font of the phone, and a file of the user. A letter that
 * a font lacks is drawn by Android with its own.
 */
final class Fonts {

	static final String FONT = "font",
		/** The font of a file the user gave. */
		OWN = "file";
	/** What comes before the path of a font of the phone. */
	private static final String PHONE = "phone:";
	/** Where the fonts of the app are among its files. */
	private static final String FOLDER = "fonts/";
	/** The letters that a font of the phone must have to be offered: an alphabet of its own leaves the keys as they are. */
	private static final String LATIN = "a";

	/** A font the app carries: what the user reads to choose it. */
	static final class Carried {

		final String id, help, credit;

		private Carried(String line) {
			String[] f = line.split("\t");
			id = f[0];
			help = f[1];
			credit = f[2];
		}
	}

	/** The last font opened, kept from one drawing of the keys to the next. */
	private static String opened;
	private static Typeface face;

	private Fonts() {}

	/** The room asked between two letters, for each unit of their size. */
	static float space(android.content.SharedPreferences s) {
		return s.getInt("letterSpace", Shared.Defaults.LETTER_SPACE) / 100f;
	}

	/** The font of this choice; that of the device for a font that is no longer there. */
	static Typeface family(Context c, String id) {
		// Asked by its name, it would be Android's own instead of the user's.
		if (id.equals(Shared.Defaults.FONT)) return Typeface.DEFAULT;
		if (!id.equals(opened)) {
			face = open(c, id);
			opened = id;
		}
		return face;
	}

	/** The font of the device a little bolder, for the names of the pages: asked by its name it would be Android's own. */
	static Typeface medium() {
		return Build.VERSION.SDK_INT < Build.VERSION_CODES.P
			? Typeface.DEFAULT_BOLD
			: Typeface.create(Typeface.DEFAULT, FontStyle.FONT_WEIGHT_MEDIUM, false);
	}

	private static Typeface open(Context c, String id) {
		Typeface t = null;
		if (id.equals(OWN)) t = of(own(c));
		else if (id.startsWith(PHONE)) t = of(new File(id.substring(PHONE.length())));
		else {
			for (Carried f : carried(c))
				if (f.id.equals(id)) t = new Typeface.Builder(c.getAssets(), FOLDER + id + ".ttf").build();
			if (t == null) return Typeface.create(id, Typeface.NORMAL);
		}
		return t == null ? Typeface.DEFAULT : t;
	}

	/** The font of a file, or null when Android reads none there. */
	static Typeface of(File f) {
		if (!f.isFile()) return null;
		try {
			return new Typeface.Builder(f).build();
		} catch (RuntimeException e) {
			android.util.Log.w("Clavier", f + " is no font", e);
			return null;
		}
	}

	/** The fonts of the app, in the order of the shared catalog. */
	static List<Carried> carried(Context c) {
		List<Carried> r = new ArrayList<Carried>();
		for (String line : Store.asset(c, "fonts.tsv").trim().split("\n")) r.add(new Carried(line));
		return r;
	}

	/** Every font of the phone that writes our letters, upright and of the usual weight: its name, then its choice. */
	static Map<String, String> phone() {
		Map<String, String> r = new TreeMap<String, String>(String.CASE_INSENSITIVE_ORDER);
		// Before Android 10 no application can ask which there are.
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return r;
		for (Font f : SystemFonts.getAvailableFonts()) {
			File file = f.getFile();
			FontStyle s = f.getStyle();
			if (
				file == null || s.getSlant() != FontStyle.FONT_SLANT_UPRIGHT || s.getWeight() != FontStyle.FONT_WEIGHT_NORMAL
			) continue;
			String name = name(file.getName());
			if (!r.containsKey(name) && writes(file)) r.put(name, PHONE + file.getPath());
		}
		return r;
	}

	/** « NotoSerif-Regular.ttf » is « Noto Serif ». */
	static String name(String file) {
		return file
			.replaceFirst("\\.[a-zA-Z]+$", "")
			.replaceFirst("(?i)[-_]?(regular|vf|variable)$", "")
			.replaceAll("[-_]", " ")
			.replaceAll("(?<=[a-z])(?=[A-Z])", " ")
			.trim();
	}

	/** Whether this font has our letters itself, rather than Android in its place. */
	private static boolean writes(File file) {
		Typeface t = of(file);
		if (t == null) return false;
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true;
		Paint p = new Paint();
		p.setTypeface(t);
		PositionedGlyphs drawn = TextRunShaper.shapeTextRun(LATIN, 0, LATIN.length(), 0, LATIN.length(), 0, 0, false, p);
		if (drawn.glyphCount() == 0) return false;
		// The font of a file the app opened names no file itself; one of Android's own does.
		File by = drawn.getFont(0).getFile();
		return by == null || by.equals(file);
	}

	/** What the choice is called. */
	static String called(Context c, String id, String[] ids, String[] names) {
		for (int i = 0; i < ids.length; i++) if (ids[i].equals(id)) return names[i];
		if (id.startsWith(PHONE)) return name(new File(id).getName());
		return id.equals(OWN) ? Shared.Texts.FONTS_OWN : names[0];
	}

	private static File own(Context c) {
		return new File(c.getFilesDir(), "keys-own.ttf");
	}

	/**
	 * Keeps a font the user chose, and uses it.
	 * @throws IOException What to tell when it is no font.
	 */
	static void keep(Context c, InputStream in) throws IOException {
		File part = received(c, in);
		try {
			if (of(part) == null) throw new IOException(Shared.Texts.FONTS_REFUSED);
			if (!part.renameTo(own(c))) throw new IOException("fichier non enregistré");
		} finally {
			part.delete();
		}
		opened = null; // The same name may now hold another font.
		Store.prefs(c).edit().putString(FONT, OWN).apply();
	}

	/** The most a font of the user may weigh: a set of emojis drawn very large. */
	private static final int MOST = 64 << 20;

	/** Copies a font of the user among the files of the app, until it is known to be one. */
	static File received(Context c, InputStream in) throws IOException {
		File part = new File(c.getFilesDir(), "own.part");
		OutputStream out = new FileOutputStream(part);
		try {
			byte[] b = new byte[16384];
			int n,
				all = 0;
			while ((n = in.read(b)) > 0) {
				all += n;
				if (all > MOST) throw new IOException(Shared.Texts.FONTS_TOO_HEAVY);
				out.write(b, 0, n);
			}
		} catch (IOException e) {
			part.delete();
			throw e;
		} finally {
			out.close();
		}
		return part;
	}

	/** Whether the user asked Android for bold texts: it makes those of its own views bold, not what we draw. */
	static boolean bold(Context c) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false;
		int more = c.getResources().getConfiguration().fontWeightAdjustment;
		return more != Configuration.FONT_WEIGHT_ADJUSTMENT_UNDEFINED && more > 0;
	}
}

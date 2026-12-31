package keyboard;

import android.content.Context;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.view.inputmethod.EditorInfo;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * How the keyboard draws the emojis: with the font of the phone, with a free set, which the complete application carries and
 * the light one downloads once it is chosen, or with a font the user has. An application draws what it receives its own way, which Android tells to no keyboard. The
 * file is read from where it lies and never held whole; an emoji it does not have is drawn by the phone.
 */
final class EmojiStyle {

	static final String STYLE = "emojiStyle",
		PHONE = "phone",
		/** The style of the application, when it tells the keyboard that it draws every emoji with Google's own set. */
		APPLICATION = "application",
		OWN = "file";
	/** The set of an application that replaces every emoji, and what its library (EmojiCompat) then writes beside its field. */
	private static final String REPLACING = "noto",
		REPLACES = "android.support.text.emoji.emojiCompat_replaceAll";
	/** Whether the application in front said so. */
	private static boolean replaces;
	/** The most a font of the user may weigh: a set drawn very large. */
	private static final int OWN_MOST = 64 << 20;
	/** The tables that hold the drawings of a font in colors, in one of the four ways there are. */
	private static final List<String> COLORS = java.util.Arrays.asList("CBDT", "COLR", "sbix", "SVG ");
	private static final String FONT = ".ttf",
		/** Where a complete application carries them, stored as they are: Android then reads each one from where it lies. */
		CARRIED = "emoji-fonts/";
	/** Enough of the digest to tell the files of two versions apart. */
	private static final int NAMED = 16;
	/** The first emoji of the pages that hold little else, and the sign that asks for the drawing of a letter. */
	private static final int PICTURES = 0x1F000;
	private static final char DRAWN = '\uFE0F';

	/** A set the app can fetch: what the user reads to choose it. */
	static final class Set {

		final String id, name, credit;
		final int share;
		private final Downloads.Offer file;

		private Set(String line) {
			String[] f = line.split("\t");
			id = f[0];
			file = new Downloads.Offer("", line);
			name = f[4];
			credit = f[5];
			share = Integer.parseInt(f[6]);
		}

		String size() {
			return file.size();
		}
	}

	/** The list of the app: where the fonts are, then one line for each. A test gives its own. */
	static String list;

	/** Opens a font the application carries; null for those of the application itself, a test gives its own. */
	interface Inside {
		Typeface open(String id);
	}

	static Inside inside;
	/** Told on the main thread: a status changed, for the page that shows it, and a font came, for the keyboard. */
	static Runnable changed, arrived;

	/** Where the font in use is, and which emojis it draws. */
	private static String place;
	private static Typeface face;
	private static final Paint asked = new Paint();
	private static final Map<String, Boolean> has = new HashMap<String, Boolean>();

	private EmojiStyle() {}

	static final Downloads FILES = new Downloads("Emojis", "emojis.part") {
		@Override
		List<Offer> offers(Context c) {
			return read(text(c));
		}

		@Override
		boolean wanted(Context c, String code) {
			return drawing(c).equals(code);
		}

		@Override
		File file(Context c, Offer o) {
			return new File(c.getFilesDir(), name(o.code) + o.digest.substring(0, NAMED) + FONT);
		}

		/** One set at a time stays on the phone: each weighs as much as the whole app, several times. */
		@Override
		void clear(Context c, String code, File but) {
			leave(c, but);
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

	private static String text(Context c) {
		try {
			return list == null ? Store.asset(c, "emoji-styles.tsv") : list;
		} catch (IOException e) {
			throw new IllegalStateException("emoji styles", e);
		}
	}

	static List<Set> sets(Context c) {
		List<Set> r = new ArrayList<Set>();
		String[] lines = text(c).trim().split("\n");
		for (int i = 1; i < lines.length; i++) r.add(new Set(lines[i]));
		return r;
	}

	private static String name(String id) {
		return "emojis-" + id + "-";
	}

	static File own(Context c) {
		return new File(c.getFilesDir(), "emojis-own" + FONT);
	}

	/** The style in use, among those this version knows: a former one may have had others. */
	static String chosen(Context c) {
		String id = Store.prefs(c).getString(STYLE, PHONE);
		if (id.equals(OWN)) return own(c).isFile() ? OWN : PHONE;
		// Asked at each start: the list needs no reading for the emojis of the phone.
		if (id.equals(APPLICATION) || id.equals(PHONE)) return id;
		for (Set s : sets(c)) if (s.id.equals(id)) return id;
		return PHONE;
	}

	/** What draws now: the choice, or what the application in front asks for. */
	private static String drawing(Context c) {
		String id = chosen(c);
		return !id.equals(APPLICATION) ? id : replaces ? REPLACING : PHONE;
	}

	/** Reads what an application tells of its emojis; whether the keyboard must draw its own another way. */
	static boolean field(Context c, EditorInfo a) {
		boolean now = a.extras != null && a.extras.getBoolean(REPLACES);
		if (now == replaces) return false;
		replaces = now;
		if (!chosen(c).equals(APPLICATION)) return false;
		sync(c);
		return true;
	}

	/** Deletes the fonts that came, but this one. */
	private static void leave(Context c, File but) {
		File[] all = c.getFilesDir().listFiles();
		if (all == null) return;
		for (File f : all)
			if (
				f.getName().startsWith("emojis-") && f.getName().endsWith(FONT) && !f.equals(but) && !f.equals(own(c))
			) f.delete();
	}

	/** Makes the font follow the choice: it starts to come, or the one that no longer serves leaves. */
	static void sync(Context any) {
		Context c = any.getApplicationContext();
		String id = chosen(c);
		boolean complete = LanguageFiles.complete(c);
		// Those a light application downloaded before this one took its place leave too.
		if (id.equals(PHONE) || id.equals(OWN) || complete) leave(c, null);
		if (complete) return;
		// Kept from one application to the next.
		if (id.equals(APPLICATION)) leave(c, stored(c, REPLACING));
		FILES.sync(c);
	}

	/** How far the font chosen is, or what it waits for; nothing once it draws. */
	static String status(Context c) {
		if (LanguageFiles.complete(c)) return "";
		String id = drawing(c),
			s = FILES.status(c, id);
		if (!s.isEmpty() || id.equals(PHONE) || id.equals(OWN)) return s;
		return stored(c, id) == null && FILES.offers(c).isEmpty() ? "Cette version d’essai n’a pas ces emojis" : "";
	}

	/** The font of a set on the phone, that of an earlier version until this one is there; null without any. */
	private static File stored(Context c, String id) {
		File[] all = c.getFilesDir().listFiles();
		File former = null;
		if (all != null) for (File f : all) {
			if (!f.getName().startsWith(name(id)) || !f.getName().endsWith(FONT)) continue;
			former = f;
			for (Downloads.Offer o : FILES.offers(c)) if (o.code.equals(id) && f.equals(FILES.file(c, o))) return f;
		}
		return former;
	}

	/** Opens the font of the style in use, when it is not the one already open. Called when the keyboard is drawn anew. */
	static void open(Context c) {
		String id = drawing(c),
			now = place(c, id);
		if (now == null ? place == null : now.equals(place)) return;
		has.clear();
		face = now == null ? null : now.startsWith(CARRIED) ? carried(c, id) : opened(new File(now));
		place = now;
		asked.setTypeface(face);
	}

	/** Where the font of a style is; null when the phone draws, or until the font has come. */
	private static String place(Context c, String id) {
		if (id.equals(PHONE)) return null;
		if (!id.equals(OWN) && LanguageFiles.complete(c)) return CARRIED + "emojis-" + id + FONT;
		File f = id.equals(OWN) ? own(c) : stored(c, id);
		return f == null ? null : f.getPath();
	}

	private static Typeface carried(Context c, String id) {
		if (inside != null) return inside.open(id);
		return new Typeface.Builder(c.getAssets(), place(c, id)).build();
	}

	/** Whether Android reads this file as a font. */
	private static Typeface opened(File f) {
		try {
			return new Typeface.Builder(f).build();
		} catch (RuntimeException e) {
			android.util.Log.w("Clavier", f + " is no font", e);
			return null;
		}
	}

	/** The font that draws this emoji; null for the one of the phone, which also draws what the set does not have whole. */
	static Typeface of(String emoji) {
		if (face == null) return null;
		Boolean b = has.get(emoji);
		if (b == null) has.put(emoji, (b = asked.hasGlyph(emoji)));
		return b ? face : null;
	}

	/** Whether this text of a key or of a suggestion is an emoji. */
	static boolean is(String text) {
		return !text.isEmpty() && (text.codePointAt(0) >= PICTURES || text.indexOf(DRAWN) > 0);
	}

	/**
	 * Keeps a font the user chose, and uses it.
	 * @throws IOException What to tell when it is no emoji font.
	 */
	static void keep(Context c, InputStream in) throws IOException {
		File part = new File(c.getFilesDir(), "own.part");
		try {
			OutputStream out = new FileOutputStream(part);
			try {
				byte[] b = new byte[16384];
				int n,
					all = 0;
				while ((n = in.read(b)) > 0) {
					all += n;
					if (all > OWN_MOST) throw new IOException("police trop lourde");
					out.write(b, 0, n);
				}
			} finally {
				out.close();
			}
			if (!colored(part) || opened(part) == null) throw new IOException(
				"ce fichier n’est pas une police d’emojis en couleurs"
			);
			if (!part.renameTo(own(c))) throw new IOException("fichier non enregistré");
		} finally {
			if (part.exists()) part.delete();
		}
		place = null; // The same name may now hold another font.
		Store.prefs(c).edit().putString(STYLE, OWN).apply();
	}

	/** Whether a file is a font with drawings in colors, by the names of its tables: Android draws a letter font as well. */
	private static boolean colored(File f) throws IOException {
		DataInputStream in = new DataInputStream(new FileInputStream(f));
		try {
			in.readInt();
			int tables = in.readUnsignedShort();
			in.skipBytes(6);
			byte[] name = new byte[4];
			for (int i = 0; i < tables; i++) {
				in.readFully(name);
				if (COLORS.contains(new String(name, "US-ASCII"))) return true;
				in.skipBytes(12);
			}
			return false;
		} catch (java.io.EOFException e) {
			return false;
		} finally {
			in.close();
		}
	}
}

package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.util.JsonReader;
import android.util.JsonWriter;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.io.OutputStreamWriter;
import java.util.ArrayList;
import java.util.List;

/**
 * The user's own pictures, found by the words they gave them, beside those of the sites. They stay in the application's
 * private folder: no site knows them, and no search of them leaves the phone. One lock for all, as the keyboard reads
 * them while the settings may be adding one.
 */
final class Memes {

	/** How many there are, so that the button shows without reading any file. */
	static final String COUNT = "memes";
	/** The address of one of them, where the pictures of a site have theirs. */
	private static final String ADDRESS = "meme:";
	static final int MOST = 500;
	private static final int HEAVIEST = 16 << 20,
		SIDE = 512,
		/** The longest side of a picture written in another form, and its quality. */
		SENT = 2048,
		QUALITY = 90;
	private static final String SMALL = ".thumb";

	static final class Meme {

		final String file;
		String words;

		Meme(String file, String words) {
			this.file = file;
			this.words = words;
		}
	}

	private Memes() {}

	/** Whether there is one to show. */
	static boolean any(SharedPreferences p) {
		return p.getInt(COUNT, 0) > 0;
	}

	/** Counts them again, when the settings that held their number were erased: the pictures are no setting. */
	static void recount(Context c) {
		int n = all(c).size();
		if (n > 0) Store.prefs(c).edit().putInt(COUNT, n).apply();
	}

	private static File folder(Context c) {
		return new File(c.getFilesDir(), "memes");
	}

	private static File list(Context c) {
		return new File(folder(c), "words.json");
	}

	static File file(Context c, Meme m) {
		return new File(folder(c), m.file);
	}

	static File small(Context c, Meme m) {
		return new File(folder(c), m.file + SMALL);
	}

	/** All of them, the last one added first. */
	static synchronized List<Meme> all(Context c) {
		List<Meme> l = new ArrayList<Meme>();
		if (!list(c).exists()) return l;
		try {
			JsonReader r = new JsonReader(new InputStreamReader(new FileInputStream(list(c)), "UTF-8"));
			try {
				r.beginArray();
				while (r.hasNext()) {
					r.beginArray();
					Meme m = new Meme(r.nextString(), r.nextString());
					r.endArray();
					if (file(c, m).exists()) l.add(m);
				}
				r.endArray();
			} finally {
				r.close();
			}
		} catch (IOException e) {
			return lost(c);
		} catch (IllegalStateException e) {
			return lost(c);
		}
		return l;
	}

	/** The words cannot be read, and are set aside: the pictures are still there, without them. */
	private static List<Meme> lost(Context c) {
		Damaged.aside(list(c));
		List<Meme> l = new ArrayList<Meme>();
		for (String n : folder(c).list()) if (n.matches("meme-\\d+\\.[a-z]+")) l.add(new Meme(n, ""));
		try {
			save(c, l);
		} catch (IOException e) {
			Log.w("Clavier", "pictures without words not saved", e);
		}
		return l;
	}

	private static void save(Context c, List<Meme> l) throws IOException {
		File part = new File(folder(c), "words.part");
		JsonWriter w = new JsonWriter(new OutputStreamWriter(new FileOutputStream(part), "UTF-8"));
		try {
			w.beginArray();
			for (Meme m : l) w.beginArray().value(m.file).value(m.words).endArray();
			w.endArray();
		} finally {
			w.close();
		}
		if (!part.renameTo(list(c))) throw new IOException("words not saved");
		Store.prefs(c).edit().putInt(COUNT, l.size()).apply();
	}

	/**
	 * Keeps a picture under these words. Reads and writes: never on the thread that draws.
	 *
	 * @throws IOException When it is no picture, or too heavy, or when there are too many; its message is for the user.
	 */
	static synchronized Meme add(Context c, InputStream in, String words) throws IOException {
		List<Meme> l = all(c);
		File part = new File(folder(c), "coming.part");
		try {
			if (l.size() >= MOST) throw new IOException(MOST + " images au plus");
			ClipPictures.copy(in, part, HEAVIEST, "image de plus de 16 Mo");
			String end = ClipPictures.end(part);
			Bitmap b = end == null ? null : ClipPictures.small(part, SIDE);
			if (b == null) throw new IOException("ce fichier n’est pas une image");
			if (end.equals("heic") || end.equals("avif")) {
				// Few applications take these two forms, and a picture kept to be sent must go everywhere.
				Bitmap large = ClipPictures.small(part, SENT);
				OutputStream out = new FileOutputStream(part);
				try {
					large.compress(Bitmap.CompressFormat.JPEG, QUALITY, out);
				} finally {
					out.close();
				}
				end = "jpg";
			}
			long at = System.currentTimeMillis();
			while (new File(folder(c), "meme-" + at + "." + end).exists()) at++;
			Meme m = new Meme("meme-" + at + "." + end, words.trim());
			ClipPictures.write(b, small(c, m));
			if (!part.renameTo(file(c, m))) throw new IOException("image non enregistrée");
			l.add(0, m);
			save(c, l);
			return m;
		} finally {
			in.close();
			if (part.exists() && !part.delete()) Log.w("Clavier", "part of a picture not deleted");
		}
	}

	/** Gives it other words. */
	static synchronized void name(Context c, String file, String words) throws IOException {
		List<Meme> l = all(c);
		for (Meme m : l) if (m.file.equals(file)) m.words = words.trim();
		save(c, l);
	}

	static synchronized void remove(Context c, String file) throws IOException {
		List<Meme> left = new ArrayList<Meme>();
		for (Meme m : all(c)) {
			if (!m.file.equals(file)) left.add(m);
			else if (!file(c, m).delete() | !small(c, m).delete()) Log.w("Clavier", "picture not deleted");
		}
		if (left.isEmpty()) Damaged.forget(list(c));
		save(c, left);
	}

	/** Those whose words begin like all of these, as the page of pictures shows them. */
	static List<Web.Item> find(Context c, String asked) {
		String[] words = Emoji.split(asked);
		List<Web.Item> l = new ArrayList<Web.Item>();
		for (Meme m : all(c)) {
			StringBuilder has = new StringBuilder(" ");
			for (String w : Emoji.split(m.words)) has.append(w).append(' ');
			boolean yes = true;
			for (String w : words) yes &= has.indexOf(" " + w) >= 0;
			if (yes) l.add(new Web.Item(m.words, ADDRESS + m.file + SMALL, ADDRESS + m.file));
		}
		return l;
	}

	static boolean is(String address) {
		return address.startsWith(ADDRESS);
	}

	/** The name of the file at this address. */
	static String file(String address) {
		return address.substring(ADDRESS.length());
	}

	/** The bytes of the picture at this address. Never called on the main thread. */
	static byte[] read(Context c, String address) throws IOException {
		InputStream in = new FileInputStream(new File(folder(c), file(address)));
		try {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			byte[] b = new byte[65536];
			int n;
			while ((n = in.read(b)) > 0) out.write(b, 0, n);
			return out.toByteArray();
		} finally {
			in.close();
		}
	}
}

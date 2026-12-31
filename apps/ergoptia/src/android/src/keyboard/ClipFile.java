package keyboard;

import android.util.JsonReader;
import android.util.JsonWriter;
import java.io.BufferedReader;
import java.io.BufferedWriter;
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
 * The file of the history: one array for each copy. It is read and written as it goes, since a whole history held as one
 * text, then as one tree, took three times its size and stopped the keys while it lasted.
 */
final class ClipFile {

	private ClipFile() {}

	/** Copies the lines as they are now, so that another thread may write them. */
	static List<Clips.Clip> now(List<Clips.Clip> all) {
		List<Clips.Clip> l = new ArrayList<Clips.Clip>(all.size());
		for (Clips.Clip k : all) l.add(k.now());
		return l;
	}

	static void write(File to, List<Clips.Clip> all) throws IOException {
		write(new FileOutputStream(to), all);
	}

	static void write(OutputStream to, List<Clips.Clip> all) throws IOException {
		JsonWriter w = new JsonWriter(new BufferedWriter(new OutputStreamWriter(to, "UTF-8")));
		try {
			w.beginArray();
			for (Clips.Clip k : all) {
				w.beginArray()
					.value(k.at)
					.value(k.pinned ? 1 : 0)
					.value(k.text)
					.value(k.app)
					.value(k.label);
				w.value(k.picture).value(k.mime).value(k.name).value(k.group).value(k.rank).endArray();
			}
			w.endArray();
		} finally {
			w.close();
		}
	}

	/**
	 * The lines of the file. Those of older versions are shorter.
	 *
	 * @throws IOException When it cannot be read, or holds something else.
	 */
	static List<Clips.Clip> read(File from) throws IOException {
		return read(new FileInputStream(from));
	}

	/** The copies kept in clear, for who shows some while no keyboard is open; none when the file cannot be read. */
	static List<Clips.Clip> kept(android.content.Context c) {
		try {
			return Clips.file(c).exists() ? read(Clips.file(c)) : new ArrayList<Clips.Clip>();
		} catch (IOException e) {
			// The message of a reader may quote the file.
			android.util.Log.w("Clavier", "clipboard history unreadable: " + e.getClass().getSimpleName());
			return new ArrayList<Clips.Clip>();
		}
	}

	static List<Clips.Clip> read(InputStream from) throws IOException {
		List<Clips.Clip> all = new ArrayList<Clips.Clip>();
		JsonReader r = new JsonReader(new BufferedReader(new InputStreamReader(from, "UTF-8")));
		try {
			r.beginArray();
			while (r.hasNext()) {
				Clips.Clip k = new Clips.Clip();
				r.beginArray();
				k.at = r.nextLong();
				k.pinned = r.nextInt() == 1;
				k.text = r.nextString();
				if (r.hasNext()) k.app = r.nextString();
				if (r.hasNext()) k.label = r.nextString();
				if (r.hasNext()) k.picture = r.nextString();
				if (r.hasNext()) k.mime = r.nextString();
				if (r.hasNext()) k.name = r.nextString();
				if (r.hasNext()) k.group = r.nextString();
				if (r.hasNext()) k.rank = r.nextInt();
				while (r.hasNext()) r.skipValue();
				r.endArray();
				all.add(k);
			}
			r.endArray();
			return all;
		} catch (IllegalStateException e) {
			throw new IOException("another file"); // Its message would quote what it holds.
		} catch (NumberFormatException e) {
			throw new IOException("another file");
		} finally {
			r.close();
		}
	}
}

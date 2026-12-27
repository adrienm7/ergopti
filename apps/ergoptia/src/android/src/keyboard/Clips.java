package keyboard;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Bitmap;
import android.os.SystemClock;
import android.util.Log;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONArray;
import org.json.JSONException;

/** The texts and the screenshots copied, kept in the app's private folder for as long as the user chose. Android marks passwords; those are skipped. */
final class Clips implements ClipboardManager.OnPrimaryClipChangedListener {

	static final class Clip {

		String text = "";
		long at;
		boolean pinned;
		/** The package of the field in use, its name then, and the file and the type of a screenshot; empty for none. */
		String app = "",
			label = "",
			picture = "",
			mime = "";
		private String words;

		ClipKind kind() {
			return picture.isEmpty() ? ClipKind.of(text) : ClipKind.PICTURE;
		}

		/** What a search finds it by: its text, its kind, its application, its day and its month. */
		String words() {
			if (words == null) {
				StringBuilder b = new StringBuilder(" ");
				String all = text + " " + kind().title + " " + label + " " + ClipTimes.letters(at);
				for (String w : Emoji.split(all)) b.append(w).append(' ');
				words = b.toString();
			}
			return words;
		}

		void write(String t) {
			text = t;
			words = null;
		}
	}

	/** Where the user is when something is copied. */
	interface Place {
		/** The package of the field in use, or an empty text. */
		String app();
		/** Whether this field keeps to itself what is written there: a password, or a private window. */
		boolean secret();
	}

	private static final int FRESH_MS = Shared.Clipboard.FRESH_MS,
		LONGEST = Shared.Clipboard.LONGEST;
	/** How many times smaller than the screenshot its small picture is, and its quality. */
	private static final int SMALLER = Shared.Clipboard.THUMBNAIL_TIMES_SMALLER,
		QUALITY = Shared.Clipboard.THUMBNAIL_JPEG_QUALITY;
	private static final String THUMB = ".thumb";
	private static final String SENSITIVE = "android.content.extra.IS_SENSITIVE";
	private static final long DAY = 86400000L;
	/** Days kept; 0 keeps everything, -1 keeps nothing. */
	static final int[] DAYS = Shared.Clipboard.DAYS_COUNT;
	static final String[] NAMES = Shared.Clipboard.DAYS_NAME;
	static final int MONTH = Shared.Clipboard.USUAL_DAYS;
	final List<Clip> all = new ArrayList<Clip>();
	private long fresh = -FRESH_MS;
	private final ClipboardManager m;
	private final Context c;
	private final Place place;

	Clips(Context c, Place place) {
		this.c = c;
		this.place = place;
		load();
		m = (ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE);
		m.addPrimaryClipChangedListener(this);
	}

	void stop() {
		m.removePrimaryClipChangedListener(this);
	}

	static int days(Context c) {
		return Store.prefs(c).getInt("clipDays", Shared.Defaults.CLIP_DAYS);
	}

	static File file(Context c) {
		return new File(c.getFilesDir(), "presse-papiers.json");
	}

	/** The folder of the screenshots copied. */
	static File pictures(Context c) {
		return new File(c.getFilesDir(), "captures");
	}

	File picture(Clip k) {
		return new File(pictures(c), k.picture);
	}

	/** The small picture the page shows. */
	File thumbnail(Clip k) {
		return new File(pictures(c), k.picture + THUMB);
	}

	private void load() {
		written();
		all.clear();
		if (days(c) < 0 || !file(c).exists()) return;
		try {
			JSONArray a = new JSONArray(Store.text(file(c)));
			for (int i = 0; i < a.length(); i++) {
				JSONArray x = a.getJSONArray(i);
				Clip k = new Clip();
				k.at = x.getLong(0);
				k.pinned = x.getInt(1) == 1;
				k.text = x.getString(2);
				k.app = x.optString(3);
				k.label = x.optString(4);
				k.picture = x.optString(5);
				k.mime = x.optString(6);
				all.add(k);
			}
		} catch (IOException e) {
			Log.w("Clavier", "clipboard history", e);
			recover();
		} catch (JSONException e) {
			// The message of this error quotes the whole file.
			Log.w("Clavier", "clipboard history unreadable");
			recover();
		}
		trim();
		sweep();
	}

	/** The list cannot be read: the screenshots tell their time by their names, and are kept. */
	private void recover() {
		all.clear();
		File[] files = pictures(c).listFiles();
		if (files == null) return;
		for (File f : files) {
			String n = f.getName();
			if (!n.matches("capture-\\d{1,18}\\.[a-z]+")) continue;
			Clip k = new Clip();
			k.at = Long.parseLong(n.substring(n.indexOf('-') + 1, n.indexOf('.')));
			k.picture = n;
			k.mime = n.endsWith("jpg") ? "image/jpeg" : n.endsWith("webp") ? "image/webp" : "image/png";
			all.add(k);
		}
		Collections.sort(all, LAST_FIRST);
	}

	private static final Comparator<Clip> LAST_FIRST = new Comparator<Clip>() {
		public int compare(Clip a, Clip b) {
			return Long.compare(b.at, a.at);
		}
	};

	/** Deletes the screenshots that no line names any more; a deletion that can be undone still needs its own. */
	private void sweep() {
		File[] files = pictures(c).listFiles();
		if (files == null) return;
		List<String> kept = new ArrayList<String>();
		for (Clip k : all) {
			kept.add(k.picture);
			kept.add(k.picture + THUMB);
		}
		for (File f : files) if (!kept.contains(f.getName()) && !f.delete()) Log.w("Clavier", "screenshot not deleted");
	}

	/** A number received to prove who one is serves once: it leaves long before the other texts. */
	private static final long CODE_MS = Shared.Clipboard.CODE_MS;

	/** The most texts kept, and the most characters they hold together, pinned ones aside. */
	static final int MOST = Shared.Clipboard.MOST,
		HEAVIEST = Shared.Clipboard.HEAVIEST;

	/** Forgets the oldest texts once there are too many: the whole list is read each time the keyboard starts. */
	private void bound() {
		int count = 0,
			heavy = 0;
		for (int i = 0; i < all.size(); i++) {
			if (all.get(i).pinned) continue;
			heavy += all.get(i).text.length();
			if (++count <= MOST && heavy <= HEAVIEST) continue;
			all.remove(i--);
			littered = true;
		}
	}

	/** Forgets what is past its time and deletes the screenshots of what was removed; the page is closed by then. */
	void tidy() {
		if (trim()) save();
		if (!littered) return;
		littered = false;
		sweep();
	}

	/** Whether a line went since the folder of the screenshots was last looked at. */
	private boolean littered;

	/** Forgets what is older than the user's limit, pinned texts aside; tells whether something went. */
	boolean trim() {
		if (all.isEmpty()) return false;
		int before = all.size();
		int d = days(c);
		long now = System.currentTimeMillis();
		for (int i = all.size() - 1; i >= 0; i--) {
			Clip k = all.get(i);
			long age = now - k.at;
			if (
				d < 0 || (!k.pinned && ((d > 0 && age > d * DAY) || (age > CODE_MS && k.kind() == ClipKind.CODE)))
			) all.remove(i);
		}
		littered |= all.size() < before;
		return all.size() < before;
	}

	/** Writes the lists one after the other, off the thread that draws: a disk may take its time. */
	private static final ExecutorService WRITER = Executors.newSingleThreadExecutor();

	/** Waits for the lists still to be written, so that the file tells the last one. */
	private static void written() {
		try {
			WRITER.submit(
				new Runnable() {
					public void run() {}
				}
			).get();
		} catch (InterruptedException e) {
			Thread.currentThread().interrupt();
		} catch (ExecutionException e) {
			throw new IllegalStateException("clipboard history", e);
		}
	}

	void save() {
		trim();
		if (days(c) < 0) {
			written();
			file(c).delete();
			sweep();
			return;
		}
		JSONArray a = new JSONArray();
		for (Clip k : all)
			a.put(
				new JSONArray()
					.put(k.at)
					.put(k.pinned ? 1 : 0)
					.put(k.text)
					.put(k.app)
					.put(k.label)
					.put(k.picture)
					.put(k.mime)
			);
		final String list = a.toString();
		WRITER.execute(
			new Runnable() {
				public void run() {
					File part = new File(c.getFilesDir(), "presse-papiers.part");
					try {
						Store.write(part, list);
						if (!part.renameTo(file(c))) Log.w("Clavier", "clipboard history not saved");
					} catch (IOException e) {
						Log.w("Clavier", "clipboard history", e);
					}
				}
			}
		);
	}

	/** Removes everything but the pinned ones, and gives what it removed. */
	List<Clip> clear() {
		List<Clip> l = new ArrayList<Clip>();
		for (Clip k : all) if (!k.pinned) l.add(k);
		remove(l);
		return l;
	}

	void remove(List<Clip> l) {
		all.removeAll(l);
		littered = true;
		used();
		save();
	}

	/** Puts back what was removed, at its place in time. */
	void restore(List<Clip> l) {
		all.addAll(l);
		Collections.sort(all, LAST_FIRST);
		save();
	}

	@Override
	public void onPrimaryClipChanged() {
		ClipData d;
		try {
			d = m.getPrimaryClip();
		} catch (SecurityException e) {
			return;
		}
		if (d == null || d.getItemCount() == 0) return;
		ClipDescription s = d.getDescription();
		if (s != null && s.getExtras() != null && s.getExtras().getBoolean(SENSITIVE)) return;
		CharSequence t = d.getItemAt(0).getText();
		if (t != null) add(t.toString());
	}

	/** As much of a text as a card or the bar shows: a whole book is copied now and then. */
	static String brief(String t) {
		int from = 0;
		while (from < t.length() && Character.isWhitespace(t.charAt(from))) from++;
		int to = Math.min(t.length(), from + BRIEF);
		if (to < t.length() && Character.isHighSurrogate(t.charAt(to - 1))) to--;
		return t.substring(from, to).trim().replaceAll("\\s+", " ") + (to < t.length() ? "…" : "");
	}

	private static final int BRIEF = 400;

	void add(String t) {
		if (days(c) < 0 || place.secret() || t.trim().isEmpty() || t.length() > LONGEST) return;
		Clip k = begin();
		k.text = t;
		for (int i = 0; i < all.size(); i++) if (all.get(i).text.equals(t)) {
			k.pinned = all.remove(i).pinned;
			break;
		}
		all.add(0, k);
		fresh = SystemClock.uptimeMillis();
		bound();
		save();
	}

	private Clip begin() {
		Clip k = new Clip();
		k.at = System.currentTimeMillis();
		k.app = place.app();
		k.label = ClipApps.label(c, k.app);
		return k;
	}

	/** Keeps a screenshot the user took from the bar. */
	void add(File picture, String mime) throws IOException {
		Clip k = expect(picture, mime);
		if (k != null && fill(k, picture)) keep(k);
	}

	/** The line of a screenshot about to be kept, or null when none may be. */
	Clip expect(File picture, String mime) {
		if (days(c) < 0 || place.secret()) return null;
		Clip k = begin();
		String name = picture.getName();
		k.picture = "capture-" + k.at + name.substring(name.lastIndexOf('.'));
		k.mime = mime;
		return k;
	}

	/** Copies a screenshot and makes its small picture, which takes a while: any thread may do it. Tells whether it could be read. */
	boolean fill(Clip k, File picture) throws IOException {
		pictures(c).mkdirs();
		Captures.copy(new FileInputStream(picture), picture(k));
		Bitmap b = Captures.small(new FileInputStream(picture), SMALLER);
		if (b == null) {
			if (!picture(k).delete()) Log.w("Clavier", "screenshot not deleted");
			return false;
		}
		OutputStream out = new FileOutputStream(thumbnail(k));
		try {
			b.compress(Bitmap.CompressFormat.JPEG, QUALITY, out);
		} finally {
			out.close();
		}
		return true;
	}

	/** Adds the line once its pictures are there. */
	void keep(Clip k) {
		if (!picture(k).exists()) return; // Swept since, the keyboard having closed meanwhile.
		all.add(0, k);
		used();
		bound();
		save();
	}

	/** The text copied in the last minute and not pasted from the bar yet. */
	String fresh() {
		return !all.isEmpty() && all.get(0).picture.isEmpty() && SystemClock.uptimeMillis() - fresh < FRESH_MS
			? all.get(0).text
			: null;
	}

	void used() {
		fresh = -FRESH_MS;
	}
}

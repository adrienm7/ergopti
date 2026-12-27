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
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicReference;

/** The texts and the screenshots copied, kept in the app's private folder for as long as the user chose. Android marks passwords; those are skipped. */
final class Clips implements ClipboardManager.OnPrimaryClipChangedListener, ClipPictures.Done {

	static final class Clip {

		String text = "";
		long at;
		boolean pinned;
		/** The package of the field in use, its name then, and the file and the type of a screenshot; empty for none. */
		String app = "",
			label = "",
			picture = "",
			mime = "",
			/** What the user calls it, and the group they put it in; both only for a pinned one. */
			name = "",
			group = "";
		/** Its place among the pinned ones once the user has ordered them, from 1; a new one is 0 and comes before. */
		int rank;
		/** Another thread may find them first (prepare). */
		private volatile String words;
		private volatile ClipKind kind;

		ClipKind kind() {
			ClipKind known = kind;
			if (known == null) kind = known = picture.isEmpty()
				? ClipKind.of(text)
				: ClipPictures.is(this)
					? ClipKind.IMAGE
					: ClipKind.PICTURE;
			return known;
		}

		/** What a search finds it by: its text, its kind, its application, its day and its month. */
		String words() {
			String known = words;
			if (known == null) {
				StringBuilder b = new StringBuilder(" ");
				String of = text,
					all = name + " " + group + " " + of + " " + kind().title + " " + label + " " + ClipTimes.letters(at);
				for (String w : Emoji.split(all)) b.append(w).append(' ');
				known = b.toString();
				// Changed meanwhile, on the other thread: those are the words of before.
				if (of == text) words = known;
			}
			return known;
		}

		/** The same line, that no change reaches. */
		Clip now() {
			Clip k = new Clip();
			k.text = text;
			k.at = at;
			k.pinned = pinned;
			k.app = app;
			k.label = label;
			k.picture = picture;
			k.mime = mime;
			k.name = name;
			k.group = group;
			k.rank = rank;
			return k;
		}

		/** Names it, or puts it in a group: it is then one to keep. */
		void sort(String name, String group) {
			this.name = name.trim();
			this.group = group.trim();
			if (!this.name.isEmpty() || !this.group.isEmpty()) pinned = true;
			words = null;
		}

		void write(String t) {
			text = t;
			words = null;
			kind = null;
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
	private ClipboardManager m;
	private final Context c;
	private final Place place;
	private final ClipPictures copied;

	Clips(Context c, Place place) {
		this(place, c);
		load();
		ready();
		listen();
	}

	/** The same without waiting for the file: a history of thousands is read while the keys are already there. */
	static Clips starting(Context c, Place place) {
		Clips k = new Clips(place, c);
		k.load();
		k.listen();
		return k;
	}

	private Clips(Place place, Context c) {
		this.c = c;
		this.place = place;
		copied = new ClipPictures(c, this);
	}

	private void listen() {
		m = (ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE);
		m.addPrimaryClipChangedListener(this);
	}

	void stop() {
		m.removePrimaryClipChangedListener(this);
		copied.close();
	}

	static int days(Context c) {
		return Store.prefs(c).getInt("clipDays", MONTH);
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

	/** The history on its way from the file, behind the lists still to be written; null once it is here. */
	private Future<List<Clip>> reading;

	private void load() {
		reading = WRITER.submit(
			new Callable<List<Clip>>() {
				public List<Clip> call() {
					if (days(c) < 0 || !file(c).exists()) return new ArrayList<Clip>();
					try {
						return ClipFile.read(file(c));
					} catch (IOException e) {
						// The message of a reader may quote the file.
						Log.w("Clavier", "clipboard history unreadable: " + e.getClass().getSimpleName());
						return recovered();
					}
				}
			}
		);
	}

	/** Has the history here, waiting for the end of its reading if a finger was that fast. */
	void ready() {
		if (reading == null) return;
		Future<List<Clip>> r = reading;
		reading = null;
		try {
			all.addAll(r.get());
		} catch (InterruptedException e) {
			Thread.currentThread().interrupt();
			reading = r;
			return;
		} catch (ExecutionException e) {
			throw new IllegalStateException("clipboard history", e);
		}
		trim();
		if (days(c) >= 0) sweep();
	}

	/** The list cannot be read: the screenshots tell their time by their names, and are kept. */
	private List<Clip> recovered() {
		List<Clip> all = new ArrayList<Clip>();
		File[] files = pictures(c).listFiles();
		if (files == null) return all;
		for (File f : files) {
			String n = f.getName();
			if (!n.matches("(capture|image)-\\d{1,18}\\.(png|jpe?g|webp|gif|heic|avif)")) continue;
			Clip k = new Clip();
			k.at = Long.parseLong(n.substring(n.indexOf('-') + 1, n.indexOf('.')));
			k.picture = n;
			k.mime = ClipPictures.mime(n);
			all.add(k);
		}
		Collections.sort(all, LAST_FIRST);
		return all;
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
		java.util.Set<String> kept = new java.util.HashSet<String>();
		for (Clip k : all) {
			kept.add(k.picture);
			kept.add(k.picture + THUMB);
		}
		for (File f : files)
			if (!kept.contains(f.getName()) && !ClipPictures.coming(f) && !f.delete()) Log.w(
				"Clavier",
				"screenshot not deleted"
			);
	}

	/** A number received to prove who one is serves once: it leaves long before the other texts. */
	private static final long CODE_MS = Shared.Clipboard.CODE_MS;
	/** No code with the spaces around it is longer: what is, is not judged each time the list is saved. */
	private static final int CODE_LONGEST = 64;

	/** The setting of how many texts are kept, what it is until the user chooses, and the most characters they hold together, pinned ones aside. */
	static final String KEEP = "clipMost";
	static final int MOST = Shared.Clipboard.MOST,
		HEAVIEST = Shared.Clipboard.HEAVIEST;

	/** Forgets the oldest texts once there are too many: the whole list is read each time the keyboard starts. */
	private void bound() {
		int most = Store.prefs(c).getInt(KEEP, MOST),
			count = 0,
			heavy = 0;
		for (int i = 0; i < all.size(); i++) {
			if (all.get(i).pinned) continue;
			heavy += all.get(i).text.length();
			if (++count <= most && heavy <= HEAVIEST) continue;
			all.remove(i--);
			littered = true;
		}
	}

	/** Finds, off the thread that draws, what a search compares: the first letter typed then waits for nothing. */
	void prepare() {
		final List<Clip> l = new ArrayList<Clip>(all);
		INDEXER.execute(
			new Runnable() {
				public void run() {
					for (Clip k : l) k.words();
				}
			}
		);
	}

	/** Apart from what writes: closing the keyboard waits for the list, never for this. */
	private static final ExecutorService INDEXER = Executors.newSingleThreadExecutor();

	/** Forgets what is past its time and deletes the screenshots of what was removed; the page is closed by then. */
	void tidy() {
		ready();
		if (trim()) save();
		if (!littered) return;
		littered = false;
		sweep();
	}

	/** Whether a line went since the folder of the screenshots was last looked at. */
	private boolean littered;

	/** Forgets what is older than the user's limit, pinned texts aside; tells whether something went. */
	boolean trim() {
		ready();
		if (all.isEmpty()) return false;
		int before = all.size();
		int d = days(c);
		long shorter = ClipPictures.days(c) * DAY;
		long now = System.currentTimeMillis();
		for (int i = all.size() - 1; i >= 0; i--) {
			Clip k = all.get(i);
			long age = now - k.at;
			if (
				d < 0 ||
				(!k.pinned &&
					((d > 0 && age > d * DAY) ||
						(age > CODE_MS && k.text.length() < CODE_LONGEST && k.kind() == ClipKind.CODE) ||
						(shorter > 0 && age > shorter && ClipPictures.is(k))))
			) all.remove(i);
		}
		littered |= all.size() < before;
		return all.size() < before;
	}

	/** Writes the lists one after the other, off the thread that draws: a disk may take its time. */
	private static final ExecutorService WRITER = Executors.newSingleThreadExecutor();
	/** The list still to be written; null while none is. */
	private static final AtomicReference<List<Clip>> PENDING = new AtomicReference<List<Clip>>();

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
		named = null;
		if (days(c) < 0) {
			written();
			file(c).delete();
			sweep();
			return;
		}
		// Several changes in a row are written once: the last list tells them all.
		if (PENDING.getAndSet(ClipFile.now(all)) != null) return;
		final File to = file(c),
			part = new File(c.getFilesDir(), "presse-papiers.part");
		WRITER.execute(
			new Runnable() {
				public void run() {
					try {
						ClipFile.write(part, PENDING.getAndSet(null));
						if (!part.renameTo(to)) Log.w("Clavier", "clipboard history not saved");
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
		String t = texts(d);
		if (!t.isEmpty()) add(t);
		else if (days(c) >= 0 && !place.secret()) {
			ready();
			copied.copied(d, this);
		}
	}

	/** The texts of a copy, one per line: some applications give one for each thing chosen. Empty for a picture, even one with a blank text. */
	private static String texts(ClipData d) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < d.getItemCount(); i++) {
			CharSequence t = d.getItemAt(i).getText();
			if (t != null && t.length() > 0) b.append(b.length() == 0 ? "" : "\n").append(t);
		}
		return b.toString();
	}

	/** What the key « Coller » writes in place of the clipboard: its text without the trackers of its links; null when nothing changes. */
	String cleaned() {
		// The copy is only looked at for who asked for it.
		if (!Store.prefs(c).getBoolean(ClipLinks.ON, false)) return null;
		ClipData d;
		try {
			d = m.getPrimaryClip();
		} catch (SecurityException e) {
			return null;
		}
		String t = d == null ? "" : texts(d),
			clean = ClipLinks.clean(t);
		return clean.equals(t) ? null : clean;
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
		ready();
		Clip k = begin();
		k.text = t;
		for (int i = 0; i < all.size(); i++) if (all.get(i).text.equals(t)) {
			like(k, all.remove(i));
			break;
		}
		all.add(0, k);
		fresh = SystemClock.uptimeMillis();
		bound();
		save();
	}

	/** What is copied again keeps what the user had made of it. */
	private static void like(Clip k, Clip before) {
		k.pinned = before.pinned;
		k.name = before.name;
		k.group = before.group;
		k.rank = before.rank;
	}

	/** Keeps a text the user wrote here; the same one when it was there. */
	Clip keep(String text) {
		ready();
		Clip k = begin();
		k.text = text;
		k.app = k.label = "";
		for (int i = 0; i < all.size(); i++) if (all.get(i).text.equals(text)) {
			like(k, all.remove(i));
			break;
		}
		k.pinned = true;
		all.add(0, k);
		save();
		return k;
	}

	/** The names of the groups, in the order of the alphabet. */
	List<String> groups() {
		java.util.TreeSet<String> l = new java.util.TreeSet<String>(java.text.Collator.getInstance());
		for (Clip k : all) if (!k.group.isEmpty()) l.add(k.group);
		return new ArrayList<String>(l);
	}

	/** The copies with a name, found again only after a change: the bar asks at each key. */
	private List<Clip> named;

	List<Clip> named() {
		// While they are read, as before any has a name.
		if (reading != null && !reading.isDone()) return Collections.emptyList();
		ready();
		if (named == null) {
			named = new ArrayList<Clip>();
			for (Clip k : all) if (!k.name.isEmpty()) named.add(k);
		}
		return named;
	}

	/** A line of now, with where the user is. */
	Clip begin() {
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
		// Now, and not with its line: the cleaning that follows the reading would take a file no line names yet.
		ready();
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
		ready();
		if (!picture(k).exists()) return; // Swept since, the keyboard having closed meanwhile.
		all.add(0, k);
		used();
		bound();
		save();
	}

	/** Adds a picture copied elsewhere, in the place of the same one when it was copied before. */
	@Override
	public void kept(Clip k, Clip same, Bitmap small) {
		ready();
		if (same != null) like(k, same);
		all.remove(same);
		all.add(0, k);
		all.removeAll(copied.extra(all));
		littered = true;
		fresh = SystemClock.uptimeMillis();
		look = small;
		bound();
		save();
		if (then != null) then.run();
	}

	/** The last picture copied, small, while the bar offers it. */
	private Bitmap look;
	/** Told when a picture has come, some time after its copy. */
	Runnable then;

	Bitmap look() {
		return look;
	}

	/** The picture copied in the last minute and not given yet, or null. */
	Clip freshPicture() {
		return !all.isEmpty() && ClipPictures.is(all.get(0)) && SystemClock.uptimeMillis() - fresh < FRESH_MS
			? all.get(0)
			: null;
	}

	/** The text copied in the last minute and not pasted from the bar yet. */
	String fresh() {
		return !all.isEmpty() && all.get(0).picture.isEmpty() && SystemClock.uptimeMillis() - fresh < FRESH_MS
			? all.get(0).text
			: null;
	}

	private String cut;
	private List<ClipParts.Part> parts;

	/** The parts of the text just copied: the bar asks for them at each key while it is offered. */
	List<ClipParts.Part> parts(String text) {
		if (!text.equals(cut)) {
			parts = ClipParts.of(text);
			cut = text;
		}
		return parts;
	}

	void used() {
		look = null;
		fresh = -FRESH_MS;
	}
}

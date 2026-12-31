package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Bitmap;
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

/**
 * The texts and the pictures copied, kept in the app's private folder for as long as the user chose. Those Android marks as
 * sensitive, and those made in a password field, have a time of their own and are only written encrypted (Vault).
 */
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
		/** Whether it is a password or the like; and whether the user asked to see it while such copies are masked. */
		boolean sensitive, shown;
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
				// A sensitive one is found by where it comes from: a search must not tell what a mask hides.
				String of = sensitive ? "sensible" : text,
					all = name + " " + group + " " + of + " " + kind().title + " " + label + " " + ClipTimes.letters(at);
				for (String w : Emoji.split(all)) b.append(w).append(' ');
				known = b.toString();
				// Changed meanwhile, on the other thread: those are the words of before.
				if (sensitive || of == text) words = known;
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
			k.sensitive = sensitive;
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
		/** Whether it is a password field. */
		boolean password();
		/** Whether the screen is locked: nothing copied then is anyone's to keep. */
		boolean locked();
	}

	/** The settings of the sensitive copies: hidden behind dots, offered in the bar, and those of private windows kept as such. */
	static final String MASK = "clipSensitiveMask",
		PRIVATE = "clipPrivate";
	private static final String DOTS = "••••••••";

	/** Whether this copy is hidden for now. */
	static boolean masked(android.content.SharedPreferences p, Clip k) {
		return k.sensitive && !k.shown && p.getBoolean(MASK, Shared.Defaults.CLIP_SENSITIVE_MASK);
	}

	/** The text of a copy as it may be shown. */
	static String seen(android.content.SharedPreferences p, Clip k) {
		return masked(p, k) ? DOTS : k.text;
	}

	/** The history of the keyboard that lives, for the settings and for Forget; null when none does. */
	private static java.lang.ref.WeakReference<Clips> live = new java.lang.ref.WeakReference<Clips>(null);

	static Clips live() {
		return live.get();
	}

	/** The setting of the longest text kept. */
	static final String LONGEST = "clipLongest";
	/** How many times smaller than the screenshot its small picture is, and its quality. */
	private static final int SMALLER = Shared.Clipboard.THUMBNAIL_TIMES_SMALLER,
		QUALITY = Shared.Clipboard.THUMBNAIL_JPEG_QUALITY;
	private static final String THUMB = ".thumb";
	static final String SENSITIVE = "android.content.extra.IS_SENSITIVE";
	final List<Clip> all = new ArrayList<Clip>();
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
		live = new java.lang.ref.WeakReference<Clips>(k);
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
		if (live.get() == this) live.clear();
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

	static File picture(Context c, Clip k) {
		return new File(pictures(c), k.picture);
	}

	File picture(Clip k) {
		return picture(c, k);
	}

	/** Deletes the files of a picture whose line is gone, where no keyboard does it. */
	static void forget(Context c, Clip k) {
		for (String n : new String[] { k.picture, k.picture + THUMB }) Store.drop(new File(pictures(c), n));
	}

	/** The small picture the page shows. */
	File thumbnail(Clip k) {
		return thumbnail(c, k);
	}

	static File thumbnail(Context c, Clip k) {
		return new File(pictures(c), k.picture + THUMB);
	}

	/** The history on its way from the file, behind the lists still to be written; null once it is here. */
	private Future<List<Clip>> reading;

	private void load() {
		reading = WRITER.submit(
			new Callable<List<Clip>>() {
				public List<Clip> call() {
					// A damaged list holds copied texts, and stays no longer than those.
					long end = new ClipLimits(c).ago(System.currentTimeMillis());
					Damaged.forget(file(c), end);
					if (days(c) < 0) return new ArrayList<Clip>();
					List<Clip> l = plain();
					List<Clip> safe = new Vault(c, Vault.COPIES).read();
					if (safe.isEmpty()) return l;
					l.addAll(safe);
					Collections.sort(l, LAST_FIRST);
					return l;
				}

				private List<Clip> plain() {
					if (!file(c).exists()) return new ArrayList<Clip>();
					try {
						return ClipFile.read(file(c));
					} catch (IOException e) {
						// The message of a reader may quote the file.
						Log.w("Clavier", "clipboard history unreadable: " + e.getClass().getSimpleName());
						Damaged.aside(file(c));
						return recovered();
					}
				}
			}
		);
	}

	/** Tells once the history is there: what was copied last is then offered again. */
	void told() {
		final android.os.Handler hand = new android.os.Handler(android.os.Looper.getMainLooper());
		later(
			new Runnable() {
				public void run() {
					hand.post(
						new Runnable() {
							public void run() {
								then.run();
							}
						}
					);
				}
			}
		);
	}

	/** Whether the history is here, without waiting for it. */
	private boolean here() {
		if (reading != null && !reading.isDone()) return false;
		ready();
		return true;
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
		for (File f : files) if (!kept.contains(f.getName()) && !ClipPictures.coming(f)) Store.drop(f);
	}

	/** The setting of how many texts are kept, what it is until the user chooses, and the most characters they hold together, pinned ones aside. */
	static final String KEEP = "clipMost";
	/** The setting of the last of the three. */
	static final String WEIGHT = "clipWeight";

	/** Forgets the oldest texts once there are too many: the whole list is read each time the keyboard starts. */
	private void bound() {
		int most = Store.prefs(c).getInt(KEEP, Shared.Defaults.CLIP_MOST),
			heaviest = Store.prefs(c).getInt(WEIGHT, Shared.Defaults.CLIP_WEIGHT),
			count = 0,
			heavy = 0;
		for (int i = 0; i < all.size(); i++) {
			if (all.get(i).pinned) continue;
			heavy += all.get(i).text.length();
			if ((++count <= most || most == 0) && heavy <= heaviest) continue;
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
		ClipLimits limits = new ClipLimits(c);
		long now = ClipTimes.now();
		for (int i = all.size() - 1; i >= 0; i--) if (now >= limits.end(all.get(i))) all.remove(i);
		littered |= all.size() < before;
		return all.size() < before;
	}

	/** Writes the lists one after the other, off the thread that draws: a disk may take its time. */
	private static final ExecutorService WRITER = Executors.newSingleThreadExecutor();
	/** The list still to be written; null while none is. */
	private static final AtomicReference<List<Clip>> PENDING = new AtomicReference<List<Clip>>();

	/** Does something in the turn of the lists: the files have one hand at a time. */
	static void later(Runnable r) {
		WRITER.execute(r);
	}

	/** Waits for the lists still to be written, so that the file tells the last one. */
	private static void written() {
		Store.waited(
			WRITER.submit(
				new Runnable() {
					public void run() {}
				}
			)
		);
	}

	/** Whether Android will wake the application for a sensitive copy. */
	private boolean planned;

	void save() {
		trim();
		named = null;
		if (days(c) < 0) {
			written();
			file(c).delete();
			Damaged.forget(file(c));
			new Vault(c, Vault.COPIES).write(new ArrayList<Clip>());
			Forget.plan(c, Vault.COPIES, Long.MAX_VALUE);
			sweep();
			return;
		}
		List<Clip> secrets = new ArrayList<Clip>();
		for (Clip k : all) if (k.sensitive) secrets.add(k);
		// Without any, and none before, Android has nothing to be asked.
		if (!secrets.isEmpty() || planned) Forget.left(c, Vault.COPIES, secrets);
		planned = !secrets.isEmpty();
		// Several changes in a row are written once: the last list tells them all.
		if (PENDING.getAndSet(ClipFile.now(all)) != null) return;
		final File to = file(c),
			part = new File(c.getFilesDir(), "presse-papiers.part");
		WRITER.execute(
			new Runnable() {
				public void run() {
					List<Clip> plain = new ArrayList<Clip>(),
						safe = new ArrayList<Clip>();
					for (Clip k : PENDING.getAndSet(null)) (k.sensitive ? safe : plain).add(k);
					new Vault(c, Vault.COPIES).write(safe);
					try {
						ClipFile.write(part, plain);
						if (!part.renameTo(to)) Log.w("Clavier", "clipboard history not saved");
					} catch (IOException e) {
						Log.w("Clavier", "clipboard history", e);
					}
				}
			}
		);
	}

	/** Removes everything, the pinned ones too when `pinned` says so, and gives what it removed. */
	List<Clip> clear(boolean pinned) {
		List<Clip> l = new ArrayList<Clip>();
		for (Clip k : all) if (pinned || !k.pinned) l.add(k);
		Damaged.forget(file(c));
		remove(l);
		return l;
	}

	void remove(List<Clip> l) {
		used();
		all.removeAll(l);
		littered = true;
		save();
	}

	/** Puts back what was removed, at its place in time. */
	void restore(List<Clip> l) {
		for (Clip k : l) {
			// Copied again meanwhile, it is one copy: what the user had made of it, at its new place in time.
			for (int i = 0; !k.text.isEmpty() && i < all.size(); i++) if (all.get(i).text.equals(k.text)) k.at = all
				.remove(i--)
				.at;
			all.add(k);
		}
		Collections.sort(all, LAST_FIRST);
		save();
	}

	/** Empties the clipboard of Android itself, and gives what it held; null when it held nothing or lets no one look. */
	ClipData leave() {
		ClipData d = held();
		if (d == null) return null;
		if (android.os.Build.VERSION.SDK_INT >= 28) m.clearPrimaryClip();
		else m.setPrimaryClip(ClipData.newPlainText("", ""));
		return d;
	}

	/** Puts it back, unless something was copied since. It is no new copy: the history has it at its place. */
	void back(ClipData d) {
		if (held() != null) return;
		returned = told(d);
		try {
			m.setPrimaryClip(d);
		} catch (SecurityException e) {
			// A picture whose application lent it once: the history still has its own.
			returned = null;
			Log.w("Clavier", "the last copy cannot be put back: " + e.getClass().getSimpleName());
		}
	}

	/** What Android has as its last copy, or null for nothing. */
	private ClipData held() {
		ClipData d;
		try {
			d = m.getPrimaryClip();
		} catch (SecurityException e) {
			return null;
		}
		return d == null || told(d).isEmpty() ? null : d;
	}

	/** The copy just put back, until Android tells of it; null while none is. */
	private String returned;

	/** What tells one copy from another: its texts and its addresses. */
	private static String told(ClipData d) {
		StringBuilder b = new StringBuilder(texts(d));
		for (int i = 0; i < d.getItemCount(); i++) if (d.getItemAt(i).getUri() != null) b.append(d.getItemAt(i).getUri());
		return b.toString();
	}

	@Override
	public void onPrimaryClipChanged() {
		ClipData d = held();
		if (d == null) return;
		String same = returned;
		returned = null;
		if (told(d).equals(same)) return;
		android.os.PersistableBundle said = d.getDescription().getExtras();
		boolean marked = said != null && said.getBoolean(SENSITIVE);
		String t = texts(d);
		if (!t.isEmpty()) add(t, marked);
		else if (days(c) >= 0 && takes(marked)) {
			ready();
			copied.copied(d, marked || hides(), this);
		}
	}

	/** Whether a copy made here and now may be kept at all. */
	private boolean takes(boolean marked) {
		if (place.locked() || (place.secret() && !hides())) return false;
		return !(marked || hides()) || ClipLimits.sensitive(Store.prefs(c)) != ClipLimits.NEVER;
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
		if (!Store.prefs(c).getBoolean(ClipLinks.ON, Shared.Defaults.CLIP_CLEAN)) return null;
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
		add(t, false);
	}

	/** Whether what is copied here has something to hide, though Android did not say so. */
	private boolean hides() {
		return place.password() || (place.secret() && Store.prefs(c).getBoolean(PRIVATE, Shared.Defaults.CLIP_PRIVATE));
	}

	private void add(String t, boolean marked) {
		boolean sensitive = marked || hides();
		if (!takes(marked)) return;
		if (
			days(c) < 0 || t.trim().isEmpty() || t.length() > Store.prefs(c).getInt(LONGEST, Shared.Defaults.CLIP_LONGEST)
		) return;
		ready();
		Clip k = begin();
		k.text = t;
		k.sensitive = sensitive;
		for (int i = 0; i < all.size(); i++) if (all.get(i).text.equals(t)) {
			like(k, all.remove(i));
			break;
		}
		all.add(0, k);
		bound();
		save();
	}

	/** What is copied again keeps what the user had made of it. */
	private static void like(Clip k, Clip before) {
		k.pinned = before.pinned;
		k.name = before.name;
		k.group = before.group;
		k.rank = before.rank;
		k.sensitive |= before.sensitive;
	}

	/** The sensitive copies still in their time, the last one first: a password field asks for them. */
	List<Clip> secrets() {
		if (!here()) return Collections.emptyList();
		List<Clip> l = new ArrayList<Clip>();
		ClipLimits limits = new ClipLimits(c);
		for (Clip k : all) if (k.sensitive && ClipTimes.now() < limits.end(k)) l.add(k);
		return l;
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
		used();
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
		if (!here()) return Collections.emptyList();
		if (named == null) {
			named = new ArrayList<Clip>();
			for (Clip k : all) if (!k.name.isEmpty() && !k.sensitive) named.add(k);
		}
		return named;
	}

	/** A line of now, with where the user is. */
	Clip begin() {
		Clip k = new Clip();
		k.at = ClipTimes.now();
		k.app = place.app();
		k.label = ClipApps.label(c, k.app);
		return k;
	}

	/** Keeps a screenshot the user took from the bar. */
	void add(File picture, String mime) throws IOException {
		Clip k = expect(picture, mime, ClipTimes.now());
		if (k != null && fill(k, picture)) keep(k);
	}

	private static final String CAPTURE = "capture-";

	/** The line of a screenshot taken at this moment, when it is kept already; else null. */
	Clip captured(long at) {
		ready();
		for (Clip k : all) if (k.picture.startsWith(CAPTURE + at + ".")) return k;
		return null;
	}

	/** The line of a screenshot taken at this moment and about to be kept, or null when none may be. */
	Clip expect(File picture, String mime, long at) {
		// Now, and not with its line: the cleaning that follows the reading would take a file no line names yet.
		ready();
		if (days(c) < 0 || place.secret()) return null;
		Clip k = begin();
		k.at = at;
		String name = picture.getName();
		k.picture = CAPTURE + k.at + name.substring(name.lastIndexOf('.'));
		k.mime = mime;
		return k;
	}

	/** Copies a screenshot and makes its small picture, which takes a while: any thread may do it. Tells whether it could be read. */
	boolean fill(Clip k, File picture) throws IOException {
		pictures(c).mkdirs();
		Captures.copy(new FileInputStream(picture), picture(k));
		Bitmap b = Captures.small(new FileInputStream(picture), SMALLER);
		if (b == null) {
			Store.drop(picture(k));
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
		Collections.sort(all, LAST_FIRST);
		all.removeAll(copied.extra(all));
		littered = true;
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
		look = small;
		bound();
		save();
		if (then != null) then.run();
	}

	/** The last picture copied, small, while the bar offers it. */
	private Bitmap look;
	/** Told when a picture has come, some time after its copy. */
	Runnable then;

	/** The small drawing of `freshPicture`; read from the disk once the keyboard started again. */
	Bitmap look() {
		if (look == null) look = android.graphics.BitmapFactory.decodeFile(thumbnail(freshPicture()).getPath());
		return look;
	}

	/** The picture copied last, while the bar offers it, or null. */
	Clip freshPicture() {
		return offered() && ClipPictures.is(all.get(0)) ? all.get(0) : null;
	}

	/** The line of what is offered, a text or a picture. */
	Clip freshest() {
		return fresh() == null ? freshPicture() : all.get(0);
	}

	/** When the last copy still offered was made; 0 for none. */
	long last() {
		return freshest() == null ? 0 : freshest().at;
	}

	/** Whether the last copy is still to be offered: neither used, nor refused, nor too old. */
	private boolean offered() {
		return here() && !all.isEmpty() && Offered.lives(Store.prefs(c), all.get(0).at, all.get(0).sensitive);
	}

	/** The text copied last, while the bar offers it. */
	String fresh() {
		return offered() && all.get(0).picture.isEmpty() ? all.get(0).text : null;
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

	/** What was copied last was used, refused or removed: the bar offers it no more. */
	void used() {
		look = null;
		if (!all.isEmpty()) Offered.close(Store.prefs(c), all.get(0).at);
	}
}

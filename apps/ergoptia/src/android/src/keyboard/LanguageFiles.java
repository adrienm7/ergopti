package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.ref.WeakReference;
import java.net.HttpURLConnection;
import java.security.DigestOutputStream;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/**
 * Brings the files of the languages: the words, the hotstrings of each language, the names of the emojis and the rarer
 * layouts. Choosing a language is all there is to do. The rules are those of FileKeeper.java, and language-files.md, with
 * the touch keyboard, says how it all fits together. All of it runs on one thread, one transfer at a time, so that two
 * updates asked at once are one; what the pages show is told on the main thread.
 */
final class LanguageFiles {

	/** The switch of the weekly look. */
	static final String AUTOMATIC = "freshWords";
	private static final Handler MAIN = new Handler(Looper.getMainLooper());
	private static final String FOLDER = "language-files",
		PART = "coming.part",
		/** What this one keeps: when it looked, and of which day each file is. */
		KEPT = "language-files",
		LOOKED = "looked",
		TRIED = "tried",
		FAILURES = "failures",
		DATE = "date.";
	private static final String CATALOG = Shared.LanguageFiles.CATALOG_FILE;
	/** aapt unpacks a « .gz » of the application and drops the ending, and its digest is no longer the one of the list. */
	private static final String PACKED = ".gz",
		CARRIED = ".packed";
	static final String HOTSTRINGS = "hotstrings";

	/** Where the files of a complete application are; a test gives its own. */
	interface Inside {
		/** The names of the files, the catalog among them; none in a light application. */
		String[] names() throws IOException;

		InputStream open(String name) throws IOException;
	}

	/** Told on the main thread that a file came. */
	interface Arrival {
		/** @param first Whether nothing served in its place: what comes in the place of another can wait. */
		void came(String kind, boolean first);
	}

	/** Null for the files of the application itself; a test gives those of another one. */
	static Inside inside;
	/** Told on the main thread: a status changed, for the page that shows them, and a file came, for the keyboard. */
	static Runnable changed;
	static Arrival arrived;

	private LanguageFiles() {}

	/** Tells this one too of what changes, after those told already. */
	static void follow(final Runnable then) {
		final Runnable before = changed;
		changed = new Runnable() {
			public void run() {
				if (before != null) before.run();
				then.run();
			}
		};
	}

	// ----- The files on the phone -----

	/** The folder of the files; one that cannot be made holds none, and the keys write all the same. */
	static File folder(Context c) {
		File f = new File(c.getFilesDir(), FOLDER);
		if (!f.isDirectory() && !f.mkdirs()) Log.w("Clavier", f + " not made");
		return f;
	}

	/** The file that serves a need now, in a format this version reads; null without any. */
	static File stored(Context c, String kind, String language) {
		String slot = kind + "." + language + ".";
		String[] all = folder(c).list();
		String found = null;
		if (all != null) for (String name : all) {
			FileCatalog.Named n = name.startsWith(slot) ? FileCatalog.named(name) : null;
			// Two of them for a moment, while the newer one comes: the order of their names, always the same.
			if (n != null && n.known() && (found == null || name.compareTo(found) < 0)) found = name;
		}
		return found == null ? null : new File(folder(c), found);
	}

	/** Of which day a need is served, as « 2026-12-29 », or nothing. */
	static String date(Context c, String slot) {
		return kept(c).getString(DATE + slot, "");
	}

	private static SharedPreferences kept(Context c) {
		return c.getSharedPreferences(KEPT, Context.MODE_PRIVATE);
	}

	// ----- What runs on the thread of the transfers -----

	private static FileKeeper keeper;
	/** The folder of these files: a test makes several applications, each with its own. */
	private static File place;

	/** What the phone holds, read once. */
	private static FileKeeper keeper(Context c) {
		File here = folder(c);
		if (keeper != null && here.equals(place)) return keeper;
		FileKeeper k = new FileKeeper(Shared.LanguageFiles.KEY, wanted(c));
		for (File f : in(here)) {
			if (FileCatalog.named(f.getName()) != null) k.held.add(f.getName());
			else if (f.getName().equals(CATALOG)) k.looked(bytes(f));
			else delete(f);
		}
		try {
			Inside from = inside(c);
			List<String> names = new ArrayList<String>();
			for (String name : from.names()) names.add(name.replace(CARRIED, PACKED));
			byte[] text = names.contains(CATALOG) ? all(from.open(CATALOG)) : null;
			if (k.install(text, names).equals(FileCatalog.NEWER)) write(c, text);
		} catch (IOException e) {
			throw new IllegalStateException("files of the application", e);
		}
		keeper = k;
		place = here;
		return k;
	}

	/** Forgets what was read, for the next application of a test. */
	static void forget() {
		keeper = null;
		complete = null;
		place = null;
		running = null;
		said = new Said();
		quiet = next = null;
		tries = 0;
		asking = false;
		watched = new WeakReference<Context>(null);
		MAIN.removeCallbacksAndMessages(null);
	}

	private static Inside inside(final Context c) {
		if (inside != null) return inside;
		return new Inside() {
			public String[] names() throws IOException {
				return c.getAssets().list(FOLDER);
			}

			public InputStream open(String name) throws IOException {
				return c.getAssets().open(FOLDER + "/" + name.replace(PACKED, CARRIED));
			}
		};
	}

	/** Whether the application carries its files, and so never goes on the Internet for them. */
	static boolean complete(Context c) {
		if (complete == null) try {
			complete = java.util.Arrays.asList(inside(c).names()).contains(CATALOG);
		} catch (IOException e) {
			throw new IllegalStateException("files of the application", e);
		}
		return complete;
	}

	/** What complete() found: the pages ask it again and again. */
	private static Boolean complete;

	private static byte[] all(InputStream in) throws IOException {
		try {
			ByteArrayOutputStream o = new ByteArrayOutputStream();
			byte[] b = new byte[BUFFER];
			for (int n = in.read(b); n > 0; n = in.read(b)) o.write(b, 0, n);
			return o.toByteArray();
		} finally {
			in.close();
		}
	}

	private static final int BUFFER = 1 << 14;

	/** A file of this phone; one that cannot be read is nothing, and is refused as such. */
	private static byte[] bytes(File f) {
		try {
			return all(new FileInputStream(f));
		} catch (IOException e) {
			Log.w("Clavier", f + " not read", e);
			return new byte[0];
		}
	}

	/** What a folder holds, nothing when it cannot be read. */
	static File[] in(File folder) {
		File[] all = folder.listFiles();
		return all == null ? new File[0] : all;
	}

	/** Keeps a text found in a file of megabytes, so that the next start does not unpack it again. */
	static void keep(Context c, File apart, String text) throws IOException {
		File part = File.createTempFile("apart", ".part", c.getCodeCacheDir());
		try {
			Store.write(part, text);
			if (!part.renameTo(apart)) throw new IOException("not renamed");
		} catch (IOException e) {
			// A full phone: the next start finds it again.
			Log.w("Clavier", apart.getName() + " not kept", e);
		} finally {
			delete(part);
		}
	}

	static void delete(File f) {
		if (f.exists() && !f.delete()) Log.w("Clavier", f + " not deleted");
	}

	/** Keeps the catalog, whole: without room for it, the next start looks again. */
	private static void write(Context c, byte[] text) {
		File part = new File(folder(c), PART);
		try {
			OutputStream out = Downloads.written(part);
			try {
				out.write(text);
			} finally {
				out.close();
			}
			if (!part.renameTo(new File(folder(c), CATALOG))) throw new IOException("not renamed");
		} catch (IOException e) {
			Log.w("Clavier", "catalog not kept", e);
		} finally {
			delete(part);
		}
	}

	static List<String> languages(Context c) {
		List<String> r = new ArrayList<String>();
		for (String[] l : Languages.ALL) if (Predictor.uses(c, l[0])) r.add(l[0]);
		return r;
	}

	/** The languages whose hotstrings serve: those of a family that is on, whether their words are offered or not. */
	static List<String> spoken(Context c) {
		List<String> r = new ArrayList<String>();
		for (Store.Family f : Store.FAMILIES) {
			String l = Store.language(f.id);
			if (l != null && Store.family(c, f.id) && !r.contains(l)) r.add(l);
		}
		return r;
	}

	private static List<String> wanted(Context c) {
		Map<String, List<String>> r = new HashMap<String, List<String>>();
		r.put("words", languages(c));
		r.put(HOTSTRINGS, spoken(c));
		return FileKeeper.wanted(r);
	}

	/** Deletes the files the rules let go of, and what was made from them. */
	private static void clean(Context c, FileKeeper k) {
		for (File f : in(folder(c))) if (!f.getName().equals(CATALOG) && !k.held.contains(f.getName())) delete(f);
		Languages.clean(c);
		Packs.clean(c);
	}

	/** Why the look goes on: something is missing, nobody types, or the user asked. */
	private enum Why {
		NEEDED,
		IDLE,
		ASKED,
	}

	private static void work(Context c, Why why) {
		FileKeeper k = keeper(c);
		k.again(wanted(c));
		clean(c, k);
		FileKeeper.Network n = network(c, why);
		String wrong = "";
		if (due(c, k, why)) {
			wrong = n.lets(false) ? look(c, k) : Shared.FreshWords.WAITS_SAVER_CATALOG;
			tell(c, k, n, wrong);
		}
		while (!k.tired(n)) {
			FileCatalog.Entry e = k.copy();
			boolean own = e != null;
			if (!own) e = k.fetch(n);
			if (e == null) break;
			boolean first = !k.plan().serve.containsKey(e.slot());
			String bad = own ? copy(c, e) : download(c, e);
			// The user may have chosen others while it came.
			k.choose(wanted(c));
			if (bad.isEmpty()) end(c, k, e, first);
			else {
				k.lost();
				wrong = bad;
			}
			clean(c, k);
			tell(c, k, network(c, why), wrong);
		}
		tell(c, k, n, wrong);
		later(c, k.tired(n) || (k.catalog == null && !k.complete), why);
	}

	private static boolean due(Context c, FileKeeper k, Why why) {
		if (k.complete) return false;
		if (why == Why.ASKED || k.catalog == null) return true;
		return why == Why.IDLE && looks(c, true).before(now()) == 0;
	}

	private static long now() {
		return TimeUnit.MILLISECONDS.toSeconds(System.currentTimeMillis());
	}

	private static FileKeeper.Looks looks(Context c, boolean held) {
		SharedPreferences p = kept(c);
		FileKeeper.Looks l = new FileKeeper.Looks();
		l.looked = p.getLong(LOOKED, l.looked);
		l.tried = p.getLong(TRIED, l.tried);
		l.failures = p.getInt(FAILURES, 0);
		l.automatic = Store.prefs(c).getBoolean(AUTOMATIC, Shared.Defaults.FRESH_WORDS);
		l.held = held;
		return l;
	}

	/** Looks at the catalog; says what went wrong, or nothing. */
	private static String look(Context c, FileKeeper k) {
		k.look();
		ran(new Running("", 0));
		String wrong = "";
		try {
			byte[] came = Web.net.read(Shared.LanguageFiles.ADDRESS, Shared.LanguageFiles.CATALOG_MOST_BYTES);
			String verdict = k.looked(came);
			if (verdict.equals(FileCatalog.NEWER)) write(c, came);
			else if (verdict.equals(FileCatalog.UNKNOWN_FORMAT)) wrong = Shared.FreshWords.WAITS_NEEDS_APP;
			else if (!verdict.equals(FileCatalog.SAME) && !verdict.equals(FileCatalog.OLDER)) {
				// What answers in place of the site is signed by nobody.
				Log.w("Clavier", "catalog " + verdict);
				wrong = Shared.FreshWords.WAITS_BLOCKED;
			}
		} catch (IOException e) {
			k.lost();
			Log.w("Clavier", "no catalog", e);
			wrong = why(e);
		}
		SharedPreferences.Editor p = kept(c).edit().putLong(TRIED, now());
		if (wrong.isEmpty()) p.putLong(LOOKED, now()).putInt(FAILURES, 0);
		else p.putInt(FAILURES, kept(c).getInt(FAILURES, 0) + 1);
		p.apply();
		ran(null);
		return wrong;
	}

	/** What to say of a transfer that did not end. */
	private static String why(IOException e) {
		if (e instanceof Downloads.Full) return Shared.FreshWords.WAITS_FULL;
		// Not there: no network is to blame.
		if (e instanceof Web.Refused) return ((Web.Refused) e).code == HttpURLConnection.HTTP_NOT_FOUND
			? Shared.FreshWords.WAITS_UNPUBLISHED
			: Shared.FreshWords.WAITS_BLOCKED;
		// Something on the way answers in place of the site, as the filter of a company does.
		return e instanceof javax.net.ssl.SSLException ? Shared.FreshWords.WAITS_BLOCKED : Shared.FreshWords.WAITS_NETWORK;
	}

	/** Copies a file the application carries, checked like one that comes from the network. */
	private static String copy(final Context c, final FileCatalog.Entry e) {
		return taken(
			c,
			e,
			new Source() {
				public void to(OutputStream out) throws IOException {
					InputStream in = inside(c).open(e.file);
					try {
						byte[] b = new byte[BUFFER];
						for (int n = in.read(b); n > 0; n = in.read(b)) out.write(b, 0, n);
					} finally {
						in.close();
					}
				}
			}
		);
	}

	private static String download(Context c, final FileCatalog.Entry e) {
		ran(new Running(e.slot(), e.bytes));
		String wrong = taken(
			c,
			e,
			new Source() {
				public void to(OutputStream out) throws IOException {
					Web.net.save(e.address(), e.bytes, out, follow(e));
				}
			}
		);
		ran(null);
		return wrong;
	}

	private interface Source {
		void to(OutputStream out) throws IOException;
	}

	/** Writes the file under its name once it is whole and the one expected. Says why it could not, or nothing. */
	private static String taken(Context c, FileCatalog.Entry e, Source from) {
		File part = new File(folder(c), PART);
		try {
			MessageDigest digest = FileCatalog.sha256();
			OutputStream out = new DigestOutputStream(Downloads.written(part), digest);
			try {
				from.to(out);
			} finally {
				out.close();
			}
			String verdict = FileKeeper.judge(e, part.length(), FileCatalog.hex(digest.digest()));
			if (!verdict.equals(FileKeeper.WHOLE)) {
				Log.w("Clavier", e.file + " " + verdict);
				return Shared.FreshWords.WAITS_DAMAGED;
			}
			if (!part.renameTo(new File(folder(c), e.file))) throw new Downloads.Full(new IOException("not renamed"));
			return "";
		} catch (IOException x) {
			Log.w("Clavier", e.file + " did not come", x);
			return why(x);
		} finally {
			delete(part);
		}
	}

	/** A file is there: it serves from now on, and the one before it leaves. */
	private static void end(Context c, FileKeeper k, final FileCatalog.Entry e, final boolean first) {
		if (!k.came(FileKeeper.WHOLE).equals(FileKeeper.WHOLE)) return;
		kept(c)
			.edit()
			.putString(DATE + e.slot(), e.date)
			.apply();
		MAIN.post(
			new Runnable() {
				public void run() {
					tries = 0;
					if (arrived != null) arrived.came(e.kind, first);
				}
			}
		);
	}

	/** The network there is. While somebody may type, it is taken for a paid one: only what is missing comes. */
	private static FileKeeper.Network network(Context c, Why why) {
		ConnectivityManager m = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
		return new FileKeeper.Network(
			why == Why.ASKED,
			Downloads.saving(m),
			why == Why.NEEDED || m.isActiveNetworkMetered()
		);
	}

	// ----- When it runs -----

	private static void run(final Context any, final Why why) {
		final Context c = any.getApplicationContext();
		Downloads.ONE.submit(
			new Runnable() {
				public void run() {
					try {
						work(c, why);
					} catch (RuntimeException e) {
						// The thread would keep it for itself, and nothing would ever come.
						Log.e("Clavier", "files of the languages", e);
						throw e;
					}
				}
			}
		);
	}

	/** Makes the files follow what the user chose: the missing ones start to come, the others leave. */
	static void sync(Context c) {
		run(c, Why.NEEDED);
	}

	/** The same for a keyboard that starts: once it has been drawn, then each time a network comes. */
	static void starts(final Context any) {
		final Context c = any.getApplicationContext();
		MAIN.postDelayed(
			new Runnable() {
				public void run() {
					sync(c);
				}
			},
			Downloads.LISTENS_AFTER
		);
		if (watched.get() == c || complete(c)) return;
		watched = new WeakReference<Context>(c);
		Downloads.watch(
			c,
			new Runnable() {
				public void run() {
					tries = 0;
					sync(c);
				}
			}
		);
	}

	/** The application whose network is watched. */
	private static WeakReference<Context> watched = new WeakReference<Context>(null);

	/** The button: looks now, on any network. */
	static void look(Context c) {
		asking = true;
		if (changed != null) changed.run();
		run(c, Why.ASKED);
	}

	/** Whether the user waits for the answer of the button. */
	private static boolean asking;
	private static Runnable quiet;

	/** The keyboard left the screen: if a look is due, it goes once nobody typed for a while. */
	static void rests(final Context c) {
		stirs();
		// Without a catalog, the tries follow one another by themselves.
		if (!said.catalog || complete(c)) return;
		if (looks(c, true).before(now()) != 0 && !(said.newer && !network(c, Why.IDLE).metered)) return;
		quiet = new Runnable() {
			public void run() {
				quiet = null;
				LanguageFiles.run(c, Why.IDLE);
			}
		};
		MAIN.postDelayed(quiet, TimeUnit.SECONDS.toMillis(Shared.LanguageFiles.LOOK_QUIET_SECONDS));
	}

	/** Somebody types again: the look waits. */
	static void stirs() {
		if (quiet != null) MAIN.removeCallbacks(quiet);
		quiet = null;
	}

	/** How many failures followed one another, and the next try. Read and written on the main thread. */
	private static int tries;
	private static Runnable next;

	/** Tries again in a while when something is still missing. */
	private static void later(final Context c, final boolean missing, final Why why) {
		MAIN.post(
			new Runnable() {
				public void run() {
					if (why == Why.ASKED) asking = false;
					if (changed != null) changed.run();
					if (next != null) MAIN.removeCallbacks(next);
					next = null;
					if (!missing) return;
					next = new Runnable() {
						public void run() {
							sync(c);
						}
					};
					MAIN.postDelayed(next, Downloads.wait(tries++));
				}
			}
		);
	}

	// ----- What is said of it -----

	/** A transfer on its way: what it brings, nothing for the catalog, and how far it is. */
	private static final class Running {

		final String slot;
		final int bytes;
		volatile int percent;

		Running(String slot, int bytes) {
			this.slot = slot;
			this.bytes = bytes;
		}
	}

	/** What the pages know, made anew after each step. */
	private static final class Said {

		/** Whether the phone has a catalog, and whether newer files wait for a free network or an idle keyboard. */
		boolean catalog, newer;
		/** Why each need has no file. */
		final Map<String, String> missing = new HashMap<String, String>();
		String wrong = "";
	}

	private static volatile Running running;
	private static volatile Said said = new Said();

	private static void ran(Running now) {
		running = now;
		tell();
	}

	private static void tell() {
		MAIN.post(
			new Runnable() {
				public void run() {
					if (changed != null) changed.run();
				}
			}
		);
	}

	/** Writes down what is missing and why. */
	private static void tell(Context c, FileKeeper k, FileKeeper.Network n, String wrong) {
		FileKeeper.Plan p = k.plan();
		Said s = new Said();
		s.catalog = k.catalog != null;
		s.wrong = wrong;
		for (FileCatalog.Entry e : p.fetch) {
			boolean serves = p.serve.containsKey(e.slot());
			s.newer |= serves && !k.complete;
			if (serves) continue;
			if (k.complete) s.missing.put(e.slot(), Shared.FreshWords.WAITS_NOT_CARRIED);
			else s.missing.put(
				e.slot(),
				!n.lets(false)
					? Shared.FreshWords.WAITS_SAVER.replace("{size}", size(e.bytes))
					: wrong.isEmpty()
						? Shared.FreshWords.WAITS_SOON
						: wrong
			);
		}
		for (Map.Entry<String, String> e : p.lacks.entrySet())
			if (!p.serve.containsKey(e.getKey())) s.missing.put(
				e.getKey(),
				e.getValue().equals(FileKeeper.NEEDS_APP)
					? Shared.FreshWords.WAITS_NEEDS_APP
					: k.complete
						? Shared.FreshWords.WAITS_NOT_CARRIED
						: Shared.FreshWords.WAITS_UNPUBLISHED
			);
		said = s;
		tell();
	}

	private static Web.Progress follow(final FileCatalog.Entry e) {
		return new Web.Progress() {
			public void read(int bytes) {
				Running r = running;
				int percent = (int) (((long) bytes * Downloads.PERCENT) / e.bytes);
				if (r == null || r.percent == percent) return;
				r.percent = percent;
				tell();
			}
		};
	}

	static String size(int bytes) {
		return bytes < ClipSafe.MEGA / 2
			? String.format(Locale.FRANCE, "%.0f Ko", (double) bytes / ClipSafe.KILO)
			: String.format(Locale.FRANCE, "%.1f Mo", (double) bytes / ClipSafe.MEGA);
	}

	/** How far this file is, or what it waits for; nothing once it serves. */
	static String status(Context c, String kind, String language) {
		Running r = running;
		String slot = kind + "." + language;
		if (r != null && r.slot.equals(slot)) return Shared.FreshWords.COMING.replace("{size}", size(r.bytes)).replace(
			"{percent}",
			String.valueOf(r.percent)
		);
		if (stored(c, kind, language) != null) return "";
		Said s = said;
		if (s.missing.containsKey(slot)) return s.missing.get(slot);
		return s.wrong.isEmpty() ? Shared.FreshWords.WAITS_SOON : s.wrong;
	}

	/** What the button says under its name: what goes on, what went wrong, or when it last looked. */
	static String looked(Context c) {
		if (asking || running != null) return Shared.FreshWords.CHECK_RUNNING;
		Said s = said;
		if (!s.wrong.isEmpty()) return s.wrong;
		if (s.newer) return Shared.FreshWords.WAITS_FREE;
		long at = kept(c).getLong(LOOKED, 0);
		return at == 0
			? Shared.FreshWords.CHECK_NEVER
			: Shared.FreshWords.CHECK_DONE.replace("{date}", day(new java.util.Date(TimeUnit.SECONDS.toMillis(at))));
	}

	private static String day(java.util.Date d) {
		return new java.text.SimpleDateFormat("d MMMM yyyy", Locale.FRENCH).format(d);
	}

	/** Of which day the words are, the oldest of the languages chosen; nothing when none came yet. */
	static String dated(Context c) {
		String oldest = "";
		for (String l : languages(c)) {
			String d = date(c, "words." + l);
			if (!d.isEmpty() && (oldest.isEmpty() || d.compareTo(oldest) < 0)) oldest = d;
		}
		if (oldest.isEmpty()) return "";
		try {
			return Shared.FreshWords.DATED.replace(
				"{date}",
				day(new java.text.SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).parse(oldest))
			);
		} catch (java.text.ParseException e) {
			throw new IllegalStateException(oldest, e);
		}
	}
}

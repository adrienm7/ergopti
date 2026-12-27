package keyboard;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.ref.WeakReference;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.zip.GZIPInputStream;

/**
 * The words of the languages the user writes. The app carries none: each is a file published beside it, in the same
 * release, that comes by itself once its language is chosen, and goes when it no longer is. The app knows the size and
 * the SHA-256 of each file, so nothing else is ever kept, whatever answered. The words of an earlier version serve until
 * those of this one are there: the engine refuses a format it does not know. An app built by hand has no release to ask
 * and carries the same files: they take the same way, without the network.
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

	/** The most a file may hold once unpacked. */
	private static final int UNPACKED_MOST = 16 << 20;
	private static final int PERCENT = 100;
	private static final float MEGA = 1000000f;
	/** How long a failure waits for the next try, in minutes; the network coming back shortens it. */
	private static final int[] WAITS = { 1, 5, 30 };
	private static final long MINUTE = 60000L;
	private static final String PACKED = ".gz",
		PREPARED = ".bin";
	/** Enough of the digest to tell the files of two versions apart. */
	private static final int NAMED = 16;

	/** A file this version can download. */
	static final class Offer {

		final String code, address, digest;
		final int bytes;

		private Offer(String base, String line) {
			String[] f = line.split("\t");
			code = f[0];
			address = base + f[1];
			bytes = Integer.parseInt(f[2]);
			digest = f[3];
		}

		private String size() {
			return String.format(Locale.FRANCE, "%.1f Mo", bytes / MEGA);
		}
	}

	/** The list of the app: where the files are, then one line for each. A test gives its own. */
	static String list;
	/** How the address of a file the app carries begins. */
	private static final String CARRIED = "asset:";
	/** Reads a file the app carries; a test gives its own. */
	static Web.Net carried;
	private static final ExecutorService ONE = Executors.newSingleThreadExecutor();
	private static final Handler MAIN = new Handler(Looper.getMainLooper());
	/** How far each download is, in percent, and what the others wait for. Read and written on the main thread. */
	private static final Map<String, Integer> running = new HashMap<String, Integer>();
	private static final Map<String, String> waiting = new HashMap<String, String>();
	private static int tries;
	/** The application whose network is watched. */
	private static WeakReference<Context> watched = new WeakReference<Context>(null);
	/** Told on the main thread: a status changed, for the page that shows them, and words came, for the keyboard. */
	static Runnable changed, arrived;

	private Languages() {}

	/** What this version offers; nothing in a build that no release publishes. */
	static List<Offer> offers(Context c) {
		String text = list;
		try {
			if (text == null) text = Store.asset(c, "words/downloads.tsv");
		} catch (IOException e) {
			throw new IllegalStateException("downloads", e);
		}
		String[] lines = text.trim().split("\n");
		if (!lines[0].startsWith("https://") && !lines[0].startsWith(CARRIED)) return Collections.emptyList();
		List<Offer> r = new ArrayList<Offer>();
		for (int i = 1; i < lines.length; i++) r.add(new Offer(lines[0], lines[i]));
		return r;
	}

	// ----- The files -----

	private static String name(String code) {
		return "words-" + code + "-";
	}

	private static File file(Context c, Offer o) {
		return new File(c.getFilesDir(), name(o.code) + o.digest.substring(0, NAMED) + PACKED);
	}

	/** The files of a folder that hold the words of a language, whole. */
	private static List<File> of(File folder, String code, String end) {
		List<File> r = new ArrayList<File>();
		File[] all = folder.listFiles();
		if (all != null) for (File f : all) if (f.getName().startsWith(name(code)) && f.getName().endsWith(end)) r.add(f);
		return r;
	}

	/** The words of a language on the phone, those of an earlier version included; null without any. */
	static File stored(Context c, String code) {
		List<File> all = of(c.getFilesDir(), code, PACKED);
		return all.isEmpty() ? null : all.get(0);
	}

	/** Where the form the engine opens in a moment goes: a name for each version of the words, so none is taken for another. */
	static File prepared(Context c, File words) {
		return new File(c.getCodeCacheDir(), words.getName().replace(PACKED, PREPARED));
	}

	/** Deletes the words of a language, but this file. */
	private static void clear(Context c, String code, File but) {
		List<File> all = of(c.getFilesDir(), code, PACKED);
		all.addAll(of(c.getCodeCacheDir(), code, PREPARED));
		for (File f : all) if (!f.equals(but) && !f.delete()) Log.w("Clavier", f + " not deleted");
	}

	/** The words of a file, then those it expects after others. */
	static byte[][] read(File words) throws IOException {
		InputStream in = new GZIPInputStream(new FileInputStream(words));
		try {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			byte[] b = new byte[16384];
			int n;
			while ((n = in.read(b)) > 0) {
				out.write(b, 0, n);
				if (out.size() > UNPACKED_MOST) throw new IOException("too large");
			}
			return parts(out.toByteArray());
		} finally {
			in.close();
		}
	}

	/** A file is the length of its first part, on a line, then its two parts. */
	private static byte[][] parts(byte[] all) throws IOException {
		int line = 0;
		while (line < all.length && all[line] != '\n') line++;
		try {
			int first = Integer.parseInt(new String(all, 0, line, "US-ASCII"));
			byte[][] r = { new byte[first], new byte[all.length - line - 1 - first] };
			ByteArrayInputStream from = new ByteArrayInputStream(all, line + 1, all.length);
			for (byte[] part : r) if (from.read(part, 0, part.length) != part.length) throw new IOException("cut short");
			return r;
		} catch (NumberFormatException e) {
			throw new IOException("no length", e);
		} catch (NegativeArraySizeException e) {
			throw new IOException("cut short", e);
		}
	}

	// ----- The downloads -----

	/**
	 * Makes the files follow the languages the user chose: the missing ones start to come, the others leave. Called on the
	 * main thread when the keyboard or its settings open, when a language is chosen, and when the network is back.
	 */
	static void sync(Context any) {
		Context c = any.getApplicationContext();
		watch(c);
		for (String[] g : ALL)
			if (!Predictor.uses(c, g[0])) {
				waiting.remove(g[0]);
				clear(c, g[0], null);
			}
		for (Offer o : offers(c)) {
			if (running.containsKey(o.code) || !Predictor.uses(c, o.code) || file(c, o).isFile()) continue;
			if (!inside(o) && saving(c)) waiting.put(
				o.code,
				o.size() + " : en attente du Wi-Fi, car l’économiseur de données est activé"
			);
			else get(c, o);
		}
		tell();
	}

	private static boolean inside(Offer o) {
		return o.address.startsWith(CARRIED);
	}

	private static byte[] fetch(Context c, Offer o) throws IOException {
		if (!inside(o)) return Web.net.read(o.address, o.bytes, follow(o));
		String name = o.address.substring(CARRIED.length());
		return carried == null ? Store.bytes(c, name) : carried.read(name, o.bytes);
	}

	/** Whether the user asked Android to spare a network paid by what goes through it. */
	private static boolean saving(Context c) {
		ConnectivityManager m = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
		return (
			m.isActiveNetworkMetered() &&
			m.getRestrictBackgroundStatus() == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
		);
	}

	/** Tries again as soon as a network comes. */
	private static void watch(final Context c) {
		if (watched.get() == c) return;
		watched = new WeakReference<Context>(c);
		((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)).registerDefaultNetworkCallback(
			new ConnectivityManager.NetworkCallback() {
				@Override
				public void onAvailable(Network n) {
					MAIN.post(
						new Runnable() {
							public void run() {
								tries = 0;
								sync(c);
							}
						}
					);
				}
			}
		);
	}

	private static void get(final Context c, final Offer o) {
		waiting.remove(o.code);
		running.put(o.code, 0);
		ONE.submit(
			new Runnable() {
				public void run() {
					String said = "";
					try {
						byte[] b = fetch(c, o);
						said = hex(b).equals(o.digest) ? keep(c, o, b) : "Mots reçus abîmés : nouvel essai bientôt";
					} catch (Web.Refused e) {
						said = blocked(e);
					} catch (javax.net.ssl.SSLException e) {
						said = blocked(e);
					} catch (IOException e) {
						Log.w("Clavier", "words of " + o.code, e);
						said = "Mots en attente du réseau";
					}
					end(c, o, said);
				}
			}
		);
	}

	/** Something on the way answers in place of the site, as the filter of a company does. */
	private static String blocked(IOException e) {
		Log.w("Clavier", "words refused", e);
		return "Ce réseau bloque le téléchargement des mots : nouvel essai bientôt";
	}

	private static Web.Progress follow(final Offer o) {
		return new Web.Progress() {
			private int last;

			public void read(int bytes) {
				final int now = (int) (((long) bytes * PERCENT) / o.bytes);
				if (now == last) return;
				last = now;
				MAIN.post(
					new Runnable() {
						public void run() {
							if (running.containsKey(o.code)) running.put(o.code, now);
							tell();
						}
					}
				);
			}
		};
	}

	/** Writes the file under its name once it is whole, then forgets the former one. Says why it could not, or nothing. */
	private static String keep(Context c, Offer o, byte[] b) {
		File part = new File(c.getFilesDir(), "words.part");
		try {
			OutputStream out = new FileOutputStream(part);
			try {
				out.write(b);
			} finally {
				out.close();
			}
			if (!part.renameTo(file(c, o))) throw new IOException("not renamed");
		} catch (IOException e) {
			Log.w("Clavier", "words of " + o.code + " not kept", e);
			if (part.exists() && !part.delete()) Log.w("Clavier", part + " not deleted");
			return "Plus de place pour les mots : nouvel essai bientôt";
		}
		clear(c, o.code, file(c, o));
		return "";
	}

	private static String hex(byte[] b) {
		try {
			StringBuilder r = new StringBuilder();
			for (byte x : MessageDigest.getInstance("SHA-256").digest(b)) r.append(String.format("%02x", x));
			return r.toString();
		} catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException("SHA-256", e);
		}
	}

	private static void end(final Context c, final Offer o, final String said) {
		MAIN.post(
			new Runnable() {
				public void run() {
					running.remove(o.code);
					if (said.isEmpty()) {
						tries = 0;
						if (arrived != null) arrived.run();
						// The user may have changed their mind while it came.
						if (!Predictor.uses(c, o.code)) clear(c, o.code, null);
					} else if (Predictor.uses(c, o.code)) {
						waiting.put(o.code, said);
						later(c);
					}
					tell();
				}
			}
		);
	}

	private static Runnable next;

	private static void later(final Context c) {
		if (next != null) MAIN.removeCallbacks(next);
		next = new Runnable() {
			public void run() {
				sync(c);
			}
		};
		MAIN.postDelayed(next, WAITS[Math.min(tries++, WAITS.length - 1)] * MINUTE);
	}

	private static void tell() {
		if (changed != null) changed.run();
	}

	/** What to say under the name of a language: how far it is, or what it waits for. Nothing once its words are there. */
	static String status(Context c, String code) {
		if (!Predictor.uses(c, code)) return "";
		for (Offer o : offers(c))
			if (o.code.equals(code) && running.containsKey(code)) return o.size() + ", " + running.get(code) + " %";
		if (waiting.containsKey(code)) return waiting.get(code);
		return stored(c, code) == null && offers(c).isEmpty() ? "Cette version d’essai n’a pas ces mots" : "";
	}
}

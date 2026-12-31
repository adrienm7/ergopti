package keyboard;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FilterOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.lang.ref.WeakReference;
import java.security.DigestOutputStream;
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

/**
 * Files published beside the app, each of which comes by itself once it is chosen and leaves when it no longer is. The app
 * knows the size and the SHA-256 of each, so nothing else is ever kept, whatever answered; and it writes them as they
 * come, so that a large one never fills the memory. An app built by hand may carry them: they take the same way.
 */
abstract class Downloads {

	private static final int PERCENT = 100;
	private static final float MEGA = 1000000f;
	/** How long a failure waits for the next try, in minutes; the network coming back shortens it. */
	private static final int[] WAITS = { 1, 5, 30 };
	private static final long MINUTE = 60000L;
	/** In milliseconds: a slow phone has drawn its keyboard by then, and a file that is missing is asked for without waiting. */
	static final long LISTENS_AFTER = Shared.Tuning.DOWNLOADS_LISTENS_AFTER;
	/** How the address of a file the app carries begins. */
	static final String CARRIED = "asset:";
	static final ExecutorService ONE = Executors.newSingleThreadExecutor();
	private static final Handler MAIN = new Handler(Looper.getMainLooper());

	/** A file this version can download. */
	static final class Offer {

		final String code, address, digest;
		final int bytes;

		/** @param line Its code, the end of its address, its size and its digest, between tabulations. */
		Offer(String base, String line) {
			String[] f = line.split("\t");
			code = f[0];
			address = base + f[1];
			bytes = Integer.parseInt(f[2]);
			digest = f[3];
		}

		String size() {
			return String.format(Locale.FRANCE, "%.1f Mo", bytes / MEGA);
		}
	}

	/** The files a list of the app names: where they are, then one line for each. None in a build that no release publishes. */
	static List<Offer> read(String list) {
		String[] lines = list.trim().split("\n");
		if (!lines[0].startsWith("https://") && !lines[0].startsWith(CARRIED)) return Collections.emptyList();
		List<Offer> r = new ArrayList<Offer>();
		for (int i = 1; i < lines.length; i++) r.add(new Offer(lines[0], lines[i]));
		return r;
	}

	/** The phone could not write: it has no room left. */
	private static final class Full extends IOException {

		Full(IOException e) {
			super("not written", e);
		}
	}

	/** What the files hold, to say what waits: « Mots », « mots ». */
	private final String name, named, part;
	/** How far each download is, in percent, and what the others wait for. Read and written on the main thread. */
	final Map<String, Integer> running = new HashMap<String, Integer>();
	final Map<String, String> waiting = new HashMap<String, String>();
	int tries;
	/** The application whose network is watched. */
	private WeakReference<Context> watched = new WeakReference<Context>(null);
	private Runnable next;

	/** @param part How the file that is still coming is called. */
	Downloads(String name, String part) {
		this.name = name;
		this.part = part;
		named = name.toLowerCase(Locale.FRENCH);
	}

	/** What this version offers; nothing in a build that no release publishes. */
	abstract List<Offer> offers(Context c);

	/** Whether the user wants this file now. */
	abstract boolean wanted(Context c, String code);

	/** Where the file goes. */
	abstract File file(Context c, Offer o);

	/** Deletes what the phone holds under this code, but this file. */
	abstract void clear(Context c, String code, File but);

	/** Reads a file the app carries. */
	abstract byte[] carried(Context c, String name, int most) throws IOException;

	/** Told on the main thread: a status changed, then a file came. */
	abstract void changed();

	abstract void arrived();

	/**
	 * Makes the files follow what the user chose: the missing ones start to come. Called on the main thread when the
	 * keyboard or its settings open, when something is chosen, and when the network is back.
	 */
	void sync(Context from) {
		// The application, never the page that asks: a page waiting for the network would stay in memory once closed.
		Context c = from.getApplicationContext();
		watch(c);
		for (Offer o : offers(c)) {
			if (!wanted(c, o.code)) {
				waiting.remove(o.code);
				continue;
			}
			if (running.containsKey(o.code) || file(c, o).isFile()) continue;
			if (!inside(o) && saving(c)) waiting.put(
				o.code,
				o.size() + " : en attente du Wi-Fi, car l’économiseur de données est activé"
			);
			else get(c, o);
		}
		changed();
	}

	private static boolean inside(Offer o) {
		return o.address.startsWith(CARRIED);
	}

	private void fetch(Context c, Offer o, OutputStream to) throws IOException {
		if (inside(o)) to.write(carried(c, o.address.substring(CARRIED.length()), o.bytes));
		else Web.net.save(o.address, o.bytes, to, follow(o));
	}

	/** Whether the user asked Android to spare a network paid by what goes through it. */
	private static boolean saving(Context c) {
		ConnectivityManager m = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
		return (
			m.isActiveNetworkMetered() &&
			m.getRestrictBackgroundStatus() == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
		);
	}

	/** Tries again as soon as a network comes; asks Android for it once the keyboard that starts has been drawn. */
	private void watch(final Context c) {
		if (watched.get() == c) return;
		watched = new WeakReference<Context>(c);
		MAIN.postDelayed(
			new Runnable() {
				public void run() {
					listen(c);
				}
			},
			LISTENS_AFTER
		);
	}

	private void listen(final Context c) {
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

	private void get(final Context c, final Offer o) {
		waiting.remove(o.code);
		running.put(o.code, 0);
		ONE.submit(
			new Runnable() {
				public void run() {
					end(c, o, taken(c, o));
				}
			}
		);
	}

	/** Writes the file under its name once it is whole and the one expected. Says why it could not, or nothing. */
	private String taken(Context c, Offer o) {
		File part = new File(c.getFilesDir(), this.part);
		try {
			MessageDigest digest = MessageDigest.getInstance("SHA-256");
			OutputStream out = new DigestOutputStream(written(part), digest);
			try {
				fetch(c, o, out);
			} finally {
				out.close();
			}
			if (!hex(digest.digest()).equals(o.digest)) return name + " reçus abîmés : nouvel essai bientôt";
			if (!part.renameTo(file(c, o))) throw new Full(new IOException("not renamed"));
			clear(c, o.code, file(c, o));
			return "";
		} catch (Full e) {
			Log.w("Clavier", o.code + " not kept", e);
			return "Plus de place pour les " + named + " : nouvel essai bientôt";
		} catch (Web.Refused e) {
			// Not there: no network is to blame.
			return e.code == java.net.HttpURLConnection.HTTP_NOT_FOUND
				? name + " pas encore publiés : nouvel essai bientôt"
				: blocked(e);
		} catch (javax.net.ssl.SSLException e) {
			return blocked(e);
		} catch (IOException e) {
			Log.w("Clavier", o.code + " did not come", e);
			return name + " en attente du réseau";
		} catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException("SHA-256", e);
		} finally {
			Store.drop(part);
		}
	}

	/** A file to write, whose failures are told apart from those of the network. */
	private static OutputStream written(File f) throws Full {
		try {
			return new FilterOutputStream(new FileOutputStream(f)) {
				@Override
				public void write(byte[] b, int from, int length) throws IOException {
					try {
						out.write(b, from, length);
					} catch (IOException e) {
						throw new Full(e);
					}
				}
			};
		} catch (IOException e) {
			throw new Full(e);
		}
	}

	/** Something on the way answers in place of the site, as the filter of a company does. */
	private String blocked(IOException e) {
		Log.w("Clavier", named + " refused", e);
		return "Ce réseau bloque le téléchargement des " + named + " : nouvel essai bientôt";
	}

	private Web.Progress follow(final Offer o) {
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
							changed();
						}
					}
				);
			}
		};
	}

	static String hex(byte[] digest) {
		StringBuilder r = new StringBuilder();
		for (byte x : digest) r.append(String.format("%02x", x));
		return r.toString();
	}

	private void end(final Context c, final Offer o, final String said) {
		MAIN.post(
			new Runnable() {
				public void run() {
					running.remove(o.code);
					if (said.isEmpty()) {
						tries = 0;
						arrived();
						// The user may have changed their mind while it came.
						if (!wanted(c, o.code)) clear(c, o.code, null);
					} else if (wanted(c, o.code)) {
						waiting.put(o.code, said);
						later(c);
					}
					changed();
				}
			}
		);
	}

	private void later(final Context c) {
		if (next != null) MAIN.removeCallbacks(next);
		next = new Runnable() {
			public void run() {
				sync(c);
			}
		};
		MAIN.postDelayed(next, WAITS[Math.min(tries++, WAITS.length - 1)] * MINUTE);
	}

	/** How far this file is, or what it waits for; nothing once it is there. */
	String status(Context c, String code) {
		if (!wanted(c, code)) return "";
		for (Offer o : offers(c))
			if (o.code.equals(code) && running.containsKey(code)) return o.size() + ", " + running.get(code) + " %";
		return waiting.containsKey(code) ? waiting.get(code) : "";
	}
}

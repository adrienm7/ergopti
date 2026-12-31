package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import javax.crypto.KeyGenerator;
import javax.crypto.Mac;
import javax.crypto.SecretKey;

/**
 * The phrases typed often, kept for the proposal to make hotstrings of them. A phrase still being counted is a print and a
 * number: the print is made with a key that Android never gives out, so the file says nothing of the text. Only one that
 * is proposed is kept as a text, encrypted (Vault), until the user answers. No backup takes these files.
 */
final class PhraseBook {

	/** Makes the print of a text; a test gives its own, as no computer has the Keystore of Android. */
	interface Printer {
		byte[] print(byte[] text) throws GeneralSecurityException, IOException;
	}

	static final String ON = "phrases";
	/** The files of the prints and of the phrase that waits: no backup takes them. */
	static final String COUNTS = "phrases.txt",
		PROPOSED = "phrases.bin";
	private static final String KEY = "phrases",
		STORE = "AndroidKeyStore";
	private static WeakReference<PhraseBook> live = new WeakReference<PhraseBook>(null);

	static Printer printer = new Printer() {
		public byte[] print(byte[] text) throws GeneralSecurityException, IOException {
			Mac m = Mac.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256);
			m.init(key());
			return m.doFinal(text);
		}
	};

	private static SecretKey key() throws GeneralSecurityException, IOException {
		KeyStore s = KeyStore.getInstance(STORE);
		s.load(null);
		SecretKey k = (SecretKey) s.getKey(KEY, null);
		if (k != null) return k;
		KeyGenerator g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, STORE);
		g.init(new KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_SIGN).build());
		return g.generateKey();
	}

	private final Context c;
	private final File file;
	private final Vault vault;
	private final Handler main = new Handler(Looper.getMainLooper());
	/** Called on the main thread when what is proposed changed. */
	private final Runnable then;
	/** Only the thread that writes the files touches them; null until they are read. */
	private List<Phrases.Count> counts;
	private volatile String proposed;
	/** The letters the keys wrote one by one since the last phrase ended. */
	private int byHand;

	PhraseBook(Context c, Runnable then) {
		this.c = c;
		this.then = then;
		file = new File(c.getFilesDir(), COUNTS);
		vault = new Vault(c, PROPOSED);
		later(
			new Runnable() {
				public void run() {
					read();
				}
			}
		);
	}

	/** The one of a keyboard that lives, which the settings speak to. */
	void begin() {
		live = new WeakReference<PhraseBook>(this);
	}

	void stop() {
		if (live.get() == this) live.clear();
	}

	static PhraseBook of(Context c, Runnable then) {
		PhraseBook b = live.get();
		return b != null ? b : new PhraseBook(c, then);
	}

	static boolean on(SharedPreferences p) {
		return p.getBoolean(ON, Shared.Defaults.PHRASES);
	}

	/** Whether a phrase waits for an answer, without reading it. */
	static boolean waits(Context c) {
		return on(Store.prefs(c)) && new Vault(c, PROPOSED).file.exists();
	}

	/** The phrase that waits for an answer, or null. */
	String proposed() {
		return proposed;
	}

	// ----- What is typed -----

	/** A key wrote this. */
	void struck(String ch) {
		if (ch.length() == 1 && Character.isLetter(ch.charAt(0))) byHand++;
	}

	/** A phrase may end where this text does, its last sign included. */
	void ended(String text) {
		int typed = byHand;
		byHand = 0;
		final String phrase = Phrases.of(text);
		if (phrase == null || typed < Phrases.letters(phrase) * Shared.Phrases.BY_HAND) return;
		final long day = LocalDate.now().toEpochDay();
		later(
			new Runnable() {
				public void run() {
					count(phrase, day);
				}
			}
		);
	}

	private void count(String phrase, long day) {
		if (!on(Store.prefs(c)) || written(phrase)) return;
		String print = print(phrase);
		if (print == null) return;
		// One answer at a time: another phrase goes on being counted, and is proposed at its next typing.
		boolean waits = proposed != null;
		if (waits && Phrases.same(proposed).equals(Phrases.same(phrase))) return;
		if (Phrases.typed(counts, print, day, !waits)) propose(phrase);
		keep();
	}

	/** Whether a hotstring of the user writes it already. */
	private boolean written(String phrase) {
		String same = Phrases.same(phrase);
		for (String[] own : Mine.read(Store.mine(c))) if (Phrases.same(own[1]).equals(same)) return true;
		return false;
	}

	private static String print(String phrase) {
		try {
			StringBuilder b = new StringBuilder();
			for (byte x : printer.print(Phrases.same(phrase).getBytes(StandardCharsets.UTF_8)))
				b.append(String.format(java.util.Locale.ROOT, "%02x", x));
			return b.toString();
		} catch (IOException e) {
			return unmade(e);
		} catch (GeneralSecurityException e) {
			return unmade(e);
		} catch (RuntimeException e) {
			// The Keystore of some phones answers so when it is broken.
			return unmade(e);
		}
	}

	private static String unmade(Exception e) {
		Log.w("Clavier", "phrase not counted: " + e.getClass().getSimpleName());
		return null;
	}

	// ----- The answer -----

	/** The user made a hotstring of it, or wants none: it is proposed no more. */
	void answered() {
		final String phrase = proposed;
		if (phrase == null) return;
		final long day = LocalDate.now().toEpochDay();
		proposed = null;
		later(
			new Runnable() {
				public void run() {
					String print = print(phrase);
					if (print != null) Phrases.refuse(counts, print, day);
					propose(null);
					keep();
				}
			}
		);
	}

	/** Nothing stays, neither the counts nor what was refused. */
	void forget() {
		proposed = null;
		byHand = 0;
		later(
			new Runnable() {
				public void run() {
					counts = new ArrayList<Phrases.Count>();
					propose(null);
					keep();
				}
			}
		);
	}

	// ----- The files -----

	private static void later(Runnable r) {
		Clips.later(r);
	}

	private void propose(String phrase) {
		proposed = phrase;
		if (phrase == null) vault.write(Collections.<Clips.Clip>emptyList());
		else {
			Clips.Clip k = new Clips.Clip();
			k.text = phrase;
			vault.write(Collections.singletonList(k));
		}
		main.post(then);
	}

	private void read() {
		counts = new ArrayList<Phrases.Count>();
		if (!on(Store.prefs(c))) {
			if (file.exists() || vault.file.exists()) forget();
			return;
		}
		try {
			if (file.exists()) for (String line : Files.readAllLines(file.toPath(), StandardCharsets.UTF_8)) {
				String[] p = line.split(" ");
				counts.add(new Phrases.Count(p[0], Integer.parseInt(p[1]), Long.parseLong(p[2])));
			}
		} catch (IOException e) {
			unread(e);
		} catch (RuntimeException e) {
			unread(e);
		}
		List<Clips.Clip> l = vault.read();
		if (l.isEmpty()) return;
		proposed = l.get(0).text;
		main.post(then);
	}

	/** Counting begins again: what is lost is a few numbers. */
	private void unread(Exception e) {
		Log.w("Clavier", "phrases not read: " + e.getClass().getSimpleName());
		counts = new ArrayList<Phrases.Count>();
	}

	private void keep() {
		if (counts.isEmpty()) {
			if (file.exists() && !file.delete()) Log.w("Clavier", "phrases not deleted");
			return;
		}
		StringBuilder b = new StringBuilder();
		for (Phrases.Count k : counts) b.append(k.print).append(' ').append(k.times).append(' ').append(k.day).append('\n');
		File part = new File(file.getPath() + ".part");
		try {
			Files.write(part.toPath(), b.toString().getBytes(StandardCharsets.UTF_8));
			if (!part.renameTo(file)) throw new IOException("not renamed");
		} catch (IOException e) {
			Log.w("Clavier", "phrases not written: " + e.getClass().getSimpleName());
		}
	}

	// ----- The bar -----

	/** Adds the proposal, one touch to take it and one to refuse it. */
	void offer(final Clavier k, List<Tip> l, final Selected selected) {
		final String phrase = proposed;
		if (phrase == null) return;
		l.add(
			new Tip("", Shared.Texts.PHRASES_OFFER.replace("{phrase}", Selected.one(phrase)), null) {
				public void run() {
					selected.make(
						phrase,
						new Runnable() {
							public void run() {
								answered();
							}
						}
					);
				}
			}
		);
		l.add(
			new Tip("", Shared.Texts.PHRASES_REFUSE, null) {
				public void run() {
					answered();
					k.followed();
				}
			}
		);
		l.add(
			new Tip("", Shared.Texts.PHRASES_NEVER, null) {
				public void run() {
					Store.prefs(k).edit().putBoolean(ON, false).apply();
					k.said(Shared.Texts.PHRASES_OFF);
				}
			}
		);
	}
}

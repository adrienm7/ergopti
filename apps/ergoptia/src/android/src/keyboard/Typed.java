package keyboard;

import android.content.Context;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * The passwords typed, offered again in the same application for a time the user chose. Off until they turn it on: until
 * then nothing here reads a field, and no file exists. They are encrypted (Vault), and in no backup.
 */
final class Typed {

	/** Shorter, it is a slip or one cell of a code. */
	private static final int SHORTEST = 4,
		LONGEST = 200,
		MOST = 20;
	private static WeakReference<Typed> live = new WeakReference<Typed>(null);
	private final Context c;
	private final Vault vault;
	/** The last one first; null until the file is read. */
	private volatile List<Clips.Clip> all;
	/** Whether they were forgotten while the file was still to be read: what it holds must not come back. */
	private boolean forgotten;
	/** The application of the password field in use; empty for no such field. */
	private String app = "";
	private String text = "";

	Typed(Context c) {
		this.c = c;
		vault = new Vault(c, Vault.TYPED);
		live = new WeakReference<Typed>(this);
		if (on()) read();
		else if (vault.file.exists()) forget();
	}

	static Typed live() {
		return live.get();
	}

	void stop() {
		leave();
		if (live.get() == this) live.clear();
	}

	boolean on() {
		return ClipLimits.typed(Store.prefs(c)) != ClipLimits.NEVER;
	}

	private void read() {
		Clips.later(
			new Runnable() {
				public void run() {
					List<Clips.Clip> l = vault.read();
					synchronized (Typed.this) {
						if (forgotten) return;
						boolean more = all != null;
						if (more) l.addAll(0, all);
						all = l;
						// One was typed before the file was read, and written without the others.
						if (more) tidy();
					}
				}
			}
		);
	}

	/** A field begins: the password of the one before is kept, if it was one. */
	void enter(String app, boolean password) {
		leave();
		this.app = password && on() ? app : "";
	}

	/** Whether what this field holds must be told. */
	boolean listens() {
		return !app.isEmpty();
	}

	/** What the password field holds now. */
	void saw(String now) {
		// Too long, it is not kept at all: its beginning would be offered as the whole.
		if (now.length() > LONGEST) {
			text = "";
			return;
		}
		// Some applications tell dots and not letters.
		if (now.replace("•", "").replace("*", "").isEmpty() && !now.isEmpty()) return;
		// Emptied at once, the field was sent; letter after letter, it was erased.
		if (now.isEmpty() && text.length() > 1) return;
		text = now;
	}

	/** The field ends, or the keyboard. */
	private void leave() {
		String t = text,
			from = app;
		text = app = "";
		if (from.isEmpty() || t.length() < SHORTEST || !on()) return;
		Clips.Clip k = new Clips.Clip();
		k.at = ClipTimes.now();
		k.app = from;
		k.label = ClipApps.label(c, from);
		k.text = t;
		k.sensitive = true;
		synchronized (this) {
			List<Clips.Clip> l = known();
			for (int i = l.size() - 1; i >= 0; i--) if (l.get(i).app.equals(from) && l.get(i).text.equals(t)) l.remove(i);
			l.add(0, k);
			while (l.size() > MOST) l.remove(l.size() - 1);
			all = l;
		}
		tidy();
	}

	private List<Clips.Clip> known() {
		return all == null ? new ArrayList<Clips.Clip>() : new ArrayList<Clips.Clip>(all);
	}

	/** Those of this application still in their time, the last one first. */
	List<Clips.Clip> of(String app) {
		if (all == null || app.isEmpty() || !on()) return Collections.emptyList();
		ClipLimits limits = new ClipLimits(c);
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : known()) if (k.app.equals(app) && ClipTimes.now() < limits.typedEnd(k)) l.add(k);
		return l;
	}

	/** Forgets those past their time, or all once it is off, and writes the others. */
	synchronized void tidy() {
		final List<Clips.Clip> l = Forget.left(c, Vault.TYPED, known());
		all = l;
		Clips.later(
			new Runnable() {
				public void run() {
					vault.write(l);
				}
			}
		);
	}

	synchronized void forget() {
		text = "";
		forgotten = true;
		all = new ArrayList<Clips.Clip>();
		tidy();
	}

	/** The same whether a keyboard lives or not. */
	static void forgetAll(Context c) {
		if (live() != null) live().forget();
		else new Typed(c).forget();
	}
}

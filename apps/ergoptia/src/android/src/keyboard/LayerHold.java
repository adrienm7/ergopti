package keyboard;

import java.util.ArrayList;
import java.util.List;

/**
 * One key held to open a layer, such as the space bar for navigation, and the fingers that land meanwhile: is it a tap in
 * fast typing, or a layer? It is a layer once the key was held alone for its whole delay, or slid, and only for a finger
 * that then stays with it a moment: two thumbs that overlap never open it.
 */
final class LayerHold {

	/** What the keyboard does, in this order. */
	interface Host {
		void opens();
		/** The other finger does what its key says on the layer. */
		void acts(int finger);
		void closes();
		/** The held key writes what a tap on it writes. */
		void taps();
		/** The other finger writes its letter. */
		void types(int finger);
	}

	/** No moment to wait for. */
	static final long NEVER = Long.MAX_VALUE;

	private static final class Other {

		final int finger;
		final long acts;

		Other(int finger, long acts) {
			this.finger = finger;
			this.acts = acts;
		}
	}

	private final Host host;
	private final long opensAt;
	private final int overlap;
	private final List<Other> others = new ArrayList<Other>();
	private boolean open, used, over;

	/** @param delay How long the key is held before its layer opens, in ms, as `overlap`. */
	LayerHold(Host host, long now, int delay, int overlap) {
		this.host = host;
		this.overlap = overlap;
		opensAt = now + delay;
	}

	boolean isOpen() {
		return open;
	}

	/** When `at` must be called next if nothing happens before. */
	long next() {
		if (over) return NEVER;
		long next = open || used ? NEVER : opensAt;
		return others.isEmpty() ? next : Math.min(next, others.get(0).acts);
	}

	/** Time passes. */
	void at(long now) {
		if (over) return;
		if (!open && !used && now >= opensAt) open();
		while (!others.isEmpty() && others.get(0).acts <= now) act(others.remove(0));
	}

	/** The key slides: it moves the cursor, so it is no tap any more, and only another finger opens the layer. */
	void slides(long now) {
		at(now);
		used = true;
	}

	/** @return Whether the layer takes this finger; otherwise it types as if no key was held. */
	boolean lands(int finger, long now) {
		at(now);
		if (over) return false;
		if (!open && !used) {
			over = true;
			host.taps();
			return false;
		}
		if (!open) open();
		// The one before is meant too: nobody rolls over three keys.
		while (!others.isEmpty()) act(others.remove(0));
		if (used) act(new Other(finger, now));
		else others.add(new Other(finger, now + overlap));
		return true;
	}

	/** Another finger lifts while the key is held: it was a press of its own. */
	void lifts(int finger, long now) {
		at(now);
		for (int i = 0; i < others.size(); i++) if (others.get(i).finger == finger) {
			act(others.remove(i));
			return;
		}
	}

	/** The key is let go. */
	void ends(long now) {
		at(now);
		if (over) return;
		over = true;
		if (open) host.closes();
		if (!used) host.taps();
		for (Other o : others) host.types(o.finger);
		others.clear();
	}

	private void open() {
		open = true;
		host.opens();
	}

	private void act(Other o) {
		used = true;
		host.acts(o.finger);
	}
}

package keyboard;

import android.content.SharedPreferences;
import java.util.HashMap;
import java.util.Map;

/**
 * The layer under the fingers: opened by a key that stays pressed (the space bar), or kept open by pressing that key
 * twice. LayerHold tells a layer from two thumbs in a hurry; this class knows which key does what meanwhile.
 */
final class LayerTouch implements LayerHold.Host {

	/** What the keyboard does for it; a finger is the number Android gives it. */
	interface Keys {
		HeldLayer navigation();

		/** A layer opened or closed: other signs on the keys. */
		void layered();

		/** The key that was held writes what a tap on it writes. */
		void taps();

		/** A finger the layer had taken writes its letter. */
		void types(int finger);

		/** Does what a key of the layer says; `again` when the finger stays. */
		void plays(HeldLayer.Deed deed, boolean again);

		/** Does the usual work of a key the layer leaves alone, such as Backspace. */
		void presses(int finger);

		/** Repeats this while the finger stays. */
		void again(Runnable what);
	}

	/** The setting of a key that opens a layer while it is held, after which comes its place; and whether the layer is as in a mirror. */
	static final String KEY = "layerKey_",
		MIRROR = "layerMirror";
	/** The layers a key opens, as the setting names them. */
	static final String NONE = Shared.Choices.LAYER_KEYS_ID[0],
		NAVIGATION = Shared.Choices.LAYER_KEYS_ID[1],
		SIGNS = Shared.Choices.LAYER_KEYS_ID[2];

	private static final String DIGIT = "Digit";

	private final Keys keys;
	private final android.os.Handler hand;
	private final Map<Integer, Board.Key> taken = new HashMap<Integer, Board.Key>();
	private final Runnable tick = new Runnable() {
		public void run() {
			long now = now();
			hold.at(now);
			waits(now);
		}
	};
	private LayerHold hold;
	private int holder;
	private String opener = "",
		opens = NONE,
		open = NONE;
	private boolean locked, acted, mirrored;
	/** When this key was last tapped, to tell the second press. */
	private static final long LONG_AGO = Long.MIN_VALUE / 2;
	private long tapped = LONG_AGO;
	private Board board, mirroredBoard;
	private final Map<String, String> twins = new HashMap<String, String>();

	LayerTouch(Keys keys, android.os.Handler hand) {
		this.keys = keys;
		this.hand = hand;
	}

	private static long now() {
		return android.os.SystemClock.uptimeMillis();
	}

	/** The place of a key, as the layers name it; null for one that has none. */
	static String place(Board.Key k) {
		switch (k.kind) {
			case Board.SPACE:
				return "Space";
			case Board.TAB:
				return "Tab";
			case Board.CAPS:
				return "CapsLock";
			case Board.ALT:
				return "AltRight";
			case Board.TEXT:
				// The digits of a keyboard that has no row of them in its layout.
				return k.label == null && k.code.length() == 1 && Character.isDigit(k.code.charAt(0)) ? DIGIT + k.code : null;
			default:
				return k.kind == Board.CHAR ? k.code : null;
		}
	}

	/** The layer that this key opens while it is held. */
	static String opens(SharedPreferences p, Board.Key k) {
		String place = place(k);
		if (place == null) return NONE;
		return p.getString(KEY + place, k.kind == Board.SPACE ? Shared.Defaults.LAYER_KEY_SPACE : NONE);
	}

	/** The open layer, as the setting names it. */
	String open() {
		return open;
	}

	boolean isNavigating() {
		return open.equals(NAVIGATION);
	}

	boolean isLocked() {
		return locked;
	}

	/** Whether this key keeps the layer open, or closes it. */
	boolean isOpener(Board.Key k) {
		return !open.equals(NONE) && opener.equals(place(k));
	}

	/** Whether a slide of the key that is held still moves the cursor: not once the layer served. */
	boolean slides() {
		if (acted) return false;
		hold.slides(now());
		return true;
	}

	/** What a key does on the layer that moves in the text; null for one that keeps its usual work or that the layer leaves free. */
	HeldLayer.Deed deed(Board.Key k) {
		String place = place(k);
		if (place == null) return null;
		return keys.navigation().of(mirrored ? twin(place) : place, false);
	}

	/** Whether the layer says something of this key, or leaves it empty; the others do their usual work. */
	boolean covers(Board.Key k) {
		if (isOpener(k) || place(k) == null) return false;
		return k.kind == Board.CHAR || k.kind == Board.TEXT || deed(k) != null;
	}

	/** Does what a key of the layer says, for who presses it without a finger. */
	void plays(Board.Key k) {
		keys.plays(deed(k), false);
	}

	/** The key at the same distance of the other edge, in the same row. */
	private String twin(String place) {
		if (board != mirroredBoard) {
			mirroredBoard = board;
			twins.clear();
			for (Board.Key k : board.keys) {
				if (k.kind != Board.CHAR) continue;
				float at = board.width - k.x - k.w / 2,
					best = k.w;
				for (Board.Key o : board.keys) {
					float far = Math.abs(o.x + o.w / 2 - at);
					if (o.kind != Board.CHAR || o.y != k.y || far >= best) continue;
					best = far;
					twins.put(k.code, o.code);
				}
			}
		}
		return twins.containsKey(place) ? twins.get(place) : place;
	}

	// ----- The fingers -----

	/** A finger lands on a key, alone: whether the key opens a layer when it stays. */
	boolean begins(int finger, Board.Key k, SharedPreferences p) {
		String layer = opens(p, k);
		if (layer.equals(NONE)) return false;
		if (!opener.equals(place(k))) tapped = LONG_AGO;
		opener = place(k);
		opens = layer;
		mirrored = p.getBoolean(MIRROR, Shared.Defaults.LAYER_MIRROR);
		holder = finger;
		acted = false;
		long now = now();
		hold = new LayerHold(this, now, p.getInt("hold", Shared.Defaults.HOLD), Shared.Tuning.LAYER_HOLD_OVERLAP);
		locked = now - tapped < Shared.Tuning.LAYER_HOLD_TWICE_MS;
		waits(now);
		return true;
	}

	boolean isHeld() {
		return hold != null;
	}

	/** Whether a finger that lands may be the layer's: asked first, so that usual typing makes nothing for it. */
	boolean listens() {
		return hold != null || !open.equals(NONE);
	}

	boolean holds(int finger) {
		return hold != null && finger == holder;
	}

	/** Another finger lands: whether the layer takes it. */
	boolean takes(int finger, Board.Key k) {
		if (hold == null) {
			if (isOpener(k)) close();
			else {
				taken.put(finger, k);
				acts(finger);
			}
			return true;
		}
		taken.put(finger, k);
		long now = now();
		boolean takes = hold.lands(finger, now);
		if (takes) waits(now);
		else {
			taken.clear();
			forget();
		}
		return takes;
	}

	/** A finger lifts: whether it was one of the layer. */
	boolean lifts(int finger) {
		if (holds(finger)) {
			LayerHold ended = hold;
			forget();
			ended.ends(now());
			taken.clear();
			return true;
		}
		if (!taken.containsKey(finger)) return false;
		long now = now();
		if (hold != null) {
			hold.lifts(finger, now);
			waits(now);
		}
		taken.remove(finger);
		return true;
	}

	/** The key that is held turned out to do something else, as a gesture of several fingers. */
	void forget() {
		hold = null;
		hand.removeCallbacks(tick);
	}

	/** Leaves the layer at once. */
	void stop() {
		forget();
		taken.clear();
		tapped = LONG_AGO;
		close();
	}

	private void close() {
		locked = false;
		if (open.equals(NONE)) return;
		open = NONE;
		keys.layered();
	}

	private void waits(long now) {
		hand.removeCallbacks(tick);
		if (hold.next() != LayerHold.NEVER) hand.postDelayed(tick, Math.max(0, hold.next() - now));
	}

	// ----- What LayerHold asks -----

	@Override
	public void opens() {
		open = opens;
		keys.layered();
	}

	@Override
	public void acts(final int finger) {
		acted = true;
		final Board.Key k = taken.get(finger);
		// The key of the signs leaves the layer: it would show nothing of its own under it.
		if (k.kind == Board.PAGE) close();
		if (!isNavigating() || !covers(k)) {
			keys.presses(finger);
			return;
		}
		final HeldLayer.Deed d = deed(k);
		keys.plays(d, false);
		if (d == null || !d.repeats) return;
		keys.again(
			new Runnable() {
				int n;

				public void run() {
					keys.plays(d, true);
					hand.postDelayed(this, Eraser.wait(++n));
				}
			}
		);
	}

	/** The keys on the screen, for a layer as in a mirror. */
	void on(Board board) {
		this.board = board;
	}

	@Override
	public void closes() {
		// Pressed twice, the layer stays after the finger.
		if (!locked) close();
	}

	@Override
	public void taps() {
		// The second press keeps the layer: it writes nothing more.
		if (locked && !open.equals(NONE)) return;
		locked = false;
		tapped = now();
		keys.taps();
	}

	@Override
	public void types(int finger) {
		if (!locked) keys.types(finger);
	}
}

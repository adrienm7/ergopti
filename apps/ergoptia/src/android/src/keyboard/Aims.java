package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Where this user touches each key, and the areas moved there; the drawing never moves. Only two numbers and a count are
 * kept per key, never what was typed, in a file of their own that no exported copy of the settings takes.
 */
final class Aims {

	static final String ON = "aims";
	/** The file of what is learned, apart from the settings. */
	static final String FILE = "touches";
	/** The touches it takes before any area moves. */
	static final int LEAST = Shared.Tuning.TURNS_LEAST;
	/** A key remembers about its last touches: a new habit replaces an old one. */
	private static final int MEMORY = Shared.Tuning.TURNS_MEMORY;
	/**
	 * How many touches of its own weigh as much, for a key, as the habit of the whole keyboard. Measured on sentences typed
	 * with simulated fingers: with less, the keys touched seldom follow their own noise and careful fingers write worse.
	 */
	private static final float SHARED = Shared.Tuning.TURNS_SHARED;
	/** An area moves by at most this, in keys, and a touch further than FAR from a key says nothing about it. */
	static final float MOST = (float) Shared.Tuning.AIMS_MOST,
		FAR = Shared.Tuning.AIMS_FAR;
	private static final int PENDING = Shared.Tuning.TURNS_PENDING;

	/** The mean of the touches of a key, from its center, in key widths and in row heights. */
	static final class Spot {

		int n;
		float x, y;

		void add(float dx, float dy) {
			n = Math.min(MEMORY, n + 1);
			x += (dx - x) / n;
			y += (dy - y) / n;
		}
	}

	/** Everything learned in one place: a layout, on one screen, for one hand or both. */
	static final class Place {

		final Map<String, Spot> keys = new HashMap<String, Spot>();
		int touches;

		void add(String code, float dx, float dy) {
			Spot s = keys.get(code);
			if (s == null) keys.put(code, (s = new Spot()));
			s.add(dx, dy);
			touches++;
		}

		String write() {
			StringBuilder b = new StringBuilder().append(touches);
			for (Map.Entry<String, Spot> e : keys.entrySet())
				b.append(';')
					.append(e.getKey())
					.append(':')
					.append(e.getValue().n)
					.append(':')
					.append(e.getValue().x)
					.append(':')
					.append(e.getValue().y);
			return b.toString();
		}

		static Place read(String s) {
			Place p = new Place();
			String[] all = s.split(";");
			p.touches = Integer.parseInt(all[0]);
			for (int i = 1; i < all.length; i++) {
				String[] f = all[i].split(":");
				Spot k = new Spot();
				k.n = Integer.parseInt(f[1]);
				k.x = Float.parseFloat(f[2]);
				k.y = Float.parseFloat(f[3]);
				p.keys.put(f[0], k);
			}
			return p;
		}
	}

	/** What is learned everywhere, shared by the keyboard and its settings. */
	private static final Map<String, Place> KNOWN = new HashMap<String, Place>();

	private static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	/** Forgets every touch, everywhere; the keyboard that is open forgets too. */
	static void forget(Context c) {
		for (Place p : KNOWN.values()) {
			p.keys.clear();
			p.touches = 0;
		}
		file(c).edit().clear().apply();
	}

	/** A touch that waits for the end of its word, which may tell that another key was meant. */
	private static final class Touch {

		String code, letter;
		float x, y, dx, dy;
	}

	private final Context c;
	private String name = "";
	private Place place = new Place();
	private boolean on, listens;
	/** Whether something was learned since the last save, and how many touches the areas were computed from. */
	private boolean dirty;
	private int measured = -1;
	/** How many times the areas were computed. */
	private int turn;
	private final List<Touch> pending = new ArrayList<Touch>();
	private final Map<String, float[]> moved = new HashMap<String, float[]>();

	Aims(Context c) {
		this.c = c;
	}

	/** The board in use, as it was given. */
	String where() {
		return name;
	}

	/** The keyboard is now this one, in this place. */
	void at(String name) {
		on = Store.prefs(c).getBoolean(ON, Shared.Defaults.AIMS);
		if (!name.equals(this.name)) {
			save();
			this.name = name;
		}
		place = KNOWN.get(name);
		if (place == null) {
			String s = file(c).getString(name, "");
			place = s.isEmpty() ? new Place() : Place.read(s);
			KNOWN.put(name, place);
		}
		measure();
	}

	/** Another field: whether it may be learned from. A password never is. */
	void field(boolean learns) {
		settle();
		listens = learns;
		on = Store.prefs(c).getBoolean(ON, Shared.Defaults.AIMS);
		if (measured != place.touches) measure();
	}

	int touches() {
		return place.touches;
	}

	/** Changes whenever the areas may have. */
	int turn() {
		return turn;
	}

	/** Whether the areas have moved. */
	boolean ready() {
		return on && place.touches >= LEAST;
	}

	Spot spot(String code) {
		return place.keys.get(code);
	}

	/** Computes how far each area moves. It only changes between two fields, never under the finger. */
	private void measure() {
		measured = place.touches;
		turn++;
		moved.clear();
		if (!ready()) return;
		float n = 0,
			x = 0,
			y = 0;
		for (Spot s : place.keys.values()) {
			n += s.n;
			x += s.n * s.x;
			y += s.n * s.y;
		}
		if (n == 0) return;
		x /= n;
		y /= n;
		// A key touched seldom moves as the keyboard as a whole does.
		moved.put("", new float[] { most(x), most(y) });
		for (Map.Entry<String, Spot> e : place.keys.entrySet()) {
			Spot s = e.getValue();
			moved.put(e.getKey(), new float[] {
				most((s.n * s.x + SHARED * x) / (s.n + SHARED)),
				most((s.n * s.y + SHARED * y) / (s.n + SHARED)),
			});
		}
	}

	private static float most(float v) {
		return Math.max(-MOST, Math.min(MOST, v));
	}

	private static final float[] STILL = { 0, 0 };

	/** How far the area of a key moves, in key widths and in row heights; only the keys of the layout do. */
	float[] shift(Board.Key k) {
		if (moved.isEmpty() || k.kind != Board.CHAR) return STILL;
		float[] m = moved.get(k.code);
		return m == null ? moved.get("") : m;
	}

	/** Whether what the fingers do may be remembered: the user agrees, and the field takes ordinary text. */
	boolean learns() {
		return on && listens;
	}

	/** How far a touch is from an area: over 0 outside; inside, the less the nearer to its middle. Two areas that overlap share. */
	static float away(RectF r, float x, float y) {
		float dx = Math.max(0, Math.max(r.left - x, x - r.right)),
			dy = Math.max(0, Math.max(r.top - y, y - r.bottom));
		if (dx > 0 || dy > 0) return dx * dx + dy * dy * 4;
		float inX = (2 * (x - r.centerX())) / r.width(),
			inY = (2 * (y - r.centerY())) / r.height();
		return inX * inX + inY * inY - 2;
	}

	// ----- Learning -----

	/** A finger wrote this letter with this key: at x, y on the keyboard, dx, dy from the middle of the key. */
	void touch(String code, String letter, float x, float y, float dx, float dy) {
		if (!on || !listens) return;
		if (pending.size() == PENDING) settle();
		Touch t = new Touch();
		t.code = code;
		t.letter = Hotstrings.lower(letter);
		t.x = x;
		t.y = y;
		t.dx = dx;
		t.dy = dy;
		pending.add(t);
	}

	/** The last letter was erased: nobody knows which key that touch meant. */
	void erase() {
		if (!pending.isEmpty()) pending.remove(pending.size() - 1);
	}

	/** The word is finished as it was typed. */
	void settle() {
		for (Touch t : pending)
			if (Math.abs(t.dx) < FAR && Math.abs(t.dy) < FAR) {
				place.add(t.code, t.dx, t.dy);
				dirty = true;
			}
		pending.clear();
	}

	/** The word was corrected: a letter that became its neighbor was a touch of that neighbor. */
	void mended(String typed, String good, List<Board.Key> keys, Layout layout) {
		int end = pending.size();
		// The sign that ended the word may have been touched too.
		if (end > 0 && !typed.isEmpty() && !Hotstrings.lower(typed).endsWith(pending.get(end - 1).letter)) end--;
		int from = end - typed.length();
		if (from >= 0 && typed.length() == good.length()) for (int i = 0; i < typed.length(); i++) {
			Touch t = pending.get(from + i);
			String meant = Hotstrings.lower(good.substring(i, i + 1));
			if (!t.letter.equals(Hotstrings.lower(typed.substring(i, i + 1)))) break;
			if (meant.equals(t.letter)) continue;
			for (Board.Key k : keys) {
				if (k.kind != Board.CHAR || !meant.equals(layout.at(k.code, 0))) continue;
				float dx = t.x - k.x - k.w / 2,
					dy = t.y - k.y - k.h / 2;
				// Further, the hand knew its key and the mind did not: letters swapped, an accent forgotten.
				if (Math.abs(dx) >= FAR || Math.abs(dy) >= FAR) continue;
				t.code = k.code;
				t.dx = dx;
				t.dy = dy;
			}
		}
		settle();
	}

	void save() {
		settle();
		if (dirty && place.touches > 0) file(c).edit().putString(name, place.write()).apply();
		dirty = false;
	}
}

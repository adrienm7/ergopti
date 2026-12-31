package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/**
 * The settings as a screen on its side, or an unfolded one, sees them: each size has a value of its own there once the
 * user chose one, and follows the usual one until then. A phone on its side is as wide as an unfolded one held upright,
 * so its width does not tell them apart: the least side of the screen does. Whoever reads a size asks for it by its
 * usual name.
 */
final class Lying implements SharedPreferences {

	/** Whether the sizes of a screen on its side are set apart. */
	static final String APART = "sizesApart",
		/** The same for an unfolded screen, held either way. */
		OPEN_APART = "openApart";
	/** What the names of these sizes end with, before the mode when each mode has its own. */
	static final String END = "_flat",
		OPEN_END = "_open";
	static final String[] OF_MODE = { "height", "width", "side", "below", "gap", "apart" },
		OF_ALL = Shared.Modes.APART_EVERY_MODE;
	/** The side the keys are pushed to, which the handles choose: a page has no row for it. */
	static final String HELD = "hand";
	private static final Map<String, String> FLAT = names(END),
		OPEN = names(OPEN_END);

	private static Map<String, String> names(String end) {
		Map<String, String> r = new HashMap<String, String>();
		for (Mode m : Mode.values()) {
			for (String n : OF_MODE) r.put(n + m.key, n + end + m.key);
			r.put(HELD + m.key, HELD + end + m.key);
		}
		for (String n : OF_ALL) r.put(n, n + end);
		return r;
	}

	private final SharedPreferences p;
	private final Map<String, String> names;
	/** What the names of the sizes in use end with. */
	final String end;

	private Lying(SharedPreferences p, String end) {
		this.p = p;
		this.end = end;
		names = end.equals(END) ? FLAT : OPEN;
	}

	/** What tells the sizes of these settings from the usual ones, or an empty text. */
	static String end(SharedPreferences p) {
		return p instanceof Lying ? ((Lying) p).end : "";
	}

	/** Whether the screen is the inner one of a foldable, or that of a tablet: wide whichever way it is held. */
	static boolean unfolded(Context c) {
		return c.getResources().getConfiguration().smallestScreenWidthDp >= Store.WIDE;
	}

	static boolean lies(Context c) {
		return c.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
	}

	/** Whether the sizes of such a screen are its own. */
	static boolean apart(SharedPreferences p, String end) {
		return end.equals(END)
			? p.getBoolean(APART, Shared.Defaults.SIZES_APART)
			: p.getBoolean(OPEN_APART, Shared.Defaults.OPEN_APART);
	}

	/** The settings for the screen as it stands now. */
	static SharedPreferences of(SharedPreferences p, boolean lies, boolean unfolded) {
		SharedPreferences s = lies && apart(p, END) ? new Lying(p, END) : p;
		// What an unfolded screen has not chosen is that of the screen on its side, then the usual one.
		return unfolded && apart(p, OPEN_END) ? new Lying(s, OPEN_END) : s;
	}

	/** Every size of a mode that ends like this goes back to the usual one. */
	static void forget(SharedPreferences p, Mode m, String end) {
		Editor e = p.edit();
		for (String n : OF_MODE) e.remove(n + end + m.key);
		e.remove(HELD + end + m.key);
		for (String n : OF_ALL) e.remove(n + end);
		e.apply();
	}

	@Override
	public int getInt(String name, int usual) {
		String own = names.get(name);
		return own != null && p.contains(own) ? p.getInt(own, usual) : p.getInt(name, usual);
	}

	@Override
	public Map<String, ?> getAll() {
		return p.getAll();
	}

	@Override
	public String getString(String name, String usual) {
		return p.getString(name, usual);
	}

	@Override
	public Set<String> getStringSet(String name, Set<String> usual) {
		return p.getStringSet(name, usual);
	}

	@Override
	public long getLong(String name, long usual) {
		return p.getLong(name, usual);
	}

	@Override
	public float getFloat(String name, float usual) {
		return p.getFloat(name, usual);
	}

	@Override
	public boolean getBoolean(String name, boolean usual) {
		return p.getBoolean(name, usual);
	}

	@Override
	public boolean contains(String name) {
		return p.contains(name);
	}

	@Override
	public Editor edit() {
		return p.edit();
	}

	@Override
	public void registerOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {
		p.registerOnSharedPreferenceChangeListener(l);
	}

	@Override
	public void unregisterOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {
		p.unregisterOnSharedPreferenceChangeListener(l);
	}
}

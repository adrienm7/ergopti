package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/**
 * The settings as a screen on its side sees them: each size has a value of its own there once the user chose one, and
 * follows the upright one until then. Whoever reads a size asks for it by its usual name.
 */
final class Lying implements SharedPreferences {

	/** Whether the sizes of a screen on its side are set apart. */
	static final String APART = "sizesApart";
	/** What the names of these sizes end with, before the mode when each mode has its own. */
	static final String END = "_flat";
	static final String[] OF_MODE = { "height", "width", "side", "below", "gap", "apart" },
		OF_ALL = { "text", "space", "lines", "barHeight" };
	private static final Map<String, String> NAMES = new HashMap<String, String>();

	static {
		for (String n : OF_MODE) for (Mode m : Mode.values()) NAMES.put(n + m.key, n + END + m.key);
		for (String n : OF_ALL) NAMES.put(n, n + END);
	}

	private final SharedPreferences p;

	private Lying(SharedPreferences p) {
		this.p = p;
	}

	static boolean lies(Context c) {
		return c.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
	}

	/** The settings for the screen as it stands now. */
	static SharedPreferences of(SharedPreferences p, boolean lies) {
		return lies && p.getBoolean(APART, false) ? new Lying(p) : p;
	}

	/** Every setting of a mode on its side goes back to the upright one. */
	static void forget(SharedPreferences p, Mode m) {
		Editor e = p.edit();
		for (String n : OF_MODE) e.remove(n + END + m.key);
		for (String n : OF_ALL) e.remove(n + END);
		e.apply();
	}

	@Override
	public int getInt(String name, int usual) {
		String own = NAMES.get(name);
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

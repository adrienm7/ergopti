package keyboard;

import android.content.SharedPreferences;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The settings as one situation sees them: an exception made there, else the general value. Whoever reads a setting
 * asks for it by its usual name and knows nothing of the exceptions. What is written goes where the value in force came
 * from, so that a button of the keyboard always changes what is seen; the page of a situation writes exceptions alone.
 */
final class InForce implements SharedPreferences {

	private final SharedPreferences file;
	/** Whether everything written is an exception. */
	private final boolean excepts;
	private volatile List<String> now;

	InForce(SharedPreferences file) {
		this.file = file;
		excepts = false;
		now = Collections.emptyList();
	}

	/** The settings of one situation, for the page that changes them. */
	InForce(SharedPreferences file, String situation) {
		this.file = file;
		excepts = true;
		now = Collections.singletonList(situation);
	}

	List<String> now() {
		return now;
	}

	/** The keyboard is somewhere else: which settings have another value there. */
	Set<String> move(List<String> to) {
		Set<String> all = new HashSet<String>();
		Map<String, ?> stored = file.getAll();
		List<String> before = now;
		if (before.equals(to)) return all;
		for (String setting : Shared.Situations.ROWS) {
			Object was = value(setting, stored);
			now = to;
			Object is = value(setting, stored);
			now = before;
			if (was == null ? is != null : !was.equals(is)) all.add(setting);
		}
		now = to;
		return all;
	}

	/** What a setting is here, or null when that is what it is until the user chooses. */
	Object value(String setting) {
		return value(setting, file.getAll());
	}

	private Object value(String setting, Map<String, ?> all) {
		String at = at(setting);
		return all.containsKey(at) ? all.get(at) : Situation.usual(at);
	}

	/** The name of the value in force. */
	private String at(String setting) {
		String[] keys = Situation.keys(setting);
		if (keys == null) return setting;
		List<String> in = now;
		for (int i = 0; i < in.size(); i++) {
			String key = keys[Situation.place(in.get(i))];
			if (file.contains(key) || Situation.usual(key) != null) return key;
		}
		return setting;
	}

	/** Whether these are the settings of one situation, for its page. */
	boolean isPage() {
		return excepts;
	}

	/** The name of the exception that the page of a situation writes. */
	String key(String setting) {
		return Situation.takes(setting) ? Situation.key(now.get(0), setting) : setting;
	}

	/** Where a choice goes. */
	private String to(String setting) {
		return excepts ? key(setting) : at(setting);
	}

	public boolean getBoolean(String key, boolean or) {
		String at = at(key);
		Boolean usual = Situation.usual(at);
		return file.getBoolean(at, usual == null ? or : usual);
	}

	public int getInt(String key, int or) {
		return file.getInt(at(key), or);
	}

	public long getLong(String key, long or) {
		return file.getLong(at(key), or);
	}

	public float getFloat(String key, float or) {
		return file.getFloat(at(key), or);
	}

	public String getString(String key, String or) {
		return file.getString(at(key), or);
	}

	public Set<String> getStringSet(String key, Set<String> or) {
		return file.getStringSet(at(key), or);
	}

	public boolean contains(String key) {
		String at = at(key);
		return file.contains(at) || Situation.usual(at) != null;
	}

	/** All that is stored, under the names it is stored: what is in force is asked by name. */
	public Map<String, ?> getAll() {
		return file.getAll();
	}

	public void registerOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {
		file.registerOnSharedPreferenceChangeListener(l);
	}

	public void unregisterOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {
		file.unregisterOnSharedPreferenceChangeListener(l);
	}

	public Editor edit() {
		return new Writer(file.edit());
	}

	/** Writes each value where the one in force is. */
	private final class Writer implements Editor {

		private final Editor e;

		Writer(Editor e) {
			this.e = e;
		}

		public Editor putString(String key, String v) {
			e.putString(to(key), v);
			return this;
		}

		public Editor putStringSet(String key, Set<String> v) {
			e.putStringSet(to(key), v);
			return this;
		}

		public Editor putInt(String key, int v) {
			e.putInt(to(key), v);
			return this;
		}

		public Editor putLong(String key, long v) {
			e.putLong(to(key), v);
			return this;
		}

		public Editor putFloat(String key, float v) {
			e.putFloat(to(key), v);
			return this;
		}

		public Editor putBoolean(String key, boolean v) {
			e.putBoolean(to(key), v);
			return this;
		}

		public Editor remove(String key) {
			e.remove(to(key));
			return this;
		}

		public Editor clear() {
			e.clear();
			return this;
		}

		public boolean commit() {
			return e.commit();
		}

		public void apply() {
			e.apply();
		}
	}
}

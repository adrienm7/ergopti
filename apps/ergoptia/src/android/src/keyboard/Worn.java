package keyboard;

import android.content.Context;
import android.content.ContextWrapper;
import android.content.SharedPreferences;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/** A context whose settings are others than the real ones: a keyboard made with it shows them before they are chosen. */
final class Worn extends ContextWrapper {

	private final SharedPreferences worn;

	Worn(Context c, Map<String, ?> settings) {
		super(c);
		worn = new Fixed(settings);
	}

	@Override
	public SharedPreferences getSharedPreferences(String name, int mode) {
		return worn;
	}

	/** Makes the stored settings those of the map, in one change. */
	static void put(SharedPreferences p, Map<String, ?> settings) {
		SharedPreferences.Editor e = p.edit();
		Map<String, ?> now = p.getAll();
		for (String k : now.keySet()) if (!settings.containsKey(k)) e.remove(k);
		for (Map.Entry<String, ?> x : settings.entrySet()) {
			Object v = x.getValue();
			if (v.equals(now.get(x.getKey()))) continue;
			if (v instanceof Boolean) e.putBoolean(x.getKey(), (Boolean) v);
			else if (v instanceof Integer) e.putInt(x.getKey(), (Integer) v);
			else if (v instanceof Long) e.putLong(x.getKey(), (Long) v);
			else e.putString(x.getKey(), (String) v);
		}
		e.apply();
	}

	/** Settings nobody changes. */
	private static final class Fixed implements SharedPreferences {

		private final Map<String, Object> all;

		Fixed(Map<String, ?> all) {
			this.all = new HashMap<String, Object>(all);
		}

		@SuppressWarnings("unchecked")
		private <T> T of(String name, T usual) {
			Object v = all.get(name);
			return v == null ? usual : (T) v;
		}

		@Override
		public Map<String, ?> getAll() {
			return all;
		}

		@Override
		public String getString(String name, String usual) {
			return of(name, usual);
		}

		@Override
		public Set<String> getStringSet(String name, Set<String> usual) {
			return of(name, usual);
		}

		@Override
		public int getInt(String name, int usual) {
			return of(name, usual);
		}

		@Override
		public long getLong(String name, long usual) {
			return of(name, usual);
		}

		@Override
		public float getFloat(String name, float usual) {
			return of(name, usual);
		}

		@Override
		public boolean getBoolean(String name, boolean usual) {
			return of(name, usual);
		}

		@Override
		public boolean contains(String name) {
			return all.containsKey(name);
		}

		@Override
		public Editor edit() {
			throw new UnsupportedOperationException("a preview changes no setting");
		}

		@Override
		public void registerOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {}

		@Override
		public void unregisterOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {}
	}
}

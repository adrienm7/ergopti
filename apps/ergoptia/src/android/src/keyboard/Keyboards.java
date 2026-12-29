package keyboard;

import android.content.SharedPreferences;
import android.view.InputDevice;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** What each physical keyboard keeps: its layout and its shape. Android names it by a digest that stays the same. */
final class Keyboards {

	static final String KEY = "hw_",
		NAME = ".name",
		LAYOUT = ".layout",
		SHAPE = ".shape";
	/** The layout of a keyboard that follows the one of the screen. */
	static final String SAME = "";

	private Keyboards() {}

	static String key(String id, String what) {
		return KEY + id + what;
	}

	/** The name of a keyboard stays on this phone: it may be that of a person. */
	static boolean named(String key) {
		return key.startsWith(KEY) && key.endsWith(NAME);
	}

	/** The digest of the keyboard that gave a key, or nothing for one Android knows no more of. */
	static String id(int device) {
		InputDevice d = InputDevice.getDevice(device);
		return d == null || d.isVirtual() || d.getDescriptor() == null ? "" : d.getDescriptor();
	}

	/** Remembers a keyboard by the name it gives itself, so that the settings can offer it. */
	static void see(SharedPreferences p, String id, int device) {
		if (id.isEmpty()) return;
		String name = InputDevice.getDevice(device).getName();
		if (!name.equals(p.getString(key(id, NAME), null))) p.edit().putString(key(id, NAME), name).apply();
	}

	static List<String> seen(SharedPreferences p) {
		List<String> all = new ArrayList<String>();
		for (String k : p.getAll().keySet()) if (named(k)) all.add(k.substring(KEY.length(), k.length() - NAME.length()));
		Collections.sort(all);
		return all;
	}

	static String layout(SharedPreferences p, String id) {
		return p.getString(key(id, LAYOUT), SAME);
	}

	static String shape(SharedPreferences p, String id) {
		return p.getString(key(id, SHAPE), Places.ISO);
	}

	static void forget(SharedPreferences p, String id) {
		p.edit().remove(key(id, NAME)).remove(key(id, LAYOUT)).remove(key(id, SHAPE)).apply();
	}
}

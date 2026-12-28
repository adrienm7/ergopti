package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.File;
import java.io.IOException;
import java.util.Arrays;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/** All the settings and the imported layouts in one file. The copied texts, the e-mail addresses and the background picture stay out of it. */
final class Backup {

	private static final int FORMAT = 1;
	private static final List<String> LOCAL = Arrays.asList(
		"back",
		"backAt",
		"captureSeen",
		EmojiUses.COUNTS,
		HeldUses.COUNTS,
		Mails.KNOWN,
		Clavier.LEARNED,
		PerApp.SEEN,
		// The network is turned on by hand, on each phone.
		Web.ON,
		// The pictures are not in the file, so their number is not either.
		Memes.COUNT
	);

	/** Whether a setting stays on this phone: no file holds it, and none changes it. The keys of the sites are secrets. */
	private static boolean local(String name) {
		return (
			LOCAL.contains(name) ||
			name.startsWith(Web.KEY) ||
			name.startsWith(Turns.KEY) ||
			Practice.local(name) ||
			Keyboards.named(name)
		);
	}

	private Backup() {}

	static String write(Context c) throws IOException, JSONException {
		JSONObject yes = new JSONObject(),
			numbers = new JSONObject(),
			texts = new JSONObject(),
			layouts = new JSONObject();
		for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet()) {
			if (local(e.getKey())) continue;
			Object v = e.getValue();
			(v instanceof Boolean ? yes : v instanceof Integer ? numbers : texts).put(
				e.getKey(),
				v instanceof Boolean || v instanceof Integer ? v : v.toString()
			);
		}
		for (File f : Store.imported(c).listFiles())
			if (f.getName().endsWith(".json")) layouts.put(f.getName().replace(".json", ""), new JSONObject(Store.text(f)));
		return new JSONObject()
			.put("format", FORMAT)
			.put("booleans", yes)
			.put("numbers", numbers)
			.put("texts", texts)
			.put("layouts", layouts)
			.toString(1);
	}

	/**
	 * Replaces the settings by those of the file, read whole before anything is changed. A setting this version does not
	 * have, or that holds something else here, is left out.
	 *
	 * @return How many were left out.
	 */
	static int read(Context c, String file) throws IOException, JSONException {
		JSONObject o = new JSONObject(file),
			yes = o.getJSONObject("booleans"),
			numbers = o.getJSONObject("numbers"),
			texts = o.getJSONObject("texts"),
			layouts = o.getJSONObject("layouts");
		if (o.getInt("format") != FORMAT) throw new JSONException("version inconnue");
		SharedPreferences p = Store.prefs(c);
		SharedPreferences.Editor e = p.edit();
		for (String k : p.getAll().keySet()) if (!local(k)) e.remove(k);
		int left = 0;
		for (JSONObject kind : new JSONObject[] { yes, numbers, texts })
			for (Iterator<String> i = kind.keys(); i.hasNext(); ) {
				String k = i.next();
				Object v = kind.get(k);
				if (local(k) || !Known.takes(k, v)) left++;
				else if (v instanceof Boolean) e.putBoolean(k, (Boolean) v);
				else if (v instanceof Integer) e.putInt(k, (Integer) v);
				else e.putString(k, (String) v);
			}
		for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
			String k = i.next();
			if (!k.matches("own-[a-z0-9-]*")) throw new JSONException("nom de disposition");
			Layout.parse(k, layouts.getJSONObject(k).toString());
		}
		String now = texts.optString("layout", Store.LAYOUT);
		boolean known = layouts.has(now);
		if (!known) for (Store.Item t : Store.items(c)) known |= t.id.equals(now);
		if (!known) throw new JSONException("disposition absente : " + now);
		for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
			String k = i.next();
			Store.write(new File(Store.imported(c), k + ".json"), layouts.getJSONObject(k).toString());
		}
		e.apply();
		return left;
	}
}

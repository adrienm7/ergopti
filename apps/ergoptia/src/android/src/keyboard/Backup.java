package keyboard;

import android.content.Context;
import java.io.File;
import java.io.IOException;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/** All the settings and the imported layouts in one file. The copied texts, the e-mail
 * addresses and the background picture stay out of it, and the learned words too until they are asked for. */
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

	/** Whether a file carries the learned words: off until asked for, since they tell a lot of who typed them. */
	static final String WORDS = "backupWords";
	private static final String LEARNED = "learned",
		/** The layers of the user: a file of a version before them has none. */
		LAYERS = "layers";

	private Backup() {}

	/** The settings, with the learned words when asked for. */
	static String write(Context c, boolean words) throws IOException, JSONException {
		String learned = words ? Learned.text(c) : "";
		JSONObject o = new JSONObject(write(c));
		if (!learned.isEmpty()) o.put(LEARNED, new JSONObject(learned));
		return o.toString(1);
	}

	static String write(Context c) throws IOException, JSONException {
		JSONObject yes = new JSONObject(),
			numbers = new JSONObject(),
			texts = new JSONObject(),
			layouts = new JSONObject(),
			layers = new JSONObject();
		Navigation.convert(c);
		for (String id : Navigation.own(c)) layers.put(id, Navigation.text(c, id));
		for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet()) {
			Object v = e.getValue();
			// Only what is known to be a setting: a copied text or a password another part of the keyboard would keep here
			// under a name of its own never leaves the phone.
			if (local(e.getKey()) || !Known.takes(e.getKey(), v)) continue;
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
			.put(LAYERS, layers)
			.toString(1);
	}

	/** The settings of a file, read whole and judged, before anything is changed. */
	static final class Plan {

		/** Every setting as it would be, those of this phone alone included. */
		final Map<String, Object> after = new HashMap<String, Object>();
		private final JSONObject layouts, layers;
		/** The learned words of the file, or null. */
		final JSONObject learned;
		/** How many settings this version does not have, or that hold something else here. */
		int left;

		private Plan(Context c, String file) throws JSONException {
			JSONObject o = Store.json(file);
			layouts = o.getJSONObject("layouts");
			layers = o.has(LAYERS) ? o.getJSONObject(LAYERS) : new JSONObject();
			learned = o.optJSONObject(LEARNED);
			if (o.getInt("format") != FORMAT) throw new JSONException("version inconnue");
			for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet())
				if (local(e.getKey())) after.put(e.getKey(), e.getValue());
			for (String part : new String[] { "booleans", "numbers", "texts" }) {
				JSONObject kind = o.getJSONObject(part);
				for (Iterator<String> i = kind.keys(); i.hasNext(); ) {
					String k = i.next();
					Object v = kind.get(k);
					if (local(k) || !Known.takes(k, v)) left++;
					else after.put(k, v);
				}
			}
			for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
				String k = i.next();
				if (!k.matches("own-[a-z0-9-]*")) throw new JSONException("nom de disposition");
				Layout.parse(k, layouts.getJSONObject(k).toString());
			}
			for (Iterator<String> i = layers.keys(); i.hasNext(); ) {
				String k = i.next();
				if (!Navigation.isOwn(k) || !HeldLayer.read(layers.getString(k)).isWritable()) throw new JSONException(
					"couche " + k
				);
			}
			String now = o.getJSONObject("texts").optString("layout", Shared.Defaults.LAYOUT);
			boolean known = layouts.has(now);
			if (!known) for (Store.Item t : Store.items(c)) known |= t.id.equals(now);
			if (!known) throw new JSONException("disposition absente : " + now);
			if (learned != null) Learned.check(learned);
		}

		/** Puts the settings of the file in the place of those of this phone. */
		void apply(Context c) throws IOException, JSONException {
			for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
				String k = i.next();
				Store.write(new File(Store.imported(c), k + ".json"), layouts.getJSONObject(k).toString());
			}
			for (Iterator<String> i = layers.keys(); i.hasNext(); ) {
				String k = i.next();
				Navigation.write(c, k, layers.getString(k));
			}
			Worn.put(Store.prefs(c), after);
			// The settings of a version before become a file at once.
			Navigation.convert(c);
		}
	}

	static Plan plan(Context c, String file) throws JSONException {
		return new Plan(c, file);
	}

	/**
	 * Replaces the settings by those of the file. A setting this version does not have, or that holds something else
	 * here, is left out.
	 *
	 * @return How many were left out.
	 */
	static int read(Context c, String file) throws IOException, JSONException {
		Plan p = new Plan(c, file);
		p.apply(c);
		return p.left;
	}
}

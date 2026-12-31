package keyboard;

import android.content.Context;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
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

	/** A backup holds the settings file as it is; the first ones held a list of each kind of value. */
	private static final int FORMAT = Shared.Config.BACKUP_FORMAT,
		BEFORE_CONFIG = Shared.Config.BACKUP_BEFORE_CONFIG;
	private static final String CONFIG = "config";
	private static final List<String> LOCAL = Arrays.asList(
		"back",
		"backAt",
		"captureSeen",
		Names.ASKED,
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
	static boolean local(String name) {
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
	private static final String LEARNED = "learned";

	private Backup() {}

	/** The settings, with the learned words when asked for. */
	static String write(Context c, boolean words) throws IOException, JSONException {
		String learned = words ? Learned.text(c) : "";
		JSONObject o = new JSONObject(write(c));
		if (!learned.isEmpty()) o.put(LEARNED, new JSONObject(learned));
		return o.toString(1);
	}

	static String write(Context c) throws IOException, JSONException {
		JSONObject texts = new JSONObject(),
			layouts = new JSONObject();
		// Only what is known to be a setting: a copied text or a password another part of the keyboard would keep here
		// under a name of its own never leaves the phone.
		for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet())
			if (!local(e.getKey()) && !ConfigFile.holds(e.getKey()) && Known.takes(e.getKey(), e.getValue())) texts.put(
				e.getKey(),
				e.getValue()
			);
		for (File f : Store.imported(c).listFiles())
			if (f.getName().endsWith(".json")) layouts.put(f.getName().replace(".json", ""), new JSONObject(Store.text(f)));
		return new JSONObject()
			.put("format", FORMAT)
			.put(CONFIG, ConfigFile.text(c))
			.put("texts", texts)
			.put("layouts", layouts)
			.toString(1);
	}

	/** The settings of a file, read whole and judged, before anything is changed. */
	static final class Plan {

		/** Every setting as it would be, those of this phone alone included. */
		final Map<String, Object> after = new HashMap<String, Object>();
		private final JSONObject layouts;
		/** The learned words of the file, or null. */
		final JSONObject learned;
		/** The settings this version does not have, or that hold something else here. */
		final List<String> left = new ArrayList<String>();
		/** The lines of the file that say nothing. */
		final List<Integer> broken = new ArrayList<Integer>();
		/** The settings file that came, whose comments stay; null when only its settings do. */
		private String config;

		private Plan(Context c, String file) throws JSONException {
			boolean config = !file.trim().startsWith("{");
			JSONObject o = config ? new JSONObject() : Store.json(file);
			layouts = config ? o : o.getJSONObject("layouts");
			learned = o.optJSONObject(LEARNED);
			for (Map.Entry<String, ?> e : Store.prefs(c).getAll().entrySet())
				// A settings file says what it changes; a backup says all there is.
				if (config || local(e.getKey())) after.put(e.getKey(), e.getValue());
			if (config) take(file);
			else if (o.getInt("format") == FORMAT) take((this.config = o.getString(CONFIG)));
			else if (o.getInt("format") != BEFORE_CONFIG) throw new JSONException("version inconnue");
			for (String part : new String[] { "booleans", "numbers", "texts" }) {
				JSONObject kind = o.optJSONObject(part);
				if (kind == null) continue;
				for (Iterator<String> i = kind.keys(); i.hasNext(); ) {
					String k = i.next();
					Object v = kind.get(k);
					if (local(k) || !Known.takes(k, v)) left.add(k);
					else after.put(k, v);
				}
			}
			for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
				String k = i.next();
				if (!k.matches("own-[a-z0-9-]*")) throw new JSONException("nom de disposition");
				Layout.parse(k, layouts.getJSONObject(k).toString());
			}
			Object now = after.get("layout");
			boolean known = now == null || layouts.has((String) now);
			if (!known) for (Store.Item t : Store.items(c)) known |= t.id.equals(now);
			if (!known) throw new JSONException("disposition absente : " + now);
			if (learned != null) Learned.check(learned);
		}

		private void take(String file) throws JSONException {
			ConfigFile.Said said = new ConfigFile.Said(new Toml(file));
			if (said.isNothing()) throw new JSONException("aucun réglage");
			after.putAll(said.settings);
			left.addAll(said.unknown);
			broken.addAll(said.broken);
		}

		/** Puts the settings of the file in the place of those of this phone. */
		void apply(Context c) throws IOException, JSONException {
			for (Iterator<String> i = layouts.keys(); i.hasNext(); ) {
				String k = i.next();
				Store.write(new File(Store.imported(c), k + ".json"), layouts.getJSONObject(k).toString());
			}
			Worn.put(Store.prefs(c), after);
			ConfigFile.write(c, config);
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
		return p.left.size();
	}
}

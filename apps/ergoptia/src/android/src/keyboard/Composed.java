package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The widgets their user composes, by the description that phones and computers share (composed_widget.json): what one may
 * hold, what a size shows of it, and where they are kept. composed_widget_vectors.json hold it to the other systems.
 */
final class Composed {

	/** The widget that shows one of them. */
	static final String WIDGET = "mine";
	/** The fields of a description, and of its parts. */
	static final String ID = "id",
		NAME = "name",
		TITLE = "title",
		SIZE = "size",
		COLOR = "color",
		TRANSPARENCY = "transparency",
		PARTS = "parts",
		KIND = "kind",
		FIGURE = "figure",
		METRIC = "metric",
		TEXT = "text",
		IMAGE = "image",
		IMAGE_FILE = "file",
		BUTTON = "button",
		ACTION = "action",
		LABEL = "label",
		VALUE = "value";
	/** The color that is the one of the keyboard. */
	static final String THEME = "theme";
	private static final String SCHEMA = "schema",
		FILE = "composed";
	private static final List<String> FIELDS = Arrays.asList(SCHEMA, ID, NAME, TITLE, SIZE, COLOR, TRANSPARENCY, PARTS),
		KINDS = Arrays.asList(Shared.Composed.KINDS_ID),
		ACTIONS = Arrays.asList(Shared.Composed.ACTIONS_ID);
	/** How well a picture is kept: what is lost does not show under the tiles. */
	private static final int QUALITY = Shared.Composed.IMAGE_QUALITY;

	private Composed() {}

	// ----- What one may hold -----

	/** The field a description is refused for, or an empty text. */
	static String refused(JSONObject d) {
		if (d.optInt(SCHEMA) != Shared.Composed.SCHEMA) return SCHEMA;
		String strange = strange(d, FIELDS);
		if (!strange.isEmpty()) return strange;
		if (!d.optString(ID).matches(Shared.Composed.ID)) return ID;
		if (!says(d, NAME)) return NAME;
		if (d.has(TITLE) && !says(d, TITLE)) return TITLE;
		if (Arrays.asList(Shared.Composed.SIZES).indexOf(d.optString(SIZE)) < 0) return SIZE;
		if (Arrays.asList(Shared.Composed.COLORS).indexOf(d.optString(COLOR)) < 0) return COLOR;
		if (Arrays.binarySearch(Shared.Composed.TRANSPARENCY, d.optInt(TRANSPARENCY, -1)) < 0) return TRANSPARENCY;
		JSONArray parts = d.optJSONArray(PARTS);
		if (parts == null || parts.length() == 0) return PARTS;
		int[] many = new int[KINDS.size()];
		for (int i = 0; i < parts.length(); i++) {
			JSONObject part = parts.optJSONObject(i);
			String field = part == null ? KIND : refusedPart(part);
			if (!field.isEmpty()) return field;
			many[KINDS.indexOf(part.optString(KIND))]++;
		}
		for (int k = 0; k < many.length; k++) if (many[k] > Shared.Composed.KINDS_MOST[k]) return PARTS;
		return "";
	}

	private static String refusedPart(JSONObject part) {
		String kind = part.optString(KIND);
		if (!KINDS.contains(kind)) return KIND;
		List<String> fields = new ArrayList<String>(Collections.singletonList(KIND)),
			texts = new ArrayList<String>();
		if (kind.equals(FIGURE)) fields.add(METRIC);
		else if (kind.equals(IMAGE)) fields.add(IMAGE_FILE);
		else if (kind.equals(TEXT)) texts.add(TEXT);
		else if (kind.equals(BUTTON)) {
			int i = ACTIONS.indexOf(part.optString(ACTION));
			if (i < 0) return ACTION;
			fields.add(ACTION);
			texts.add(LABEL);
			if (!Shared.Composed.ACTIONS_TAKES[i].isEmpty()) texts.add(Shared.Composed.ACTIONS_TAKES[i]);
		}
		fields.addAll(texts);
		String strange = strange(part, fields);
		if (!strange.isEmpty()) return strange;
		if (
			kind.equals(FIGURE) && Arrays.asList(Shared.Widgets.OPTIONS_METRIC).indexOf(part.optString(METRIC)) < 0
		) return METRIC;
		if (kind.equals(IMAGE) && !part.optString(IMAGE_FILE).matches(Shared.Composed.IMAGE_PATTERN)) return IMAGE_FILE;
		for (String field : texts) if (!says(part, field)) return field;
		return "";
	}

	private static String strange(JSONObject d, List<String> fields) {
		for (java.util.Iterator<String> i = d.keys(); i.hasNext(); ) {
			String field = i.next();
			if (!fields.contains(field)) return field;
		}
		return "";
	}

	/** The most characters of a text. */
	static int most(String field) {
		if (field.equals(NAME)) return Shared.Composed.LENGTHS_NAME;
		if (field.equals(TITLE)) return Shared.Composed.LENGTHS_TITLE;
		if (field.equals(LABEL)) return Shared.Composed.LENGTHS_LABEL;
		return field.equals(TEXT) ? Shared.Composed.LENGTHS_TEXT : Shared.Composed.LENGTHS_VALUE;
	}

	/** Whether a text says something and is no longer than allowed. */
	private static boolean says(JSONObject d, String field) {
		String s = d.optString(field);
		return !s.trim().isEmpty() && s.codePointCount(0, s.length()) <= most(field);
	}

	// ----- What a size shows -----

	/** The most of a kind there may be, in a size or in all. */
	static int most(String kind, String size) {
		int i = Arrays.asList(Shared.Composed.ROOMS_SIZE).indexOf(size);
		if (kind.equals(FIGURE)) return Shared.Composed.ROOMS_FIGURE[i];
		if (kind.equals(TEXT)) return Shared.Composed.ROOMS_TEXT[i];
		if (kind.equals(IMAGE)) return Shared.Composed.ROOMS_IMAGE[i];
		return kind.equals(BUTTON) ? Shared.Composed.ROOMS_BUTTON[i] : Shared.Composed.ROOMS_PARTS[i];
	}

	/** Whether a part holds what its user wrote or chose. */
	private static boolean isPrivate(JSONObject part) {
		return (
			Shared.Composed.KINDS_PRIVATE[KINDS.indexOf(part.optString(KIND))] ||
			(part.has(ACTION) && Shared.Composed.ACTIONS_PRIVATE[ACTIONS.indexOf(part.optString(ACTION))])
		);
	}

	/** Whether this phone has a part. */
	static boolean here(JSONObject part) {
		return (
			Shared.Composed.KINDS_HERE[KINDS.indexOf(part.optString(KIND))] &&
			(!part.has(ACTION) || Shared.Composed.ACTIONS_HERE[ACTIONS.indexOf(part.optString(ACTION))])
		);
	}

	/** The parts a size draws, by their numbers; those kept without being drawn go into `left`. */
	static List<Integer> shown(JSONArray parts, String size, boolean locked, List<Integer> left) {
		List<Integer> drawn = new ArrayList<Integer>();
		int[] taken = new int[KINDS.size()];
		int all = 0;
		for (int i = 0; i < parts.length(); i++) {
			JSONObject part = parts.optJSONObject(i);
			String kind = part.optString(KIND);
			int k = KINDS.indexOf(kind);
			boolean behind = kind.equals(IMAGE);
			if (!here(part) || taken[k] >= most(kind, size) || (!behind && all >= most(PARTS, size))) {
				left.add(i);
				continue;
			}
			taken[k]++;
			if (!behind) all++;
			if (!locked || !isPrivate(part)) drawn.add(i);
		}
		return drawn;
	}

	// ----- Where they are -----

	private static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	/** All of them, by their names. */
	static List<JSONObject> all(Context c) {
		TreeMap<String, JSONObject> l = new TreeMap<String, JSONObject>();
		for (String id : file(c).getAll().keySet()) {
			JSONObject d = of(c, id);
			// Two may have one name.
			l.put(d.optString(NAME) + "\n" + id, d);
		}
		return new ArrayList<JSONObject>(l.values());
	}

	/** One of them, or null when it was deleted. */
	static JSONObject of(Context c, String id) {
		String s = file(c).getString(id, null);
		try {
			return s == null ? null : new JSONObject(s);
		} catch (JSONException e) {
			throw new IllegalStateException(id, e);
		}
	}

	/** A name for a widget or a picture that no other has, on no other device. */
	static String fresh() {
		return java.util.UUID.randomUUID().toString().replace("-", "");
	}

	/** A first one, to change: two figures, which show something at once. */
	static JSONObject made(String name) {
		try {
			JSONArray parts = new JSONArray();
			for (String metric : new String[] { Shared.Widgets.DEFAULTS_METRIC, "words" })
				parts.put(new JSONObject().put(KIND, FIGURE).put(METRIC, metric));
			return new JSONObject()
				.put(SCHEMA, Shared.Composed.SCHEMA)
				.put(ID, fresh())
				.put(NAME, name)
				.put(SIZE, "4x2")
				.put(COLOR, THEME)
				.put(TRANSPARENCY, Shared.Widgets.DEFAULTS_TRANSPARENCY)
				.put(PARTS, parts);
		} catch (JSONException e) {
			throw new IllegalStateException(name, e);
		}
	}

	/** Keeps one and draws it again where it is. The field it is refused for, or an empty text. */
	static String keep(Context c, JSONObject d) {
		String field = refused(d);
		if (!field.isEmpty()) return field;
		file(c).edit().putString(d.optString(ID), d.toString()).apply();
		sweep(c);
		Widgets.draw(c, WIDGET);
		return "";
	}

	static void remove(Context c, String id) {
		file(c).edit().remove(id).apply();
		sweep(c);
		Widgets.draw(c, WIDGET);
	}

	// ----- Their pictures -----

	private static File folder(Context c) {
		return new File(c.getFilesDir(), FILE);
	}

	/** The picture of a description, or an empty text. */
	static String picture(JSONObject d) {
		JSONArray parts = d.optJSONArray(PARTS);
		for (int i = 0; i < parts.length(); i++) {
			String file = parts.optJSONObject(i).optString(IMAGE_FILE);
			if (!file.isEmpty()) return file;
		}
		return "";
	}

	/** Erases the pictures no widget shows any more. */
	private static void sweep(Context c) {
		List<String> used = new ArrayList<String>();
		for (JSONObject d : all(c)) used.add(picture(d));
		File[] all = folder(c).listFiles();
		if (all != null) for (File f : all) if (!used.contains(f.getName())) f.delete();
	}

	/** A picture that was kept, or null when it came without its file, as from another device. */
	static Bitmap picture(Context c, String file) {
		return BitmapFactory.decodeFile(new File(folder(c), file).getPath());
	}

	/**
	 * Keeps a picture, no larger than a widget needs, and gives its name.
	 *
	 * @throws IOException When it is no picture that this phone reads.
	 */
	static String picture(Context c, InputStream in) throws IOException {
		ByteArrayOutputStream all = new ByteArrayOutputStream();
		byte[] some = new byte[8192];
		for (int n = in.read(some); n >= 0; n = in.read(some)) all.write(some, 0, n);
		byte[] read = all.toByteArray();
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeByteArray(read, 0, read.length, o);
		if (o.outWidth <= 0) throw new IOException("no picture");
		int side = Math.max(o.outWidth, o.outHeight),
			most = Shared.Composed.IMAGE_SIDE;
		o.inJustDecodeBounds = false;
		o.inSampleSize = Integer.highestOneBit(Math.max(1, side / most));
		Bitmap b = BitmapFactory.decodeByteArray(read, 0, read.length, o);
		float times = Math.min(1, most / (float) Math.max(b.getWidth(), b.getHeight()));
		b = Bitmap.createScaledBitmap(
			b,
			Math.max(1, Math.round(b.getWidth() * times)),
			Math.max(1, Math.round(b.getHeight() * times)),
			true
		);
		String name = fresh() + ".jpg";
		folder(c).mkdirs();
		FileOutputStream out = new FileOutputStream(new File(folder(c), name));
		try {
			b.compress(Bitmap.CompressFormat.JPEG, QUALITY, out);
		} finally {
			out.close();
		}
		return name;
	}

	// ----- What one shows now -----

	/** The accent of one, or 0 for that of the theme. */
	static int accent(JSONObject d) {
		int i = Arrays.asList(Shared.Composed.COLORS).indexOf(d.optString(COLOR));
		return i == 0 ? 0 : Shared.Composed.HUES[i - 1];
	}

	/** What the widget draws: the description, with the figures of today. */
	static JSONObject shows(Context c, String id, Figures f, boolean locked) throws JSONException {
		JSONObject d = of(c, id);
		if (d == null) return new JSONObject()
			.put(Figures.STATE, Figures.EMPTY)
			.put("told", all(c).isEmpty() ? "composed.none" : "composed.gone");
		d.put(Figures.LOCKED, locked);
		JSONArray parts = d.getJSONArray(PARTS);
		for (int i = 0; i < parts.length(); i++) {
			JSONObject part = parts.getJSONObject(i);
			if (!part.has(METRIC)) continue;
			JSONObject figure = f.of("number", new Choice("number").set(METRIC, part.getString(METRIC)));
			part.put(Figures.STATE, figure.getString(Figures.STATE));
			if (figure.has(VALUE)) part.put(VALUE, figure.getInt(VALUE));
		}
		List<Integer> left = new ArrayList<Integer>();
		String largest = Shared.Composed.SIZES[Shared.Composed.SIZES.length - 1];
		if (!shown(parts, largest, locked, left).isEmpty()) return d.put(Figures.STATE, Figures.READY);
		if (locked && left.size() < parts.length()) return d.put(Figures.STATE, Figures.LOCKED);
		return d.put(Figures.STATE, Figures.EMPTY).put("told", "composed.nothing");
	}
}

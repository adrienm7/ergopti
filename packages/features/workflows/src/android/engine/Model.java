package ergopti.workflows;

import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The check of a file of workflows against steps.json, and the placeholders of a text: the twin of model.lua and
 * workflow_model.js, which replay the same validation_vectors.json. Keys and fields are visited sorted, so that the
 * first refusal and its place are the same everywhere.
 */
public final class Model {

	/** Why a file is refused, and where: a JSON Pointer. */
	public static final class Refusal extends Exception {

		public final String reason, path;

		Refusal(String reason, String path) {
			super(reason + " " + path);
			this.reason = reason;
			this.path = path;
		}
	}

	private static final String MULTILINE = "\t\n\r";
	/** The words of steps.json this code reads. */
	static final String KIND = "kind",
		STEPS = "steps",
		TYPE = "type",
		OPEN = "{{",
		CLOSE = "}}";

	private final JSONObject catalogue, limits, timings;
	private final Pattern identifier, workflow, action, menuItem, png;

	/** @param timings What steps.json names beside its own limits: wait_max_ms. */
	public Model(JSONObject catalogue, JSONObject timings) throws JSONException {
		this.catalogue = catalogue;
		this.limits = catalogue.getJSONObject("limits");
		this.timings = timings;
		identifier = pattern(catalogue, "identifier");
		workflow = pattern(catalogue, "workflow_id");
		action = pattern(catalogue, "action");
		menuItem = pattern(catalogue, "menu_item");
		png = pattern(catalogue, "png_base64");
	}

	static Pattern pattern(JSONObject catalogue, String name) throws JSONException {
		return Pattern.compile(catalogue.getString(name + "_pattern"));
	}

	/** The fields of a step that hold steps, in the order of the document. */
	public static List<String> branches(JSONObject catalogue) throws JSONException {
		return strings(catalogue.getJSONArray("branches"));
	}

	/** What a check knows while it walks one workflow. */
	private static final class State {

		final Set<String> variables = new HashSet<String>();
		JSONObject images;
		String steps;
		int count, depth;
	}

	static List<String> sorted(JSONObject o) {
		List<String> all = new ArrayList<String>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) all.add(i.next());
		Collections.sort(all);
		return all;
	}

	private static List<String> strings(JSONArray a) throws JSONException {
		List<String> all = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) all.add(a.getString(i));
		return all;
	}

	private static String pointer(String path, String key) {
		return path + "/" + key.replace("~", "~0").replace("/", "~1");
	}

	private int bound(String name) throws JSONException {
		return limits.has(name) ? limits.getInt(name) : timings.getInt(name);
	}

	private static void keys(JSONObject o, Collection<String> allowed, String path) throws Refusal {
		for (String k : sorted(o)) if (!allowed.contains(k)) throw new Refusal("unknown_key", pointer(path, k));
	}

	private static JSONObject object(Object v, String path) throws Refusal {
		if (!(v instanceof JSONObject)) throw new Refusal("not_object", path);
		return (JSONObject) v;
	}

	private static String string(Object v, String path) throws Refusal {
		if (!(v instanceof String)) throw new Refusal("bad_type", path);
		return (String) v;
	}

	private static String matching(Object v, Pattern p, String refusal, String path) throws Refusal {
		String s = string(v, path);
		if (!p.matcher(s).matches()) throw new Refusal(refusal, path);
		return s;
	}

	private static void text(Object v, boolean empty, boolean multiline, int most, String path) throws Refusal {
		String s = string(v, path);
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (!Character.isSurrogate(c)) continue;
			if (
				!Character.isHighSurrogate(c) || i + 1 == s.length() || !Character.isLowSurrogate(s.charAt(i + 1))
			) throw new Refusal("bad_text", path);
			i++;
		}
		if (s.getBytes(StandardCharsets.UTF_8).length > most) throw new Refusal("too_long", path);
		if (s.isEmpty() && !empty) throw new Refusal("bad_text", path);
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c == '\u007f' || (c < ' ' && !(multiline && MULTILINE.indexOf(c) >= 0))) throw new Refusal("bad_text", path);
		}
	}

	private void fields(JSONObject o, JSONObject fields, String path, State state) throws Refusal, JSONException {
		for (String name : sorted(fields)) {
			JSONObject spec = fields.getJSONObject(name);
			String at = pointer(path, name);
			if (o.has(name)) value(o.get(name), spec, at, state);
			else if (spec.optBoolean("required")) throw new Refusal("missing_field", at);
		}
	}

	private void typed(Object v, JSONObject types, String path, State state) throws Refusal, JSONException {
		JSONObject o = object(v, path);
		String at = path + "/type";
		if (!o.has(TYPE)) throw new Refusal("missing_field", at);
		String type = string(o.get(TYPE), at);
		if (!types.has(type)) throw new Refusal("bad_enum", at);
		JSONObject declared = types.getJSONObject(type);
		JSONObject fields = declared.has("fields") ? declared.getJSONObject("fields") : declared;
		List<String> allowed = sorted(fields);
		allowed.add(TYPE);
		keys(o, allowed, path);
		fields(o, fields, path, state);
		if (!type.equals("matches")) return;
		if (o.getString("source").equals("variable") && !o.has("variable")) throw new Refusal(
			"variable_required",
			path + "/variable"
		);
		if (!o.getString("op").equals("empty") && !o.has("value")) throw new Refusal("value_required", path + "/value");
	}

	private void value(Object v, JSONObject spec, String path, State state) throws Refusal, JSONException {
		String type = spec.getString(TYPE);
		String most = spec.optString("max_limit");
		if (type.equals("text")) text(
			v,
			spec.optBoolean("allow_empty"),
			spec.optBoolean("multiline"),
			bound(most.isEmpty() ? "text_bytes" : most),
			path
		);
		else if (type.equals("shortcut")) {
			if (Combo.of(string(v, path), catalogue.getJSONObject("vocabulary")) == null) throw new Refusal(
				"bad_shortcut",
				path
			);
		} else if (type.equals("integer")) {
			double n = v instanceof Number ? ((Number) v).doubleValue() : Double.NaN;
			if (Double.isInfinite(n) || n != Math.floor(n)) throw new Refusal("bad_type", path);
			if (n < spec.getInt("min") || n > bound(most)) throw new Refusal("out_of_range", path);
		} else if (type.equals("enum")) {
			if (!strings(spec.getJSONArray("values")).contains(string(v, path))) throw new Refusal("bad_enum", path);
		} else if (type.equals("variable")) {
			state.variables.add(matching(v, identifier, "bad_identifier", path));
			if (state.variables.size() > bound("variables_max")) throw new Refusal("too_many_variables", path);
		} else if (type.equals("action")) matching(v, action, "bad_identifier", path);
		else if (type.equals("menu_item")) {
			if (matching(v, menuItem, "bad_menu_item", path).length() > bound("menu_item_ref_bytes")) throw new Refusal(
				"bad_menu_item",
				path
			);
		} else if (type.equals("image")) {
			if (!state.images.has(matching(v, identifier, "bad_identifier", path))) throw new Refusal("unknown_image", path);
		} else if (type.equals("target")) typed(v, catalogue.getJSONObject("targets"), path, state);
		else if (type.equals("condition")) typed(v, catalogue.getJSONObject("conditions"), path, state);
		else if (type.equals("steps")) steps(v, path, state.depth + 1, state);
		else throw new IllegalStateException("steps.json: field type " + type);
	}

	private void step(Object v, String path, int depth, State state) throws Refusal, JSONException {
		JSONObject o = object(v, path);
		if (depth > bound("depth_max")) throw new Refusal("too_deep", path);
		if (++state.count > bound("steps_max")) throw new Refusal("too_many_steps", state.steps);
		String at = path + "/kind";
		if (!o.has(KIND)) throw new Refusal("missing_field", at);
		String kind = string(o.get(KIND), at);
		if (!catalogue.getJSONObject("kinds").has(kind)) throw new Refusal("unknown_kind", at);
		JSONObject fields = catalogue.getJSONObject("kinds").getJSONObject(kind).getJSONObject("fields");
		List<String> allowed = sorted(fields);
		allowed.addAll(strings(catalogue.getJSONArray("common_step_keys")));
		keys(o, allowed, path);
		if (o.has("note")) text(o.get("note"), false, false, bound("name_bytes"), path + "/note");
		int outer = state.depth;
		state.depth = depth;
		fields(o, fields, path, state);
		state.depth = outer;
		// A switch takes a mode and a choice a value, never both.
		if (kind.equals("menu_command") && o.has("switch") && o.has("value")) throw new Refusal(
			"bad_menu_item",
			path + "/value"
		);
	}

	private void steps(Object v, String path, int depth, State state) throws Refusal, JSONException {
		if (!(v instanceof JSONArray)) throw new Refusal("bad_type", path);
		JSONArray all = (JSONArray) v;
		for (int i = 0; i < all.length(); i++) step(all.get(i), path + "/" + i, depth, state);
	}

	private void images(Object v, String path) throws Refusal, JSONException {
		JSONObject images = object(v, path);
		if (images.length() > bound("images_max")) throw new Refusal("too_many_images", path);
		for (String name : sorted(images)) {
			String at = pointer(path, name);
			if (!identifier.matcher(name).matches()) throw new Refusal("bad_identifier", at);
			String data = string(images.get(name), at);
			if (data.length() > bound("image_base64_bytes")) throw new Refusal("too_long", at);
			// Base64 goes by groups of four signs.
			if (
				data.length() % 4 != 0 ||
				!data.startsWith(catalogue.getString("png_base64_prefix")) ||
				!png.matcher(data).matches()
			) throw new Refusal("bad_image", at);
		}
	}

	private String workflow(Object v, String path) throws Refusal, JSONException {
		JSONObject o = object(v, path);
		keys(o, strings(catalogue.getJSONArray("workflow_keys")), path);
		for (String name : new String[] { "id", "name", "origin", STEPS })
			if (!o.has(name)) throw new Refusal("missing_field", path + "/" + name);
		String id = matching(o.get("id"), workflow, "bad_identifier", path + "/id");
		text(o.get("name"), false, false, bound("name_bytes"), path + "/name");
		if (
			!strings(catalogue.getJSONArray("origins")).contains(string(o.get("origin"), path + "/origin"))
		) throw new Refusal("bad_enum", path + "/origin");
		State state = new State();
		if (o.has("images")) images(o.get("images"), path + "/images");
		state.images = o.has("images") ? o.getJSONObject("images") : new JSONObject();
		state.steps = path + "/steps";
		steps(o.get(STEPS), state.steps, 1, state);
		return id;
	}

	/** The workflows some steps run, in the order of the document, by where they are named. */
	private void calls(JSONArray steps, String path, Map<String, String> out, List<String> order) throws JSONException {
		for (int i = 0; i < steps.length(); i++) {
			JSONObject s = steps.getJSONObject(i);
			String at = path + "/" + i;
			if (s.has("parameter") && s.getString("action").equals(catalogue.getString("workflow_action"))) {
				out.put(at + "/parameter", s.getString("parameter"));
				order.add(at + "/parameter");
			}
			for (String b : branches(catalogue)) if (s.has(b)) calls(s.getJSONArray(b), at + "/" + b, out, order);
		}
	}

	/** Refuses the first step that runs a workflow which comes back to its own. */
	private void loops(JSONArray all) throws Refusal, JSONException {
		Map<String, Collection<String>> runs = new TreeMap<String, Collection<String>>();
		Map<String, String> named = new TreeMap<String, String>();
		List<List<String>> orders = new ArrayList<List<String>>();
		for (int i = 0; i < all.length(); i++) {
			Map<String, String> own = new TreeMap<String, String>();
			List<String> order = new ArrayList<String>();
			calls(all.getJSONObject(i).getJSONArray(STEPS), "/workflows/" + i + "/steps", own, order);
			runs.put(all.getJSONObject(i).getString("id"), own.values());
			named.putAll(own);
			orders.add(order);
		}
		for (int i = 0; i < all.length(); i++) for (String at : orders.get(i)) {
			Set<String> seen = new TreeSet<String>();
			ArrayDeque<String> next = new ArrayDeque<String>(Collections.singleton(named.get(at)));
			while (!next.isEmpty()) {
				String id = next.pop();
				if (id.equals(all.getJSONObject(i).getString("id"))) throw new Refusal("workflow_loop", at);
				if (seen.add(id) && runs.containsKey(id)) next.addAll(runs.get(id));
			}
		}
	}

	/** Refuses a whole file at its first fault. */
	public void check(Object file) throws Refusal, JSONException {
		JSONObject o = object(file, "");
		keys(o, Arrays.asList("schema_version", "workflows"), "");
		Object version = o.opt("schema_version");
		if (
			!(version instanceof Number) || ((Number) version).doubleValue() != catalogue.getInt("schema_version")
		) throw new Refusal("schema_version", "/schema_version");
		if (!o.has("workflows")) throw new Refusal("missing_field", "/workflows");
		if (!(o.get("workflows") instanceof JSONArray)) throw new Refusal("bad_type", "/workflows");
		JSONArray all = o.getJSONArray("workflows");
		if (all.length() > bound("workflows_max")) throw new Refusal("too_many_workflows", "/workflows");
		Set<String> seen = new HashSet<String>();
		for (int i = 0; i < all.length(); i++) if (!seen.add(workflow(all.get(i), "/workflows/" + i))) throw new Refusal(
			"duplicate_id",
			"/workflows/" + i + "/id"
		);
		loops(all);
	}

	/** The text with its {{name}} replaced, or null when a name is unknown; what opens no name stays text. */
	static String expand(String text, Map<String, String> variables, Pattern identifier) {
		StringBuilder b = new StringBuilder();
		int from = 0;
		for (int open; (open = text.indexOf(OPEN, from)) >= 0; ) {
			int close = text.indexOf(CLOSE, open + OPEN.length());
			String name = close < 0 ? "" : text.substring(open + OPEN.length(), close);
			b.append(text, from, open);
			from = close + CLOSE.length();
			if (identifier.matcher(name).matches()) {
				if (!variables.containsKey(name)) return null;
				b.append(variables.get(name));
			} else {
				b.append(OPEN);
				from = open + OPEN.length();
			}
		}
		return b.append(text, from, text.length()).toString();
	}
}

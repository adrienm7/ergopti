package keyboard;

import android.content.SharedPreferences;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The workflows of the user: named lists of steps, run one after the other. They are kept as the computers write theirs
 * (steps.json gives the kinds of step and the limits), with the kinds a keyboard can do: a text, an action of the
 * keyboard, a wait, an application or a link. Here a step is the stored action it does, or « wait= » and a time.
 */
final class Workflows {

	static final String KEY = "workflows",
		WAIT = "wait";
	private static final String ID = "id",
		NAME = "name",
		STEPS = "steps",
		KIND = "kind",
		VERSION = "schema_version",
		OPEN = "open",
		RUN = "run_action",
		TYPE = "type_text",
		TARGET = "target_kind",
		VALUE = "value",
		DURATION = "duration_ms",
		ACTION = "action",
		PARAMETER = "parameter",
		URL = "url";

	static final class Workflow {

		final String id;
		String name;
		final List<String> steps = new ArrayList<String>();

		Workflow(String id, String name) {
			this.id = id;
			this.name = name;
		}
	}

	private Workflows() {}

	/** The wait a step asks for, in milliseconds, or -1 when it is not one. */
	static int wait(String step) {
		String start = WAIT + "=";
		if (!step.startsWith(start) || !step.substring(start.length()).matches("[0-9]{1,9}")) return -1;
		int ms = Integer.parseInt(step.substring(start.length()));
		return ms <= Shared.Workflows.WAIT_MAX_MS ? ms : -1;
	}

	/** Whether a workflow may have this step: everything a gesture may do, but another workflow. */
	static boolean takes(String step) {
		if (wait(step) >= 0) return true;
		return !step.equals(Gestes.NONE) && !Needs.id(step).equals(Needs.WORKFLOW) && Gestes.takes(step);
	}

	private static boolean fits(String s, int bytes) {
		return s.getBytes(StandardCharsets.UTF_8).length <= bytes;
	}

	private static JSONObject written(String step) throws JSONException {
		String id = Needs.id(step),
			given = Needs.given(step);
		JSONObject o = new JSONObject();
		if (wait(step) >= 0) return o.put(KIND, WAIT).put(DURATION, wait(step));
		if (id.equals(Bottom.TEXT)) return o.put(KIND, TYPE).put(Bottom.TEXT, given);
		if (id.equals(Needs.APP)) return o.put(KIND, OPEN).put(TARGET, Needs.APP).put(VALUE, given);
		if (id.equals(Needs.LINK)) return o.put(KIND, OPEN).put(TARGET, URL).put(VALUE, given);
		o.put(KIND, RUN).put(ACTION, id);
		return given == null ? o : o.put(PARAMETER, given);
	}

	private static String read(JSONObject o) throws JSONException {
		String kind = o.getString(KIND);
		if (kind.equals(WAIT)) return Needs.of(WAIT, String.valueOf(o.getInt(DURATION)));
		if (kind.equals(TYPE)) return Needs.of(Bottom.TEXT, o.getString(Bottom.TEXT));
		if (kind.equals(OPEN)) return Needs.of(
			o.getString(TARGET).equals(URL) ? Needs.LINK : o.getString(TARGET),
			o.getString(VALUE)
		);
		if (!kind.equals(RUN)) throw new JSONException("step " + kind);
		return o.has(PARAMETER) ? Needs.of(o.getString(ACTION), o.getString(PARAMETER)) : o.getString(ACTION);
	}

	private static List<Workflow> read(String stored) throws JSONException {
		List<Workflow> all = new ArrayList<Workflow>();
		if (stored.isEmpty()) return all;
		JSONArray l = new JSONObject(stored).getJSONArray(KEY);
		if (l.length() > Shared.Workflows.WORKFLOWS_MAX) throw new JSONException("too many workflows");
		for (int i = 0; i < l.length(); i++) {
			JSONObject o = l.getJSONObject(i);
			Workflow w = new Workflow(o.getString(ID), o.getString(NAME));
			JSONArray steps = o.getJSONArray(STEPS);
			if (steps.length() > Shared.Workflows.STEPS_MAX) throw new JSONException("too many steps");
			for (int k = 0; k < steps.length(); k++) {
				String step = read(steps.getJSONObject(k));
				if (!takes(step)) throw new JSONException("step " + step);
				w.steps.add(step);
			}
			all.add(w);
		}
		return all;
	}

	/** Whether a stored text is a list of workflows this version can run. */
	static boolean reads(String stored) {
		try {
			read(stored);
			return true;
		} catch (JSONException e) {
			return false;
		}
	}

	static List<Workflow> all(SharedPreferences p) {
		try {
			return read(p.getString(KEY, ""));
		} catch (JSONException e) {
			// Known has already put back a text nothing can read.
			throw new IllegalStateException(KEY, e);
		}
	}

	/** The workflow of this identity, or null when it is gone. */
	static Workflow get(SharedPreferences p, String id) {
		for (Workflow w : all(p)) if (w.id.equals(id)) return w;
		return null;
	}

	/** Whether one more may be made. */
	static boolean room(SharedPreferences p) {
		return all(p).size() < Shared.Workflows.WORKFLOWS_MAX;
	}

	/** A name as it may be kept: one that is too long or empty is refused. */
	static boolean named(String name) {
		return !name.trim().isEmpty() && fits(name.trim(), Shared.Workflows.NAME_BYTES);
	}

	/** Keeps one: in place of the one it was, or after the others. */
	static void keep(SharedPreferences p, Workflow w) {
		List<Workflow> all = all(p);
		int at = all.size();
		for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals(w.id)) at = i;
		if (at < all.size()) all.set(at, w);
		else all.add(w);
		write(p, all);
	}

	static void remove(SharedPreferences p, String id) {
		List<Workflow> left = new ArrayList<Workflow>();
		for (Workflow w : all(p)) if (!w.id.equals(id)) left.add(w);
		write(p, left);
	}

	private static void write(SharedPreferences p, List<Workflow> all) {
		try {
			JSONArray l = new JSONArray();
			for (Workflow w : all) {
				JSONArray steps = new JSONArray();
				for (String s : w.steps) steps.put(written(s));
				l.put(new JSONObject().put(ID, w.id).put(NAME, w.name).put(STEPS, steps));
			}
			String text = new JSONObject().put(VERSION, Shared.Workflows.SCHEMA_VERSION).put(KEY, l).toString();
			p.edit().putString(KEY, text).apply();
		} catch (JSONException e) {
			throw new IllegalStateException(KEY, e);
		}
	}
}

package ergopti.workflows;

import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.Map;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * One run of a checked workflow: next() says what to do, complete() takes what came of it. The twin of interpreter.lua and
 * approval.lua, which replay the same interpreter_vectors.json: no clock and no phone here.
 */
public final class Run {

	/** What next() may say beside the kind of a step: a question to the phone, then how the run ended. */
	public static final String OP = "op",
		PROBE = "probe",
		DONE = "done",
		FAILED = "failed",
		ABORTED = "aborted",
		REASON = "reason",
		PATH = "path",
		DEADLINE = "deadline_ms",
		STEP_FAILED = "step_failed";
	private static final String IF = "if",
		TARGET = "target";

	/** The steps being run, those around them below. */
	private static final class Frame {

		final JSONArray steps;
		final String prefix;
		int index, left;

		Frame(JSONArray steps, String prefix, int left) {
			this.steps = steps;
			this.prefix = prefix;
			this.left = left;
		}
	}

	private final JSONObject catalogue, timeouts;
	private final Pattern identifier;
	private final Map<String, String> variables;
	private final ArrayDeque<Frame> frames = new ArrayDeque<Frame>();
	private final boolean approved;
	private int executed;
	private JSONObject pending, outcome;
	private String at;

	/**
	 * @param timeouts The deadline of each name steps.json gives to one.
	 * @param approved The digest the user approved, or null.
	 * @param variables What the first steps may already read.
	 */
	public Run(
		JSONObject workflow,
		JSONObject catalogue,
		JSONObject timeouts,
		String approved,
		Map<String, String> variables
	) throws JSONException {
		this.catalogue = catalogue;
		identifier = Model.pattern(catalogue, "identifier");
		this.timeouts = timeouts;
		this.variables = new HashMap<String, String>(variables);
		this.approved =
			!workflow.getString("origin").equals("import") ||
			(approved != null && approved.equals(digest(workflow, catalogue)));
		frames.push(new Frame(workflow.getJSONArray(Model.STEPS), "", 0));
	}

	/** Whether a step of an imported workflow waits for the approval of the user. */
	private static boolean guarded(JSONObject step, JSONObject catalogue) throws JSONException {
		String kind = step.getString(Model.KIND);
		if (kind.equals("shell")) return true;
		if (!kind.equals("run_action")) return false;
		JSONArray actions = catalogue.getJSONArray("approved_actions");
		for (int i = 0; i < actions.length(); i++) if (actions.getString(i).equals(step.getString("action"))) return true;
		return false;
	}

	private static void commands(JSONArray steps, JSONObject catalogue, StringBuilder out) throws JSONException {
		for (int i = 0; i < steps.length(); i++) {
			JSONObject s = steps.getJSONObject(i);
			if (guarded(s, catalogue)) out
				.append('\0')
				.append(s.has("command") ? s.getString("command") : s.getString("action") + "\1" + s.optString("parameter"));
			for (String b : Model.branches(catalogue)) if (s.has(b)) commands(s.getJSONArray(b), catalogue, out);
		}
	}

	/** What an approval is bound to: the workflow and all it runs that needs one; null when nothing does. */
	public static String digest(JSONObject workflow, JSONObject catalogue) throws JSONException {
		StringBuilder b = new StringBuilder();
		commands(workflow.getJSONArray(Model.STEPS), catalogue, b);
		if (b.length() == 0) return null;
		try {
			byte[] all = (workflow.getString("id") + b).getBytes(StandardCharsets.UTF_8);
			return String.format("%064x", new BigInteger(1, MessageDigest.getInstance("SHA-256").digest(all)));
		} catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException(e);
		}
	}

	private JSONObject end(String op, String reason, String path, String kind) throws JSONException {
		pending = null;
		frames.clear();
		outcome = new JSONObject().put(OP, op).putOpt(REASON, reason).putOpt(PATH, path).putOpt(Model.KIND, kind);
		return outcome;
	}

	/** Replaces the variables in the texts that take them; false when one is unknown. */
	private boolean expand(JSONObject o, JSONObject fields) throws JSONException {
		for (String name : Model.sorted(fields)) {
			if (!o.has(name) || !fields.getJSONObject(name).optBoolean("placeholders")) continue;
			String text = Model.expand(o.getString(name), variables, identifier);
			if (text == null) return false;
			o.put(name, text);
		}
		JSONObject target = o.optJSONObject(TARGET);
		return (
			target == null || expand(target, catalogue.getJSONObject("targets").getJSONObject(target.getString(Model.TYPE)))
		);
	}

	private static JSONObject copy(JSONObject o) throws JSONException {
		return new JSONObject(o.toString());
	}

	/** Whether a text answers a comparison: literally, never a pattern. */
	public static boolean matches(String text, JSONObject condition) throws JSONException {
		String op = condition.getString("op"),
			value = condition.optString("value");
		if (op.equals("empty")) return text.isEmpty();
		if (op.equals("equals")) return text.equals(value);
		return op.equals("contains") ? text.contains(value) : text.startsWith(value);
	}

	private void branch(JSONObject step, boolean yes, String path) throws JSONException {
		String name = yes ? Fields.THEN : Fields.ELSE;
		if (step.has(name)) frames.push(new Frame(step.getJSONArray(name), path + "." + name + ".", 0));
	}

	/** What to do now, or how the run ended. */
	public JSONObject next() throws JSONException {
		if (outcome != null) return outcome;
		if (pending != null) throw new IllegalStateException("a step is still waiting");
		while (!frames.isEmpty()) {
			Frame f = frames.peek();
			if (f.index == f.steps.length()) {
				if (f.left == 0) frames.pop();
				else {
					f.left--;
					f.index = 0;
				}
				continue;
			}
			JSONObject step = f.steps.getJSONObject(f.index++),
				o = copy(step);
			String kind = step.getString(Model.KIND);
			at = f.prefix + f.index;
			JSONObject declared = catalogue.getJSONObject("kinds").getJSONObject(kind);
			if (++executed > catalogue.getJSONObject("limits").getInt("run_steps_max")) return end(
				FAILED,
				"too_many_steps",
				at,
				kind
			);
			if (kind.equals("repeat")) {
				JSONArray steps = step.getJSONArray(Model.STEPS);
				if (steps.length() > 0) frames.push(new Frame(steps, at + ".", step.getInt("count") - 1));
				continue;
			}
			if (!approved && guarded(step, catalogue)) return end(FAILED, "shell_not_approved", at, kind);
			JSONObject condition = o.optJSONObject("condition");
			boolean known =
				condition == null
					? expand(o, declared.getJSONObject("fields"))
					: expand(
							condition,
							catalogue
								.getJSONObject("conditions")
								.getJSONObject(condition.getString(Model.TYPE))
								.getJSONObject("fields")
						);
			if (!known) return end(FAILED, "unknown_variable", at, kind);
			if (kind.equals("set_variable")) {
				variables.put(o.getString("name"), o.getString("value"));
				continue;
			}
			if (condition != null && condition.optString("source").equals("variable")) {
				String value = variables.get(condition.getString("variable"));
				branch(step, matches(value == null ? "" : value, condition), at);
				continue;
			}
			long most = timeouts.getLong(declared.getString("timeout"));
			if (kind.equals("wait")) most += step.getLong("duration_ms");
			if (kind.equals("wait_for")) most += step.getLong("timeout_ms");
			if (kind.equals("shell")) o.put("environment", new JSONObject(variables));
			o.remove("note");
			o.put(OP, condition == null ? kind : PROBE).put(PATH, at);
			// The steps of the workflow it runs have their own deadlines.
			if (!o.optString("action").equals(catalogue.getString("workflow_action"))) o.put(DEADLINE, most);
			pending = step;
			return o;
		}
		return end(DONE, null, null, null);
	}

	/**
	 * What came of the step next() named.
	 *
	 * @param refused Why it failed, or null.
	 * @param value What it read; for a question, « true » for yes.
	 */
	public void complete(String refused, String value) throws JSONException {
		if (outcome != null) return;
		if (pending == null) throw new IllegalStateException("no step is waiting");
		JSONObject step = pending;
		pending = null;
		String kind = step.getString(Model.KIND);
		if (refused != null) end(FAILED, refused, at, kind);
		else if (kind.equals(IF)) branch(step, Boolean.parseBoolean(value), at);
		else if (step.has("into")) variables.put(step.getString("into"), value == null ? "" : value);
	}

	/** Stops the run at once. */
	public void abort() throws JSONException {
		if (outcome == null) end(
			ABORTED,
			ABORTED,
			pending == null ? null : at,
			pending == null ? null : pending.getString(Model.KIND)
		);
	}
}

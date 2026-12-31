package ergopti.workflows;

import java.util.ArrayDeque;
import java.util.Collections;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Runs one workflow at a time over the phone, with those its steps run. What a phone keyboard does ends as it is asked, so
 * only a wait lasts and no step can pass its deadline. Between two steps the hand is given back: the keys still answer, and
 * the user can stop a long repeat.
 */
public final class Runner implements Runnable {

	/** What the phone does for a step. */
	public interface Host {
		/** The stored workflow of this identity, or null. */
		JSONObject find(String id);

		/** Does what a step says: its keys, its text, its address, its action, its notice, its copy. False when it cannot. */
		boolean does(JSONObject step) throws JSONException;

		/** What was copied, or null when it cannot be read. */
		String copied();

		/** Whether this application is the one being written in. */
		boolean front(String app);

		void later(Runnable r, long ms);

		void forget(Runnable r);

		/** A run began or ended, for what shows it. */
		void running(String name);

		/** How it ended: the workflow that decided it, and the outcome of Run. */
		void ended(String name, JSONObject outcome);
	}

	/** One workflow of the chain: the one a step runs is above the one it waits in. */
	private static final class Level {

		final JSONObject workflow;
		final Run run;

		Level(JSONObject workflow, Run run) {
			this.workflow = workflow;
			this.run = run;
		}
	}

	private final Host host;
	private final JSONObject catalogue, timeouts;
	private final ArrayDeque<Level> chain = new ArrayDeque<Level>();
	/** The workflow that failed first, and how. */
	private String failedName;
	private JSONObject failed;
	private boolean waits;

	public Runner(Host host, JSONObject catalogue, JSONObject timeouts) {
		this.host = host;
		this.catalogue = catalogue;
		this.timeouts = timeouts;
	}

	public boolean running() {
		return !chain.isEmpty();
	}

	/** Starts a workflow; false while another one runs. */
	public boolean start(JSONObject workflow) throws JSONException {
		if (running()) return false;
		failed = null;
		waits = false;
		enter(workflow);
		host.running(workflow.getString("name"));
		host.later(this, 0);
		return true;
	}

	private void enter(JSONObject workflow) throws JSONException {
		chain.push(
			new Level(workflow, new Run(workflow, catalogue, timeouts, null, Collections.<String, String>emptyMap()))
		);
	}

	/** Stops everything at once. */
	public void abort() {
		if (!running()) return;
		host.forget(this);
		try {
			Level first = chain.getLast();
			first.run.abort();
			end(first.workflow, first.run.next());
		} catch (JSONException e) {
			throw new IllegalStateException(e);
		}
	}

	private void end(JSONObject workflow, JSONObject outcome) throws JSONException {
		chain.clear();
		host.running(null);
		host.ended(workflow.getString("name"), outcome);
	}

	/** One step. */
	@Override
	public void run() {
		if (!running()) return;
		try {
			step();
		} catch (JSONException e) {
			// The file was checked before it ran.
			throw new IllegalStateException(e);
		}
	}

	private void step() throws JSONException {
		Level l = chain.peek();
		if (waits) {
			waits = false;
			l.run.complete(null, null);
		}
		JSONObject step = l.run.next();
		String op = step.getString(Run.OP);
		if (op.equals(Run.DONE) || op.equals(Run.FAILED)) {
			chain.pop();
			boolean done = op.equals(Run.DONE);
			if (!done && failed == null) {
				failed = step;
				failedName = l.workflow.getString("name");
			}
			if (chain.isEmpty()) {
				if (failed == null) end(l.workflow, step);
				else end(new JSONObject().put("name", failedName), failed);
				return;
			}
			chain.peek().run.complete(done ? null : Run.STEP_FAILED, null);
		} else if (op.equals("wait")) {
			waits = true;
			host.later(this, step.getLong("duration_ms"));
			return;
		} else if (op.equals("clipboard_get")) {
			String copied = host.copied();
			l.run.complete(copied == null ? Run.STEP_FAILED : null, copied);
		} else if (op.equals(Run.PROBE)) probe(l.run, step.getJSONObject("condition"));
		else if (step.optString("action").equals(catalogue.getString("workflow_action"))) {
			String refused = nested(step.optString("parameter"));
			if (refused != null) l.run.complete(refused, null);
		} else l.run.complete(host.does(step) ? null : Run.STEP_FAILED, null);
		host.later(this, 0);
	}

	private void probe(Run run, JSONObject condition) throws JSONException {
		if (condition.getString(Model.TYPE).equals("app_front")) {
			// A name from an empty variable names no application.
			String app = condition.getString("app");
			run.complete(null, String.valueOf(!app.isEmpty() && host.front(app)));
			return;
		}
		if (!condition.getString(Model.TYPE).equals("matches")) {
			run.complete("screen_service_missing", null);
			return;
		}
		String copied = host.copied();
		if (copied == null) run.complete(Run.STEP_FAILED, null);
		else run.complete(null, String.valueOf(Run.matches(copied, condition)));
	}

	/** Runs the workflow a step names, or says why not. */
	private String nested(String id) throws JSONException {
		if (chain.size() >= catalogue.getJSONObject("limits").getInt("nesting_max")) return "workflow_loop";
		for (Level l : chain) if (l.workflow.getString("id").equals(id)) return "workflow_loop";
		JSONObject workflow = host.find(id);
		if (workflow == null) return Run.STEP_FAILED;
		enter(workflow);
		return null;
	}

	/**
	 * The first step a phone cannot do, so that nothing runs by halves.
	 *
	 * @param rules The catalogue, and « phone »: what phone.json says of the steps, the conditions and what is opened, a
	 *     reason or nothing.
	 * @param actions What this keyboard can run.
	 * @return Its place, « 3.then.2 », then the reason; null when a phone can do it all.
	 */
	public static String[] missing(
		JSONArray steps,
		String prefix,
		JSONObject rules,
		Set<String> actions
	) throws JSONException {
		for (int i = 0; i < steps.length(); i++) {
			JSONObject s = steps.getJSONObject(i);
			String at = prefix + (i + 1),
				reason = reason(s, rules, actions);
			if (!reason.isEmpty()) return new String[] { at, reason };
			for (String b : Model.branches(rules.getJSONObject("catalogue"))) {
				if (!s.has(b)) continue;
				String[] m = missing(s.getJSONArray(b), at + "." + (b.equals(Model.STEPS) ? "" : b + "."), rules, actions);
				if (m != null) return m;
			}
		}
		return null;
	}

	/** Why a phone cannot do this step, whatever it holds; empty when it can. */
	public static String reason(JSONObject step, JSONObject rules, Set<String> actions) throws JSONException {
		JSONObject phone = rules.getJSONObject("phone");
		String kind = step.getString(Model.KIND),
			reason = phone.getJSONObject("steps").optString(kind);
		if (!reason.isEmpty()) return reason;
		if (step.has("condition")) return phone
			.getJSONObject("conditions")
			.optString(step.getJSONObject("condition").getString(Model.TYPE));
		if (step.has("target_kind")) return phone.getJSONObject("opens").optString(step.getString("target_kind"));
		return kind.equals("run_action") && !actions.contains(step.getString("action")) ? "action" : "";
	}
}

package keyboard;

import ergopti.workflows.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Workflows: the cases of the check and of the run the computers answer, then what only the phone's runner does. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class WorkflowEngineTest {

	private static final String CASES = "features/workflows/tests/common/unit/";
	private JSONObject rules;

	@Before
	public void rules() throws Exception {
		rules = new JSONObject(Store.asset(RuntimeEnvironment.getApplication(), "workflows.json"));
	}

	private static JSONObject read(String property, String name) throws Exception {
		return new JSONObject(
			new String(Files.readAllBytes(Paths.get(System.getProperty(property), name)), StandardCharsets.UTF_8)
		);
	}

	private static List<JSONObject> all(JSONArray a) throws Exception {
		List<JSONObject> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(a.getJSONObject(i));
		Assert.assertFalse(l.isEmpty());
		return l;
	}

	/** The rules with the smaller bounds of one case. */
	private JSONObject bounded(JSONObject v) throws Exception {
		JSONObject c = new JSONObject(rules.getJSONObject("catalogue").toString()),
			limits = v.optJSONObject("limits");
		if (limits != null) for (Iterator<String> i = limits.keys(); i.hasNext(); ) {
			String k = i.next();
			c.getJSONObject("limits").put(k, limits.get(k));
		}
		return c;
	}

	@Test
	public void aFileIsRefusedWhereTheComputersRefuseIt() throws Exception {
		JSONObject cases = read("ergopti.packages", CASES + "validation_vectors.json");
		List<String> wrong = new ArrayList<>();
		for (JSONObject v : all(cases.getJSONArray("vectors"))) {
			JSONObject wanted = v.getJSONObject("expected");
			String said = "ok";
			try {
				new Model(bounded(v), cases.getJSONObject("timings")).check(v.get("doc"));
			} catch (Model.Refusal r) {
				said = r.reason + " " + r.path;
			}
			String expected = wanted.getBoolean("ok") ? "ok" : wanted.getString("reason") + " " + wanted.getString("path");
			if (!said.equals(expected)) wrong.add(v.getString("id") + ": " + expected + ", not " + said);
		}
		Assert.assertEquals("[]", wrong.toString());
		for (JSONObject d : all(cases.getJSONArray("digests")))
			Assert.assertEquals(
				d.getString("id"),
				d.isNull("digest") ? null : d.getString("digest"),
				Run.digest(d.getJSONObject("workflow"), rules.getJSONObject("catalogue"))
			);
	}

	@Test
	public void aCombinationOfKeysIsReadAsOnTheComputers() throws Exception {
		JSONObject words = rules.getJSONObject("catalogue").getJSONObject("vocabulary");
		int seen = 0;
		for (JSONObject v : all(
			read("ergopti.corpus", "action_parameters/send_input_vectors.json").getJSONArray("vectors")
		)) {
			if (!v.getString("kind").equals("shortcut")) continue;
			seen++;
			Combo c = Combo.of(v.getString("value"), words);
			Assert.assertEquals(
				v.getString("id"),
				v.isNull("canonical") ? null : v.getString("canonical"),
				c == null ? null : c.toString()
			);
		}
		Assert.assertTrue(seen >= 10);
	}

	private static void same(String at, JSONObject wanted, JSONObject had) throws Exception {
		for (Iterator<String> i = wanted.keys(); i.hasNext(); ) {
			String k = i.next();
			Assert.assertEquals(
				at + " " + k,
				wanted.isNull(k) ? "null" : String.valueOf(wanted.get(k)),
				String.valueOf(had.opt(k))
			);
		}
	}

	@Test
	public void aRunAsksForTheSameSteps() throws Exception {
		JSONObject cases = read("ergopti.packages", CASES + "interpreter_vectors.json");
		for (JSONObject v : all(cases.getJSONArray("vectors"))) {
			String id = v.getString("id");
			JSONObject workflow = v.getJSONObject("workflow"),
				given = v.optJSONObject("variables"),
				catalogue = bounded(v);
			Map<String, String> variables = new HashMap<>();
			if (given != null) for (Iterator<String> i = given.keys(); i.hasNext(); ) {
				String k = i.next();
				variables.put(k, given.getString(k));
			}
			String approved = v.optString("approved_digest", null);
			if ("@digest".equals(approved)) approved = Run.digest(workflow, catalogue);
			Run run = new Run(workflow, catalogue, cases.getJSONObject("timeouts"), approved, variables);
			JSONArray effects = v.getJSONArray("effects"),
				results = v.optJSONArray("results");
			int abort = v.optInt("abort_at", -1);
			JSONObject step = run.next();
			for (int i = 0; i < effects.length(); i++) {
				same(id + " " + i, effects.getJSONObject(i), step);
				if (i + 1 == abort) run.abort();
				else {
					JSONObject r = results == null ? null : results.optJSONObject(i);
					boolean ok = r == null || r.getBoolean("ok");
					run.complete(
						ok ? null : r.optString("reason", Run.STEP_FAILED),
						r == null || !r.has("value") ? null : r.getString("value")
					);
				}
				step = run.next();
			}
			same(id, v.getJSONObject("expected"), step);
		}
	}

	// ----- The runner of the phone -----

	/** A phone of words: what was asked, in order, and the time that passes only when told. */
	private static final class Phone implements Runner.Host {

		final Map<String, JSONObject> stored = new HashMap<>();
		final List<String> done = new ArrayList<>();
		String copied = "copied",
			front = "here",
			end;
		private Runnable next;
		long waited;

		public JSONObject find(String id) {
			return stored.get(id);
		}

		public boolean does(JSONObject step) throws JSONException {
			done.add(step.getString("kind") + " " + step.opt(step.has("text") ? "text" : "action"));
			return !"fails".equals(step.optString("action"));
		}

		public String copied() {
			return copied;
		}

		public boolean front(String app) {
			return app.equals(front);
		}

		public void later(Runnable r, long ms) {
			Assert.assertNull("one step at a time", next);
			next = r;
			waited += ms;
		}

		public void forget(Runnable r) {
			next = null;
		}

		public void running(String name) {
			done.add(name == null ? "-" : "+" + name);
		}

		public void ended(String name, JSONObject outcome) {
			end = name + " " + outcome.optString("op") + " " + outcome.optString("path") + " " + outcome.optString("reason");
		}

		void go(int steps) {
			for (int i = 0; i < steps && next != null; i++) {
				Runnable r = next;
				next = null;
				r.run();
			}
		}
	}

	private static JSONObject step(String kind, Object... fields) throws Exception {
		JSONObject o = new JSONObject().put("kind", kind);
		for (int i = 0; i < fields.length; i += 2) o.put((String) fields[i], fields[i + 1]);
		return o;
	}

	private static JSONObject workflow(String id, JSONObject... steps) throws Exception {
		return new JSONObject()
			.put("id", id)
			.put("name", id)
			.put("origin", "local")
			.put("steps", new JSONArray(Arrays.asList(steps)));
	}

	private Runner runner(Phone p) throws Exception {
		return new Runner(p, rules.getJSONObject("catalogue"), rules.getJSONObject("timings"));
	}

	@Test
	public void stepsRunOneByOneAndTheHandIsGivenBack() throws Exception {
		Phone p = new Phone();
		Runner r = runner(p);
		JSONObject here = new JSONObject().put("type", "app_front").put("app", "here"),
			copied = new JSONObject()
				.put("type", "matches")
				.put("source", "clipboard")
				.put("op", "contains")
				.put("value", "op");
		Assert.assertTrue(
			r.start(
				workflow(
					"a",
					step("clipboard_get", "into", "c"),
					step("wait", "duration_ms", 500),
					step("if", "condition", here, "then", new JSONArray().put(step("type_text", "text", "<{{c}}>"))),
					step("if", "condition", copied, "then", new JSONArray().put(step("run_action", "action", "undo")))
				)
			)
		);
		Assert.assertEquals("[+a]", p.done.toString());
		Assert.assertFalse("one at a time", r.start(workflow("b")));
		p.go(2);
		Assert.assertEquals(500, p.waited);
		Assert.assertEquals("[+a]", p.done.toString());
		p.go(100);
		Assert.assertEquals("[+a, type_text <copied>, run_action undo, -]", p.done.toString());
		Assert.assertEquals("a done  ", p.end);
		Assert.assertFalse(r.running());
	}

	@Test
	public void aStepMayRunAnotherWorkflow() throws Exception {
		Phone p = new Phone();
		Runner r = runner(p);
		JSONObject call = step("run_action", "action", "run_workflow", "parameter", "b");
		p.stored.put("b", workflow("b", step("notify", "text", "in")));
		r.start(workflow("a", call, step("notify", "text", "after")));
		p.go(100);
		Assert.assertEquals("[+a, notify in, notify after, -]", p.done.toString());
		// The one that failed is named, and the one that waited for it stops too.
		p.done.clear();
		p.stored.put("b", workflow("b", step("run_action", "action", "fails")));
		r.start(workflow("a", call, step("notify", "text", "after")));
		p.go(100);
		Assert.assertEquals("[+a, run_action fails, -]", p.done.toString());
		Assert.assertEquals("b failed 1 step_failed", p.end);
		// Changed since the check, they call each other.
		p.stored.put("b", workflow("b", step("run_action", "action", "run_workflow", "parameter", "a")));
		r.start(workflow("a", call));
		p.go(100);
		Assert.assertEquals("b failed 1 workflow_loop", p.end);
		p.stored.clear();
		r.start(workflow("a", call));
		p.go(100);
		Assert.assertEquals("a failed 1 step_failed", p.end);
	}

	@Test
	public void aRunStopsWhereItIs() throws Exception {
		Phone p = new Phone();
		Runner r = runner(p);
		r.abort();
		Assert.assertNull(p.end);
		r.start(workflow("a", step("repeat", "count", 1000, "steps", new JSONArray().put(step("notify", "text", "n")))));
		p.go(3);
		r.abort();
		p.go(100);
		Assert.assertEquals("[+a, notify n, notify n, notify n, -]", p.done.toString());
		Assert.assertEquals("a aborted  aborted", p.end);
		p.copied = null;
		r.start(workflow("a", step("clipboard_get", "into", "c")));
		p.go(100);
		Assert.assertEquals("a failed 1 step_failed", p.end);
	}

	@Test
	public void whatAPhoneCannotDoIsNamedBeforeItRuns() throws Exception {
		Set<String> actions = new HashSet<>(Arrays.asList("undo", "run_workflow"));
		JSONObject seen = new JSONObject().put("type", "visible");
		JSONArray[] steps = {
			new JSONArray().put(step("type_text", "text", "a")).put(step("run_action", "action", "undo")),
			new JSONArray().put(step("shell", "command", "ls")),
			new JSONArray().put(step("wait")).put(step("if", "condition", seen)),
			new JSONArray().put(step("open", "target_kind", "url")).put(step("open", "target_kind", "file")),
			new JSONArray().put(step("repeat", "steps", new JSONArray().put(step("run_action", "action", "log_out")))),
		};
		String[] wanted = { "null", "[1, shell]", "[2, screen]", "[2, file]", "[1.1, action]" };
		for (int i = 0; i < steps.length; i++) Assert.assertEquals(
			wanted[i],
			Arrays.toString(Runner.missing(steps[i], "", rules, actions))
		);
	}
}

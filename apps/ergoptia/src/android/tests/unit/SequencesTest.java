package keyboard;

import ergopti.shortcuts.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The shortcuts struck several times or in a row: the cases the computers answer, replayed by the engine of this app. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class SequencesTest {

	private static JSONObject vectors(String name) throws Exception {
		Path file = Paths.get(System.getProperty("ergopti.packages"), name);
		return new JSONObject(new String(Files.readAllBytes(file), StandardCharsets.UTF_8));
	}

	private static JSONObject sequences() throws Exception {
		return vectors("features/shortcuts/tests/common/unit/shortcuts/sequence_vectors.json");
	}

	/** The objects of a list, each of them read once at least. */
	private static List<JSONObject> all(JSONArray a) throws Exception {
		List<JSONObject> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(a.getJSONObject(i));
		Assert.assertFalse(l.isEmpty());
		return l;
	}

	private static List<String> strings(JSONArray a) throws Exception {
		List<String> l = new ArrayList<>();
		if (a != null) for (int i = 0; i < a.length(); i++) l.add(a.getString(i));
		return l;
	}

	private static List<Shortcut> bindings(JSONArray a) throws Exception {
		List<Shortcut> l = new ArrayList<>();
		for (JSONObject b : all(a)) {
			JSONObject s = b.optJSONObject("scope");
			l.add(
				new Shortcut(
					b.getString("trigger"),
					b.optString("action"),
					b.optBoolean("swallow"),
					s == null ? Shortcut.Scope.ALL : Shortcut.Scope.of(s.getString("mode"), strings(s.optJSONArray("apps")))
				)
			);
		}
		return l;
	}

	@Test
	public void grammar() throws Exception {
		JSONObject g = sequences().getJSONObject("grammar");
		for (JSONObject v : all(g.getJSONArray("valid"))) {
			String name = v.getString("trigger");
			Trigger t = Trigger.parse(name);
			Assert.assertNotNull(name, t);
			Assert.assertEquals(name, v.getString("kind"), t.kind.name().toLowerCase(Locale.ROOT));
			Assert.assertEquals(name, v.optInt("count"), t.count);
			Assert.assertEquals(name, strings(v.getJSONArray("steps")), t.steps);
			Assert.assertEquals(name, Trigger.name(t.kind, t.count, t.steps));
		}
		for (String name : strings(g.getJSONArray("invalid"))) Assert.assertNull(name, Trigger.parse(name));
		JSONObject leaders = g.getJSONObject("leaders");
		for (String l : strings(leaders.getJSONArray("valid"))) Assert.assertTrue(l, l.isEmpty() || Trigger.leads(l));
		for (String l : strings(leaders.getJSONArray("invalid"))) Assert.assertFalse(l, Trigger.leads(l));
	}

	@Test
	public void conflicts() throws Exception {
		for (JSONObject c : all(sequences().getJSONArray("checks"))) {
			String id = c.getString("id");
			JSONObject o = c.has("options") ? c.getJSONObject("options") : new JSONObject();
			List<Shortcut.Problem> problems = new ArrayList<>();
			List<String> kept = new ArrayList<>();
			Set<String> taken = new HashSet<>(strings(o.optJSONArray("slots")));
			for (Shortcut s : Shortcut.check(bindings(c.getJSONArray("bindings")), o.optString("leader"), taken, problems))
				kept.add(s.trigger);
			Assert.assertEquals(id, strings(c.getJSONArray("accepted")), kept);
			JSONArray told = new JSONArray();
			for (Shortcut.Problem p : problems) {
				JSONArray one = new JSONArray().put(p.trigger).put(p.why.name().toLowerCase(Locale.ROOT));
				told.put(p.other == null ? one : one.put(p.other));
			}
			JSONArray expected = new JSONArray();
			JSONArray all = c.getJSONArray("problems");
			// A warning, about the shortcuts of a computer: the settings here offer no key Android keeps.
			for (int i = 0; i < all.length(); i++) if (!all.getJSONArray(i).getString(1).equals("os_reserved")) expected.put(
				all.get(i)
			);
			Assert.assertEquals(id, expected.toString(), told.toString());
		}
	}

	private static Sequences engine(JSONObject defaults, JSONObject v) throws Exception {
		JSONObject o = new JSONObject(defaults.toString());
		JSONObject own = v.optJSONObject("options");
		if (own != null) for (Iterator<String> i = own.keys(); i.hasNext(); ) {
			String k = i.next();
			o.put(k, own.get(k));
		}
		return new Sequences(
			bindings(v.getJSONArray("bindings")),
			o.optString("leader"),
			new HashSet<>(strings(o.optJSONArray("slots"))),
			o.getInt("double_window_ms"),
			o.getInt("step_wait_ms"),
			o.getString("unknown").equals("report")
		);
	}

	/** A decision as the cases write it. */
	private static Map<String, String> told(Sequences.Decision d) {
		Map<String, String> m = new TreeMap<>();
		if (d == null) return m;
		if (d.consume) m.put("consume", "true");
		if (d.fire != null) m.put("fire", d.fire.action);
		if (d.replay != null) m.put("replay", d.replay);
		if (d.replays > 1) m.put("replay_times", String.valueOf(d.replays));
		if (d.waiting) m.put("waiting", "true");
		if (d.ended != null) m.put("cancelled", d.ended.name().toLowerCase(Locale.ROOT));
		if (d.unknown != null) m.put("unknown", new JSONArray(d.unknown).toString());
		return m;
	}

	private static Map<String, String> expected(JSONObject o) throws Exception {
		Map<String, String> m = new TreeMap<>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String k = i.next();
			m.put(k, o.get(k).toString());
		}
		return m;
	}

	@Test
	public void struck() throws Exception {
		JSONObject file = sequences();
		for (JSONObject v : all(file.getJSONArray("vectors"))) {
			String id = v.getString("id");
			Sequences s = engine(file.getJSONObject("defaults"), v);
			Assert.assertTrue(id, s.problems().isEmpty());
			if (v.has("first_steps")) {
				JSONArray first = new JSONArray();
				for (Sequences.First f : s.firsts())
					first.put(
						new JSONObject()
							.put("step", f.step)
							.put("taps", f.taps)
							.put("sequence", f.sequence)
							.put("swallow", f.swallow)
					);
				Assert.assertEquals(id, v.getJSONArray("first_steps").toString(), first.toString());
			}
			JSONArray events = v.getJSONArray("events");
			for (int i = 0; i < events.length(); i++) {
				JSONArray e = events.getJSONArray(i);
				String kind = e.getString(0);
				Sequences.Decision d;
				if (kind.equals("press")) {
					JSONObject c = e.optJSONObject(3);
					String app = c != null && c.has("app") ? c.getString("app") : null;
					d = s.press(e.getString(1), e.getLong(2), app, c != null && c.optBoolean("repeat"));
				} else if (kind.equals("tick")) d = s.tick(e.getLong(1));
				else if (kind.equals("interrupt")) d = s.interrupt();
				else {
					Assert.assertEquals(id, "cancel", kind);
					d = s.cancel();
				}
				Assert.assertEquals(id + ", event " + (i + 1), expected(e.getJSONObject(e.length() - 1)), told(d));
			}
			if (!v.has("hints")) continue;
			Assert.assertEquals(id, strings(v.getJSONArray("path")), s.path());
			List<Sequences.Hint> hints = s.hints(null);
			List<JSONObject> shown = all(v.getJSONArray("hints"));
			Assert.assertEquals(id, shown.size(), hints.size());
			for (int i = 0; i < hints.size(); i++) {
				Sequences.Hint h = hints.get(i);
				Assert.assertEquals(id, shown.get(i).getString("step"), h.step);
				Assert.assertEquals(id, shown.get(i).optString("action", null), h.runs == null ? null : h.runs.action);
				Assert.assertEquals(id, shown.get(i).optString("prefix", null), h.group);
			}
		}
	}

	@Test
	public void released() throws Exception {
		JSONObject file = vectors("features/shortcuts/tests/common/unit/shortcuts/release_chord_vectors.json");
		for (JSONObject v : all(file.getJSONArray("vectors"))) {
			List<List<String>> pairs = new ArrayList<>();
			JSONArray p = v.getJSONArray("pairs");
			for (int i = 0; i < p.length(); i++) pairs.add(strings(p.getJSONArray(i)));
			ReleaseChord chord = new ReleaseChord(pairs, file.getInt("press_max_ms"));
			JSONArray events = v.getJSONArray("events");
			for (int i = 0; i < events.length(); i++) {
				JSONArray e = events.getJSONArray(i);
				String kind = e.getString(1);
				if (kind.equals("spoil")) chord.spoil();
				else if (kind.equals("down")) chord.down(e.getString(2), e.getLong(0));
				else {
					Assert.assertEquals("up", kind);
					List<String> done = chord.up(e.getString(2), e.getLong(0));
					Assert.assertEquals(
						v.getString("id") + ", event " + (i + 1),
						e.length() > 3 ? strings(e.getJSONArray(3)) : null,
						done
					);
				}
			}
		}
	}

	@Test
	public void counted() throws Exception {
		for (JSONObject v : all(
			vectors("features/keyboard/tests/common/unit/keyboard/multi_tap_vectors.json").getJSONArray("vectors")
		)) {
			String id = v.getString("id");
			MultiTap m = new MultiTap(v.getInt("window_ms"), v.getInt("max_count"));
			JSONArray events = v.getJSONArray("events");
			for (int i = 0; i < events.length(); i++) {
				JSONArray e = events.getJSONArray(i);
				String at = id + ", event " + (i + 1),
					kind = e.getString(0);
				if (kind.equals("tap")) Assert.assertEquals(at, e.getInt(3), m.tap(e.getString(1), e.getLong(2)));
				else if (kind.equals("interrupt")) m.interrupt();
				else if (kind.equals("repeat")) m.repeated(e.getString(1));
				else if (kind.equals("released")) m.released(e.getLong(1));
				else {
					Assert.assertEquals("pending", kind);
					MultiTap.Pending p = m.pending(e.getLong(1));
					Assert.assertEquals(at, e.isNull(2), p == null);
					if (p == null) continue;
					Assert.assertEquals(at, e.getString(2), p.id);
					Assert.assertEquals(at, e.getInt(3), p.count);
					Assert.assertEquals(at, e.getLong(4), p.deadline);
				}
			}
		}
	}
}

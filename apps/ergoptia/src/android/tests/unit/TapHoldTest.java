package keyboard;

import ergopti.taphold.Binding;
import ergopti.taphold.Event;
import ergopti.taphold.HomeRow;
import ergopti.taphold.Host;
import ergopti.taphold.TapDance;
import ergopti.taphold.TapHold;
import ergopti.taphold.TapHoldData;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * A key tapped or held is decided on a phone as on the computers: the engine answers the shared vectors, and every random
 * sequence of tap-hold-cases.mjs, as the browser engine does.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class TapHoldTest {

	private static final int MOST_SHOWN = 5,
		VECTORS = 40;
	/** The keys of the double of fixture.js: what each writes, and the strokes of the other signs. */
	private static final String[] TEXTS = { "a a", "j j", "KeyA a", "KeyJ j", "KeyQ q", "Comma ,", "Period ." },
		PLANS = { "- Minus", "; Semicolon", ": Semicolon shift", "A a shift", "J j shift", "Q KeyQ shift" };

	/** A US keyboard, and a layer with three keys. */
	private static final class Us implements Host {

		private final Map<String, String> texts = new HashMap<>();
		private final Map<String, Step> plans = new HashMap<>();

		Us() {
			for (String s : TEXTS) texts.put(s.split(" ")[0], s.split(" ")[1]);
			texts.put("space", " ");
			for (String s : PLANS) {
				String[] f = s.split(" ");
				plans.put(f[0], new Step(f[1], Arrays.asList(f).subList(2, f.length)));
			}
			plans.put(" ", new Step("space", Collections.<String>emptyList()));
		}

		public String keyText(String key) {
			return texts.get(key);
		}

		public List<Step> planText(String text) {
			List<Step> l = new ArrayList<>();
			for (int i = 0; i < text.length(); i++) {
				Step s = plans.get(text.substring(i, i + 1));
				if (s == null) return null;
				l.add(s);
			}
			return l;
		}

		public String oneShotResult(String c) {
			for (String r : TapHoldData.ONE_SHOT_RESULTS) if (r.startsWith(c)) return r.substring(1);
			return null;
		}

		public boolean capsLocked() {
			return false;
		}

		public boolean layerMaps(String layer, String key) {
			return Arrays.asList("KeyA", "KeyJ", "alt_gr").contains(key);
		}
	}

	static Map<String, Binding> bindings(JSONObject o) throws Exception {
		Map<String, Binding> all = new HashMap<>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String id = i.next();
			JSONObject b = o.getJSONObject(id);
			all.put(
				id,
				new Binding(
					b.has("tap") ? b.getString("tap") : null,
					b.has("hold") ? b.getString("hold") : null,
					b.has("hold_layer") ? b.getString("hold_layer") : null,
					b.getInt("threshold_ms")
				)
			);
		}
		return all;
	}

	/** Every key struck, after the modifiers down then, in the order of the vectors. */
	private static String strokes(List<Event> events) {
		String[] order = { "ctrl", "shift", "alt", "alt_gr", "win" };
		Map<String, String> roles = new HashMap<>();
		for (String key : new String[] { "left_ctrl ctrl", "right_ctrl ctrl", "left_shift shift", "right_shift shift" })
			roles.put(key.split(" ")[0], key.split(" ")[1]);
		roles.put("left_alt", "alt");
		roles.put("alt_gr", "alt_gr");
		roles.put("win", "win");
		TreeSet<String> down = new TreeSet<>();
		List<String> struck = new ArrayList<>();
		for (Event e : events) {
			boolean pressed = e.type == Event.Type.DOWN;
			if (!pressed && e.type != Event.Type.UP) continue;
			String role = roles.get(e.what);
			if (role != null) {
				if (pressed) down.add(role);
				else down.remove(role);
			} else if (pressed) {
				StringBuilder b = new StringBuilder();
				for (String o : order) if (down.contains(o)) b.append(o).append('+');
				struck.add(b.append(e.what).toString());
			}
		}
		return new JSONArray(struck).toString();
	}

	private static String said(List<Event> events) {
		List<String> l = new ArrayList<>();
		for (Event e : events) l.add(e.toString());
		return new JSONArray(l).toString();
	}

	@Test
	public void theSharedVectorsAndTheBrowserAgree() throws Exception {
		List<String> wrong = new ArrayList<>();
		int vectors = 0;
		for (String line : Files.readAllLines(Paths.get("out", "tap-hold-cases.jsonl"))) {
			JSONObject c = new JSONObject(line);
			TapHold t = new TapHold(new Us(), bindings(c.getJSONObject("bindings")), c.getInt("lone"), c.getInt("timeout"));
			JSONArray events = c.getJSONArray("events"),
				answers = c.getJSONArray("answers");
			List<Event> all = new ArrayList<>();
			String differs = null;
			for (int i = 0; i < events.length() && differs == null; i++) {
				JSONArray e = events.getJSONArray(i);
				long at = e.getLong(2);
				long due = t.due();
				List<Event> now = t.tick(at);
				// Nothing may be decided by time alone before the moment the engine asked to be woken at.
				if (!now.isEmpty() && (due < 0 || due > at)) differs = "woken at " + due + ", not " + at;
				now.addAll(t.process(Event.Type.valueOf(e.getString(0).toUpperCase(Locale.ROOT)), e.getString(1), at));
				all.addAll(now);
				if (!said(now).equals(answers.getJSONArray(i).toString())) differs =
					"event " + i + " " + e + ": " + said(now) + ", not " + answers.getJSONArray(i);
			}
			if (differs == null && !said(t.releaseAll()).equals(answers.getJSONArray(events.length()).toString())) differs =
				"releaseAll";
			if (c.has("strokes")) {
				vectors++;
				if (!strokes(all).equals(c.getJSONArray("strokes").toString())) differs = strokes(all);
			}
			if (differs != null) wrong.add(c.getString("id") + " " + c.getJSONObject("bindings") + "\n  " + differs);
		}
		Assert.assertTrue("only " + vectors + " vectors", vectors >= VECTORS);
		Assert.assertEquals(
			wrong.size() + " differ: " + wrong.subList(0, Math.min(MOST_SHOWN, wrong.size())),
			0,
			wrong.size()
		);
	}

	/** A binding no key could keep is refused at once, not when the key is struck. */
	@Test
	public void aWrongBindingIsRefused() {
		Object[][] all = {
			{ "KeyA", new Binding("enter", null, null, 200) },
			{ "space", new Binding(null, "hyper", null, 200) },
			{ "space", new Binding(null, "shift", "nav", 200) },
			{ "space", new Binding(null, null, "games", 200) },
			{ "space", new Binding(null, "shift", null, 0) },
		};
		for (Object[] one : all)
			try {
				new TapHold(new Us(), Collections.singletonMap((String) one[0], (Binding) one[1]), 0, 0);
				Assert.fail(Arrays.toString(one));
			} catch (IllegalArgumentException e) {
				Assert.assertTrue(e.getMessage(), e.getMessage().contains((String) one[0]));
			}
	}

	// ----- The tap dances and the home row -----

	private static JSONArray cases(String file) throws Exception {
		return new JSONObject(new String(Files.readAllBytes(Paths.get("out", file)), "UTF-8")).getJSONArray("cases");
	}

	private static java.util.Set<Integer> numbers(JSONArray a) throws Exception {
		java.util.Set<Integer> all = new java.util.HashSet<>();
		for (int i = 0; a != null && i < a.length(); i++) all.add(a.getInt(i));
		return all;
	}

	/** Every step of every case, as the computers answer it. */
	@Test
	public void theTapDancesAnswerTheirVectors() throws Exception {
		JSONArray all = cases("tap-dance.json");
		Assert.assertTrue(all.length() > 25);
		for (int i = 0; i < all.length(); i++) {
			JSONObject c = all.getJSONObject(i),
				d = c.getJSONObject("dance");
			TapDance.Shape shape = new TapDance.Shape();
			shape.taps = numbers(d.getJSONArray("taps"));
			shape.holds = new HashMap<>();
			java.util.Set<Integer> same = numbers(d.optJSONArray("same_hold"));
			for (int n : numbers(d.getJSONArray("holds"))) shape.holds.put(n, n == 1 || same.contains(n) ? "1" : "" + n);
			shape.early = numbers(d.optJSONArray("early"));
			shape.termMs = d.getInt("term_ms");
			shape.most = d.optInt("max_count", TapHoldData.MOST_TAPS);
			shape.loneTapMs = d.optInt("lone_tap_ms");
			shape.tapMinMs = d.optInt("tap_min_ms");
			shape.holdsUnder = d.getString("interrupt").equals("hold");
			shape.atOnce = d.optBoolean("at_once");
			TapDance t = new TapDance(shape);
			Assert.assertEquals(c.getString("id"), c.getBoolean("is_dance"), t.dances());
			JSONArray steps = c.getJSONArray("steps");
			for (int s = 0; s < steps.length(); s++) {
				JSONArray step = steps.getJSONArray(s);
				String op = step.getString(0),
					where = c.getString("id") + " " + s + " " + step;
				long at = Math.round(Math.ceil(step.getDouble(1)));
				List<TapDance.Decision> out = op.equals("down")
					? t.down(at)
					: op.equals("up")
						? t.up(at)
						: op.equals("tick")
							? t.tick(at)
							: op.equals("cancel")
								? t.cancel()
								: t.other();
				List<String> said = new ArrayList<>();
				for (TapDance.Decision x : out) said.add(x.kind.name().toLowerCase(Locale.ROOT) + ":" + x.count);
				Assert.assertEquals(where, step.getString(2), String.join(" ", said));
				JSONObject more = step.optJSONObject(3);
				if (more != null && more.has("deadline")) Assert.assertEquals(
					where,
					more.get("deadline").equals("none") ? -1 : more.getLong("deadline"),
					t.deadline()
				);
			}
		}
	}

	private static final class Row implements HomeRow.Host {

		final List<String> out = new ArrayList<>();
		boolean layer, held;
		String why;

		public void key(String key, boolean down) {
			out.add((down ? "" : "-") + key);
		}

		public void modifier(String modifier, boolean down, boolean unused) {
			out.add((down ? "+" : "-") + modifier + (unused ? "?" : ""));
		}

		public boolean layerActive() {
			return layer;
		}

		public boolean modifierHeld() {
			return held;
		}

		public void trace(String reason) {
			if (why == null) why = reason;
		}
	}

	private static java.util.Set<String> texts(JSONArray a) throws Exception {
		java.util.Set<String> all = new java.util.HashSet<>();
		for (int i = 0; i < a.length(); i++) all.add(a.getString(i));
		return all;
	}

	private static Map<String, String> pairs(JSONObject o) throws Exception {
		Map<String, String> all = new HashMap<>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String key = i.next();
			all.put(key, o.getString(key));
		}
		return all;
	}

	@Test
	public void theHomeRowAnswersItsVectors() throws Exception {
		JSONObject usual = new JSONObject(
			new String(Files.readAllBytes(Paths.get("out", "home-row.json")), "UTF-8")
		).getJSONObject("settings");
		JSONArray all = cases("home-row.json");
		Assert.assertTrue(all.length() >= 60);
		for (int i = 0; i < all.length(); i++) {
			JSONObject c = all.getJSONObject(i),
				o = new JSONObject(usual.toString()),
				own = c.optJSONObject("settings");
			if (own != null) for (Iterator<String> k = own.keys(); k.hasNext(); ) {
				String key = k.next();
				o.put(key, own.get(key));
			}
			HomeRow.Settings s = new HomeRow.Settings();
			s.keys = pairs(o.getJSONObject("keys"));
			s.hands = pairs(o.getJSONObject("hands"));
			s.flow = texts(o.getJSONArray("flow"));
			s.modifiers = texts(o.getJSONArray("modifiers"));
			s.oneShot = texts(o.getJSONArray("one_shot"));
			s.escape = o.getString("escape");
			s.tapHold = o.getBoolean("tap_hold");
			s.oppositeHand = o.getBoolean("opposite_hand");
			s.holdMs = o.getInt("hold_ms");
			s.priorIdleMs = o.getInt("prior_idle_ms");
			s.quickTapMs = o.getInt("quick_tap_ms");
			s.loneTapMs = o.getInt("lone_tap_ms");
			Row host = new Row();
			HomeRow row = new HomeRow(s, host);
			JSONArray steps = c.getJSONArray("steps");
			for (int n = 0; n < steps.length(); n++) {
				JSONArray step = steps.getJSONArray(n);
				String[] op = step.getString(0).split(" ");
				String where = c.getString("id") + " " + n + " " + step;
				long at = step.getLong(1);
				host.out.clear();
				host.why = null;
				Boolean untouched = null;
				if (Arrays.asList("down", "up", "repeat").contains(op[0])) {
					untouched = !row.event(Event.Type.valueOf(op[0].toUpperCase(Locale.ROOT)), op[1], at);
					if (untouched) host.out.add((op[0].equals("up") ? "-" : op[0].equals("repeat") ? "=" : "") + op[1]);
				} else if (op[0].equals("tick")) row.tick(at);
				else if (op[0].equals("pointer")) row.pointer();
				else if (op[0].equals("release_all")) row.releaseAll(at);
				else if (op[0].equals("type_waiting")) row.typeWaiting(at);
				else if (op[0].equals("reconcile")) row.reconcile(at);
				else if (op[0].equals("layer")) host.layer = op[1].equals("on");
				else if (op[0].equals("modifier")) host.held = op[1].equals("on");
				else Assert.fail(where);
				Assert.assertEquals(where, step.getString(2), String.join(" ", host.out));
				JSONObject more = step.optJSONObject(3);
				if (more == null) continue;
				if (more.has("deadline")) Assert.assertEquals(
					where,
					more.get("deadline").equals("none") ? -1 : more.getLong("deadline"),
					row.deadline()
				);
				if (more.has("why")) Assert.assertEquals(where, more.getString("why"), host.why);
				if (more.has("armed")) Assert.assertEquals(where, more.getString("armed"), row.armed());
				if (more.has("untouched")) Assert.assertEquals(where, more.getBoolean("untouched"), untouched);
			}
		}
	}
}

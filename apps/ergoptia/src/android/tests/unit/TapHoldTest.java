package keyboard;

import ergopti.taphold.Binding;
import ergopti.taphold.Event;
import ergopti.taphold.Host;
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
}

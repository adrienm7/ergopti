package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Map;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The .keylayout files that every reader of the repository gives the same form, or refuses. */
public class KeylayoutTest extends Bench {

	private static JSONObject form(MacLayout l) throws JSONException {
		JSONArray selects = new JSONArray(),
			sets = new JSONArray(),
			actions = new JSONArray(),
			ends = new JSONArray();
		for (MacLayout.Select s : l.selects) {
			JSONArray held = new JSONArray();
			for (MacLayout.Held h : s.modifiers)
				held.put(
					new JSONObject().put("required", new JSONArray(h.required)).put("optional", new JSONArray(h.optional))
				);
			selects.put(new JSONObject().put("index", s.index).put("modifiers", held));
		}
		for (Map.Entry<String, Map<Long, MacLayout.KeyMap>> s : l.sets.entrySet()) {
			JSONArray maps = new JSONArray();
			for (Map.Entry<Long, MacLayout.KeyMap> m : s.getValue().entrySet()) {
				JSONArray keys = new JSONArray();
				for (Map.Entry<Long, MacLayout.Key> k : m.getValue().keys.entrySet())
					keys.put(
						// Null leaves its name out, as the shared form does.
						new JSONObject()
							.put("code", k.getKey())
							.put("output", k.getValue().output)
							.put("action", k.getValue().action)
					);
				JSONObject map = new JSONObject().put("index", m.getKey()).put("keys", keys);
				if (m.getValue().baseSet != null) map.put(
					"base",
					new JSONObject().put("set", m.getValue().baseSet).put("index", m.getValue().baseIndex)
				);
				maps.put(map);
			}
			sets.put(new JSONObject().put("id", s.getKey()).put("key_maps", maps));
		}
		for (Map.Entry<String, Map<String, MacLayout.When>> a : l.actions.entrySet()) {
			JSONArray whens = new JSONArray();
			for (Map.Entry<String, MacLayout.When> w : a.getValue().entrySet())
				whens.put(
					new JSONObject().put("state", w.getKey()).put("output", w.getValue().output).put("next", w.getValue().next)
				);
			actions.put(new JSONObject().put("id", a.getKey()).put("whens", whens));
		}
		for (Map.Entry<String, String> t : l.terminators.entrySet())
			ends.put(new JSONObject().put("state", t.getKey()).put("output", t.getValue()));
		return new JSONObject()
			.put("schema", 1)
			.put("name", l.name)
			.put("map_set", l.mapSet)
			.put("default_index", l.defaultIndex)
			.put("selects", selects)
			.put("key_map_sets", sets)
			.put("actions", actions)
			.put("terminators", ends);
	}

	/** The same text for the same content: an object has no order, a list has one. */
	private static String text(Object o) throws JSONException {
		StringBuilder b = new StringBuilder();
		if (o instanceof JSONObject) {
			TreeSet<String> names = new TreeSet<>();
			for (java.util.Iterator<String> i = ((JSONObject) o).keys(); i.hasNext(); ) names.add(i.next());
			for (String n : names)
				b.append(n)
					.append(':')
					.append(text(((JSONObject) o).get(n)))
					.append(' ');
			return "{" + b + "}";
		}
		if (o instanceof JSONArray) {
			for (int i = 0; i < ((JSONArray) o).length(); i++) b.append(text(((JSONArray) o).get(i))).append(' ');
			return "[" + b + "]";
		}
		return o instanceof String ? JSONObject.quote((String) o) : o.toString();
	}

	@Test
	public void everySharedFile() throws Exception {
		JSONArray all = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.corpus"), "keylayout", "edge_cases.json")),
				"UTF-8"
			)
		).getJSONArray("vectors");
		int refused = 0,
			read = 0;
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			String name = v.getString("name"),
				file = v.getString("keylayout");
			if (!v.optBoolean("error")) {
				Assert.assertEquals(name, text(v.getJSONObject("canonical")), text(form(MacLayout.read(file))));
				read++;
				continue;
			}
			try {
				Keylayout.read(file.getBytes("UTF-8"));
				Assert.fail(name);
			} catch (java.io.IOException e) {
				Assert.assertNotNull(name, e.getMessage());
				refused++;
			}
		}
		Assert.assertTrue("files read: " + read + ", refused: " + refused, read >= 3 && refused >= 9);
	}

	/** The one with every feature: a key of each kind reaches the layout of the app. */
	@Test
	public void theirKeys() throws Exception {
		JSONObject v = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.corpus"), "keylayout", "edge_cases.json")),
				"UTF-8"
			)
		)
			.getJSONArray("vectors")
			.getJSONObject(0);
		Layout l = Layout.parse("x", Keylayout.read(v.getString("keylayout").getBytes("UTF-8")).toString());
		Assert.assertEquals("the map of what is held empties the first one", null, l.at("KeyA", 0));
		Assert.assertEquals("borrowed", "a", l.at("KeyA", 1));
		Assert.assertEquals("\u0001acute", l.at("KeyS", 1));
		Assert.assertEquals("\"<>&'", l.at("KeyF", 1));
		Assert.assertEquals("A", l.at("KeyA", 2));
		Assert.assertEquals("´", l.dead.get("acute").get(" "));
		Assert.assertEquals("é", l.dead.get("acute").get("\u0001acute"));
	}

	private static void refused(String why, String file) throws Exception {
		try {
			Keylayout.read(file.getBytes("UTF-8"));
			Assert.fail(why);
		} catch (java.io.IOException e) {
			Assert.assertNotNull(why, e.getMessage());
		}
	}

	/** What the shared files do not hold: the numbers, the characters by number and the comments of the shared reader. */
	@Test
	public void numbersAndCharacters() throws Exception {
		String file = RulesTest.mac("", "<keyMapSet id='s0'><keyMap index='9'>%s</keyMap></keyMapSet>");
		String[][] same = {
			{ "<key code=' +0x0 ' output='a'/>", "a" },
			{ "<key code='0' output='&#x1F600;&#233;&nbsp;&lt;'/>", "😀é&nbsp;<" },
			{ "<!-- <key code='0' output='no'/> --><key code='0' output='b'/>", "b" },
			{ "<key code='0' output='c'/><!-- never closed", "c" },
			{ "<key\ncode='0'\toutput = 'd' />", "d" },
			{ "<key code='0' output='e'></key><key code='0' output='f'/><unknown code=1>", "e" },
		};
		for (String[] s : same)
			Assert.assertEquals(s[0], s[1], RulesTest.rows(file.replace("%s", s[0])).getJSONArray("KeyA").getString(0));
		for (String key : new String[] {
			"<key output='a'/>",
			"<key code='' output='a'/>",
			"<key code='99999999999999999999' output='a'/>",
			"<key code='0' output='&#xD800;'/>",
			"<key code='0' output='&#x110000;'/>",
			"<key code='0' output='&#99999999999;'/>",
			"<key code='0' output='a/>",
			"<key code='0' output='a'",
		})
			refused(key, file.replace("%s", key));
		refused("a set without a name", file.replace("%s", "").replace("<keyMapSet id='s0'>", "<keyMapSet>"));
		refused("an action without a name", file.replace("%s", "</keyMap></keyMapSet><action>"));
		refused("a map without a number", file.replace("index='9'", ""));
		refused("no modifiers", file.replace("modifiers='m'", "modifiers='n'"));
	}

	/** A key marked as unused with a control character writes nothing: it is no dead key either. */
	@Test
	public void unusedKeys() throws Exception {
		String keys = "<key code='0' output='&#x0010;'/><key code='1' output='&#x1;acute'/><key code='2' output='a'/>";
		JSONObject rows = RulesTest.rows(
			RulesTest.mac("", "<keyMapSet id='s0'><keyMap index='9'>" + keys + "</keyMap></keyMapSet>")
		);
		Assert.assertFalse(rows.has("KeyA") || rows.has("KeyS"));
		Assert.assertTrue(rows.has("KeyD"));
	}
}

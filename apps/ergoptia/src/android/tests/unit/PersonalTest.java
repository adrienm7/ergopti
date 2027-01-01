package keyboard;

import android.app.Application;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** The layouts made from another one, by the cases both phones replay (personal_layouts_vectors.json). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class PersonalTest {

	private static final String ERGOPTI = "Ergopti";

	private static Application app() {
		return RuntimeEnvironment.getApplication();
	}

	private static SharedPreferences p() {
		return Store.prefs(app());
	}

	private static JSONArray cases(String list, int least) throws Exception {
		JSONArray r = ExtrasTest.shared("personal_layouts_vectors.json", list);
		Assert.assertTrue(list, r.length() >= least);
		return r;
	}

	private static List<String> texts(JSONArray a) throws Exception {
		List<String> r = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) r.add(a.getString(i));
		return r;
	}

	private static List<String> names(JSONObject o) {
		List<String> r = new ArrayList<String>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) r.add(i.next());
		return r;
	}

	private static Layout layout(JSONObject rows) throws Exception {
		return Layout.parse(
			"a",
			new JSONObject().put("name", "A").put("rows", rows).put("dead", new JSONObject()).toString()
		);
	}

	@Test
	public void calledAfterItsOriginal() throws Exception {
		JSONArray all = cases("names", 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(x.getString("gives"), Personal.name(x.getString("name"), texts(x.getJSONArray("taken"))));
		}
	}

	@Test
	public void theKeysThatChanged() throws Exception {
		JSONArray all = cases("changed", 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(
				new TreeSet<String>(texts(x.getJSONArray("keys"))),
				Personal.changed(layout(x.getJSONObject("now")), layout(x.getJSONObject("original")))
			);
		}
	}

	private static String line(OwnKeyboards.One k) {
		return k.layout;
	}

	private static void before(JSONObject x) throws Exception {
		SharedPreferences.Editor e = p().edit().clear();
		e.putString("layout", x.getString("layout")).putString("last", String.join(",", texts(x.getJSONArray("recent"))));
		for (String app : names(x.getJSONObject("apps")))
			e.putString(PerApp.key(app, PerApp.LAYOUT), x.getJSONObject("apps").getString(app));
		for (String id : names(x.getJSONObject("own")))
			e.putString(Personal.KEYS + id, x.getJSONObject("own").getString(id));
		for (String id : names(x.getJSONObject("held"))) e.putString(Held.KEYS + id, x.getJSONObject("held").getString(id));
		List<String> layouts = texts(x.getJSONArray("keyboards"));
		if (!layouts.isEmpty()) {
			OwnKeyboards all = OwnKeyboards.first(layouts.get(0), Arrays.asList("fr"));
			for (String id : layouts.subList(1, layouts.size())) all.add(id, Arrays.asList("fr"));
			e.putString(InUse.LIST, all.text());
		}
		e.commit();
	}

	/** Nothing of what the versions before changed is lost, wherever the layout was used. */
	@Test
	public void theChangesOfBeforeBecomeLayouts() throws Exception {
		JSONArray all = cases("moved", 7);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i),
				then = x.getJSONObject("then");
			String why = x.getString("why");
			for (String id : OwnLayouts.names(app()).values()) OwnLayouts.file(app(), id).delete();
			before(x);
			Personal.move(app());
			// Another start changes nothing more.
			Personal.move(app());
			List<String> made = new ArrayList<String>();
			for (String id : OwnLayouts.names(app()).values()) {
				String from = Personal.from(app(), id);
				made.add(id + " " + from);
				Layout l = Store.layout(app(), id),
					original = Store.layout(app(), from);
				Assert.assertEquals(why, original.name + " (personnalisée)", l.name);
				JSONObject keys = x.getJSONObject("keys").optJSONObject(id);
				Assert.assertEquals(
					why,
					new TreeSet<String>(keys == null ? new ArrayList<String>() : names(keys)),
					Personal.changed(l, original)
				);
				if (keys != null) for (String code : names(keys))
					for (int level = 0; level < 4; level++) Assert.assertEquals(
						why,
						keys.getJSONArray(code).isNull(level) ? null : keys.getJSONArray(code).getString(level),
						l.rows.get(code)[level]
					);
				Assert.assertFalse(why, p().contains(Personal.KEYS + from));
			}
			Collections.sort(made);
			Assert.assertEquals(why, texts(x.getJSONArray("made")), made);
			Assert.assertEquals(why, then.getString("layout"), p().getString("layout", ""));
			Assert.assertEquals(why, texts(then.getJSONArray("recent")), Store.recent(app()));
			List<String> keyboards = new ArrayList<String>();
			if (InUse.listed(p())) for (OwnKeyboards.One k : InUse.all(app()).all) keyboards.add(line(k));
			Assert.assertEquals(why, texts(then.getJSONArray("keyboards")), keyboards);
			for (String app : names(then.getJSONObject("apps")))
				Assert.assertEquals(
					why,
					then.getJSONObject("apps").getString(app),
					p().getString(PerApp.key(app, PerApp.LAYOUT), "")
				);
			List<String> held = new ArrayList<String>();
			for (Map.Entry<String, ?> e : p().getAll().entrySet())
				if (e.getKey().startsWith(Held.KEYS)) {
					String id = e.getKey().substring(Held.KEYS.length());
					held.add(id);
					Assert.assertEquals(
						why,
						then.getJSONObject("held").getJSONObject(id).toString(),
						new JSONObject((String) e.getValue()).toString()
					);
				}
			Assert.assertEquals(why, new TreeSet<String>(names(then.getJSONObject("held"))), new TreeSet<String>(held));
		}
	}

	@Test
	public void aRemovedOneGivesBackItsOriginal() throws Exception {
		JSONArray all = cases("back", 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(
				x.toString(),
				x.getString("gives"),
				Personal.back(x.isNull("from") ? null : x.getString("from"), texts(x.getJSONArray("there")))
			);
		}
	}

	/** A key changed for the first time leaves the original as it is, and the next change makes no other layout. */
	@Test
	public void theFirstChangeMakesOne() throws Exception {
		String mine = Personal.ofUse(app());
		Assert.assertEquals(mine, p().getString("layout", ""));
		Assert.assertEquals(ERGOPTI + " (personnalisée)", Store.name(app(), mine));
		Assert.assertEquals(mine, Personal.ofUse(app()));
		Layout first = Store.layout(app(), Shared.Defaults.LAYOUT);
		String was = first.at("KeyJ", 0);
		Personal.change(app(), mine, "KeyJ", new JSONArray("[\"ß\",null,null,null]"));
		Assert.assertEquals("ß", Store.layout(app(), mine).at("KeyJ", 0));
		Assert.assertEquals(was, Store.layout(app(), Shared.Defaults.LAYOUT).at("KeyJ", 0));
		Assert.assertEquals(Collections.singleton("KeyJ"), Personal.changed(Store.layout(app(), mine), first));
		Personal.change(app(), mine, "KeyJ", null);
		Assert.assertTrue(Personal.changed(Store.layout(app(), mine), first).isEmpty());
		Personal.change(app(), mine, "KeyJ", new JSONArray("[\"ß\",null,null,null]"));
		Personal.reset(app(), mine);
		Assert.assertTrue(Personal.changed(Store.layout(app(), mine), first).isEmpty());
		Store.choose(app(), Shared.Defaults.LAYOUT);
		Assert.assertEquals(ERGOPTI + " (personnalisée 2)", Store.name(app(), Personal.ofUse(app())));
		Store.choose(app(), "board-twelve");
		Assert.assertEquals("big keys have no key to change", "board-twelve", Personal.ofUse(app()));
	}

	/** Removed, it gives its original back everywhere, and « Annuler » brings all of it back. */
	@Test
	public void removedThenBroughtBack() throws Exception {
		Store.choose(app(), "bepo");
		String mine = Personal.ofUse(app());
		Personal.change(app(), mine, "KeyJ", new JSONArray("[\"ß\",null,null,null]"));
		p()
			.edit()
			.putString(Held.KEYS + mine, "{\"KeyA\":\"à\"}")
			.putString(PerApp.key("org.mail", PerApp.LAYOUT), mine)
			.commit();
		Map<String, ?> before = settings();
		OwnLayouts.Gone gone = OwnLayouts.remove(app(), mine);
		Assert.assertEquals("bepo", p().getString("layout", ""));
		Assert.assertFalse(Store.has(app(), mine));
		gone.back(app());
		Assert.assertEquals("ß", Store.layout(app(), mine).at("KeyJ", 0));
		Assert.assertEquals(before, settings());
	}

	/** The settings but the hour of the last change, which tells the open keyboard to read again. */
	private Map<String, ?> settings() {
		Map<String, ?> all = p().getAll();
		Assert.assertNotNull(all.remove(OwnLayouts.CHANGED));
		return all;
	}

	/** Nothing can be written any more in the file that a layout of this name would get. */
	static java.io.File blocked(String name) throws Exception {
		java.io.File f = OwnLayouts.file(app(), OwnLayouts.free(app(), name));
		Store.write(f, FilesTest.layout("Autre", "é"));
		String id = f.getName().substring(0, f.getName().length() - ".json".length());
		Assert.assertEquals("its name is known before it is gone", "Autre", Store.name(app(), id));
		Assert.assertTrue(f.delete());
		java.nio.file.Files.createSymbolicLink(f.toPath(), new java.io.File(app().getFilesDir(), "gone/file").toPath());
		return f;
	}

	/** A phone without room loses nothing of the changes of before, and makes the layout once it has some. */
	@Test
	public void withoutRoomTheChangesStay() throws Exception {
		p()
			.edit()
			.putString(Personal.KEYS + "bepo", "{\"KeyJ\":[\"ß\",null,null,null]}")
			.commit();
		java.io.File f = blocked(Store.name(app(), "bepo") + " (personnalisée)");
		Personal.move(app());
		Assert.assertTrue(p().contains(Personal.KEYS + "bepo"));
		Assert.assertTrue(f.delete());
		Personal.move(app());
		Assert.assertFalse(p().contains(Personal.KEYS + "bepo"));
		Assert.assertEquals("ß", Store.layout(app(), OwnLayouts.names(app()).values().iterator().next()).at("KeyJ", 0));
		Assert.assertFalse("nobody chose a layout yet", p().contains("last"));
	}

	/** A change that was undone makes nothing, and big keys have none to change. */
	@Test
	public void nothingIsMadeOfNothing() {
		p()
			.edit()
			.putString(Personal.KEYS + "bepo", "{}")
			.putString(Held.KEYS + "board-twelve", "{\"KeyA\":\"à\"}")
			.commit();
		Personal.move(app());
		Assert.assertTrue(OwnLayouts.names(app()).isEmpty());
		Assert.assertFalse(p().contains(Personal.KEYS + "bepo"));
		Assert.assertTrue(p().contains(Held.KEYS + "board-twelve"));
	}

	/** An original this version no longer has, or a file that names itself, is none. */
	@Test
	public void withoutItsOriginal() throws Exception {
		JSONObject o = new JSONObject(FilesTest.layout("Une", "é"));
		String id = OwnLayouts.keep(app(), o.put(Personal.FROM, "gone"), new JSONObject(), null);
		Assert.assertNull(Personal.from(app(), id));
		Assert.assertEquals(Shared.Defaults.LAYOUT, Personal.back(app(), id));
		OwnLayouts.write(app(), id, o.put(Personal.FROM, id));
		Assert.assertNull(Personal.from(app(), id));
		Assert.assertThrows(IllegalStateException.class, () -> Personal.from(app(), "own-gone"));
	}
}

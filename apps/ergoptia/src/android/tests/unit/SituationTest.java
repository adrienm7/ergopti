package keyboard;

import android.content.SharedPreferences;
import android.view.View;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.*;

/** Where the keyboard is, and the value each setting has there (the shared cases, which iOS replays too). */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SituationTest extends Options {

	private static JSONArray cases(String name) throws Exception {
		Path at = Paths.get("../../../../packages/features/touch-keyboard/tests/common/unit/situations_vectors.json");
		return new JSONObject(new String(Files.readAllBytes(at), "UTF-8")).getJSONArray(name);
	}

	private static SharedPreferences stored(JSONObject all) throws Exception {
		SharedPreferences f = Store.file(RuntimeEnvironment.getApplication());
		SharedPreferences.Editor e = f.edit().clear();
		for (Iterator<String> i = all.keys(); i.hasNext(); ) {
			String k = i.next();
			Object v = all.get(k);
			if (v instanceof Boolean) e.putBoolean(k, (Boolean) v);
			else e.putInt(k, (Integer) v);
		}
		e.commit();
		return f;
	}

	@Test
	public void screens() throws Exception {
		JSONArray all = cases("screens");
		for (int i = 0; i < all.length(); i++) {
			JSONObject c = all.getJSONObject(i);
			Assert.assertEquals(
				c.getString("why"),
				c.getString("is"),
				Situation.screen(c.getInt("width"), c.getInt("height"), c.getInt("limit"), c.getBoolean("was_wide"))
			);
		}
	}

	@Test
	public void values() throws Exception {
		JSONArray all = cases("values");
		for (int i = 0; i < all.length(); i++) {
			JSONObject c = all.getJSONObject(i);
			InForce p = new InForce(stored(c.getJSONObject("stored")));
			List<String> in = new ArrayList<>();
			for (int k = 0; k < c.getJSONArray("in").length(); k++) in.add(c.getJSONArray("in").getString(k));
			p.move(in);
			Assert.assertEquals(c.getString("why"), c.isNull("gives") ? null : c.get("gives"), p.value(c.getString("ask")));
			Assert.assertEquals(c.getString("why"), !c.isNull("gives"), p.contains(c.getString("ask")));
		}
	}

	@Test
	public void files() throws Exception {
		JSONArray all = cases("files");
		for (int i = 0; i < all.length(); i++) {
			JSONObject c = all.getJSONObject(i);
			List<String> path = new ArrayList<>();
			for (int k = 0; k < c.getJSONArray("path").length(); k++) path.add(c.getJSONArray("path").getString(k));
			Assert.assertEquals(path, ConfigFile.path(c.getString("name")));
		}
		// Written, then read, an exception is the same; the usual value of a situation is not worth a line.
		Map<String, Object> all2 = new HashMap<>();
		all2.put("wide_side@hold", 250);
		all2.put("physical@tipSpace", false);
		String text = ConfigFile.written("", all2);
		Assert.assertTrue(text, text.contains("[phone.situations.wide_side]") && !text.contains("tip_space"));
		Assert.assertEquals(
			Collections.singletonMap("wide_side@hold", 250),
			new HashMap<>(new ConfigFile.Said(new Toml(text)).settings)
		);
	}

	/** What another situation changes is told once, and what is written goes where the value in force is. */
	@Test
	public void moved() throws Exception {
		SharedPreferences f = stored(new JSONObject("{'hold':400,'wide_side@hold':250}"));
		InForce p = new InForce(f);
		p.move(Collections.singletonList("narrow_upright"));
		Assert.assertEquals(Collections.singleton("hold"), p.move(Collections.singletonList("wide_side")));
		Assert.assertTrue(p.move(Collections.singletonList("wide_side")).isEmpty());
		p.edit().putInt("hold", 300).putBoolean("vibrate", false).commit();
		Assert.assertEquals(300, f.getInt("wide_side@hold", 0));
		Assert.assertEquals(400, f.getInt("hold", 0));
		Assert.assertFalse("no exception: the general value", f.getBoolean("vibrate", true));
		p.edit().remove("hold").commit();
		Assert.assertEquals(400, p.getInt("hold", 0));
		// A physical keyboard has its own usual value: a choice made there is for it alone.
		p.move(Arrays.asList(Situation.PHYSICAL, "wide_side"));
		Assert.assertFalse(p.getBoolean("tipSpace", true));
		p.edit().putBoolean("tipSpace", true).commit();
		Assert.assertTrue(p.getBoolean("tipSpace", false) && f.getBoolean("physical@tipSpace", false));
		Assert.assertFalse(f.contains("tipSpace"));
	}

	/** An exception that is made or given back is told with its place. */
	@Test
	public void told() {
		Map<String, Object> none = new HashMap<>(),
			one = Collections.singletonMap("wide_side@vibrate", (Object) false),
			other = Collections.singletonMap("wide_side@vibrate", (Object) true);
		String where = "(Écran large, couché)",
			general = Shared.Texts.SITUATIONS_AS_USUAL;
		String made = "" + Changes.between(none, one),
			back = "" + Changes.between(one, none),
			turned = "" + Changes.between(one, other);
		Assert.assertTrue(made, made.contains(where + " : " + general + " → "));
		Assert.assertTrue(back, back.contains(" → " + general));
		Assert.assertTrue(turned, turned.contains(where) && !turned.contains(general));
	}

	/** A value is an exception where it stands for a situation, and a change where it is not what the situation has. */
	@Test
	public void changed() throws Exception {
		Assert.assertNull(Situation.of("nowhere@hold"));
		Assert.assertNull(Situation.of("hold"));
		SharedPreferences f = stored(new JSONObject("{'hold':400,'wide_side@hold':250}"));
		Assert.assertTrue(ConfigFile.changed(new InForce(f), "hold"));
		Assert.assertTrue(ConfigFile.changed(new InForce(f, "wide_side"), "hold"));
		Assert.assertFalse(ConfigFile.changed(new InForce(f, "narrow_side"), "hold"));
		f.edit().putBoolean("physical@tipSpace", false).commit();
		Assert.assertFalse("its own usual value", ConfigFile.changed(new InForce(f, Situation.PHYSICAL), "tipSpace"));
		String unknown = "[phone.situations.wide_side]\nno_such_setting = 3\n";
		Assert.assertTrue(new ConfigFile.Said(new Toml(unknown)).settings.isEmpty());
	}

	/** Two exceptions of one place stand under one title. */
	@Test
	public void oneTitle() throws Exception {
		open(1170);
		p.edit().putInt("wide_side@hold", 250).putBoolean("wide_side@vibrate", false).commit();
		a.show(Reglages.SITUATIONS);
		settle(a);
		int titles = 0;
		for (View w : headings(a.getWindow().getDecorView(), new ArrayList<>()))
			if ("Écran large, couché".equals("" + ((android.widget.TextView) w).getText())) titles++;
		Assert.assertEquals(1, titles);
	}

	private List<View> headings(View v, List<View> into) {
		if (v.isAccessibilityHeading()) into.add(v);
		if (v instanceof android.view.ViewGroup) for (
			int i = 0;
			i < ((android.view.ViewGroup) v).getChildCount();
			i++
		) headings(((android.view.ViewGroup) v).getChildAt(i), into);
		return into;
	}

	/** A key of a layer that does what it always does waits with the rare lines, unless the user chose it. */
	@Test
	public void chosenKeyOfALayer() throws Exception {
		open(1170);
		p.edit().remove(Reglages.ALL).commit();
		a = page();
		String[] rare = null;
		for (String[] k : Layers.KEYS) if (Layers.action(p, Layers.ALT, k[0]).equals(Gestes.NONE)) rare = k;
		a.show(Reglages.LAYERS);
		settle(a);
		String name = Bottom.name(rare[0]);
		int before = named(name);
		p.edit().putString(Layers.key(Layers.ALT, rare[0]), Gestes.NONE).commit();
		a.show(Reglages.LAYERS);
		settle(a);
		Assert.assertEquals(before + 1, named(name));
	}

	private int named(String name) throws Exception {
		int n = 0;
		for (View w : body()) if (words(w).startsWith(name)) n++;
		return n;
	}

	/** The drawing says which side of the limit this screen is on, and follows the slider. */
	@Test
	public void picture() throws Exception {
		open(1170);
		a.show(Reglages.SITUATIONS);
		settle(a);
		WidthPicture v = find(a.getWindow().getDecorView(), WidthPicture.class, "null");
		String narrow = Shared.Texts.SITUATIONS_THIS_NARROW.replace("{width}", "390");
		Assert.assertNotNull(find(a.getWindow().getDecorView(), android.widget.TextView.class, narrow));
		v.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(900, 200, android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
		p.edit().putInt(Situation.FROM, 390).putBoolean("vibrate", false).commit();
		String wide = Shared.Texts.SITUATIONS_THIS_WIDE.replace("{width}", "390");
		Assert.assertNotNull(find(a.getWindow().getDecorView(), android.widget.TextView.class, wide));
		a.show(Reglages.ACCESS);
		settle(a);
		p.edit().putInt(Situation.FROM, 580).commit();
	}

	/** A phone turned over the page of a situation still shows that page. */
	@Test
	public void turned() throws Exception {
		open(1170);
		a.in("wide_side");
		a.show(Reglages.ACCESS);
		settle(a);
		android.os.Bundle b = new android.os.Bundle();
		a.onSaveInstanceState(b);
		Reglages again = org.robolectric.Robolectric.buildActivity(Reglages.class).create(b).get();
		Assert.assertEquals("wide_side", again.situation);
		Assert.assertNotNull(find(again.getWindow().getDecorView(), android.widget.TextView.class, "Écran large, couché"));
	}

	/** From a page to the same one for a situation, a change there, its place in the list, and back. */
	@Test
	public void pages() throws Exception {
		open(1170);
		String name = "Écran large, couché",
			lift = "Écrire en levant le doigt";
		press(Reglages.ACCESS, Shared.Texts.SITUATIONS_OTHER);
		dialog().getListView().performItemClick(null, 3, 3);
		settle(a);
		Assert.assertNotNull(
			"the page says where it is",
			find(a.getWindow().getDecorView(), android.widget.TextView.class, name)
		);
		for (View w : body()) if (words(w).startsWith(lift)) w.performClick();
		settle(a);
		Assert.assertFalse(p.getBoolean("wide_side@spokenLift", true));
		Assert.assertFalse("the general value stays", p.contains("spokenLift"));
		find(a.getWindow().getDecorView(), android.widget.TextView.class, Shared.Texts.SITUATIONS_LEAVE).performClick();
		settle(a);
		String said = "";
		for (View w : body()) if (words(w).startsWith(lift)) said = words(w);
		Assert.assertTrue(said, said.contains("Autre valeur : " + name));
		press(Reglages.SITUATIONS, lift);
		Assert.assertNotNull(
			find(a.getWindow().getDecorView(), android.widget.TextView.class, Shared.Texts.SITUATIONS_HERE)
		);
		a.show(Reglages.SITUATIONS);
		settle(a);
		find(a.getWindow().getDecorView(), View.class, lift + " : " + Shared.Texts.SETTINGS_ORIGIN_ONLY).performClick();
		settle(a);
		Assert.assertFalse(p.contains("wide_side@spokenLift"));
		// A way to add one from there.
		press(Reglages.SITUATIONS, "Écran étroit, debout");
		dialog().getListView().performItemClick(null, 0, 0);
		settle(a);
		Assert.assertNotNull(find(a.getWindow().getDecorView(), android.widget.TextView.class, "Écran étroit, debout"));
	}
}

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

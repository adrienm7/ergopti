package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Arrays;
import java.util.Iterator;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** The sizes set apart for a screen on its side. */
public class LyingTest extends Bench {

	private static final String UPRIGHT = "w390dp-h860dp-port-160dpi",
		SIDE = "w860dp-h390dp-land-160dpi",
		MODE = Mode.SPLIT.key;

	private SharedPreferences p() {
		return Store.prefs(RuntimeEnvironment.getApplication());
	}

	private float rowH() throws Exception {
		return (Float) g("rowH");
	}

	@Test
	@Config(qualifiers = SIDE)
	public void aSizeSetApartServesOnTheSideAlone() throws Exception {
		p()
			.edit()
			.putInt("height" + MODE, 40)
			.putInt("height" + Lying.END + MODE, 34)
			.putInt("text" + Lying.END, 130)
			.commit();
		start(860);
		Assert.assertEquals("not asked for", 40, rowH(), .01f);
		p().edit().putBoolean(Lying.APART, true).commit();
		start(860);
		Assert.assertEquals(34, rowH(), .01f);
		Assert.assertEquals(1.3f, (Float) g("scale"), .001f);
		// What was not chosen follows the upright size.
		p()
			.edit()
			.remove("height" + Lying.END + MODE)
			.commit();
		start(860);
		Assert.assertEquals(40, rowH(), .01f);
	}

	@Test
	@Config(qualifiers = UPRIGHT)
	public void anUprightScreenKeepsItsOwn() throws Exception {
		p()
			.edit()
			.putBoolean(Lying.APART, true)
			.putInt("heightFold", 50)
			.putInt("height" + Lying.END + "Fold", 34)
			.commit();
		start(390);
		Assert.assertEquals(50, rowH(), .01f);
	}

	/** The keys are kept from one display to the next: a screen that turned must not show those of the other way up. */
	@Test
	@Config(qualifiers = UPRIGHT)
	public void turningTheScreenMakesTheKeysAgain() throws Exception {
		p()
			.edit()
			.putBoolean(Lying.APART, true)
			.putInt("heightFold", 40)
			.putInt("height" + Lying.END + "Fold", 34)
			.commit();
		start(390);
		Assert.assertEquals(40, rowH(), .01f);
		RuntimeEnvironment.setQualifiers("+land");
		v.requestLayout();
		lay();
		Assert.assertEquals(34, rowH(), .01f);
	}

	@Test
	@Config(qualifiers = UPRIGHT)
	public void thePageFollowsTheUprightSizesAndGivesThemBack() throws Exception {
		p().edit().putBoolean(Lying.APART, true).putInt("heightFold", 61).commit();
		Reglages a = org.robolectric.Robolectric.buildActivity(
			Reglages.class,
			new android.content.Intent().putExtra(Reglages.PAGE, Reglages.SIZE)
		)
			.setup()
			.get();
		android.view.View all = a.getWindow().getDecorView();
		Assert.assertNotNull(says(all, "Écran couché"));
		Assert.assertEquals("61, upright and on its side", 2, count(all, "61"));
		p()
			.edit()
			.putInt("height" + Lying.END + "Fold", 35)
			.putInt("space" + Lying.END, 2)
			.commit();
		says(all, "Comme écran debout").performClick();
		Assert.assertFalse(p().contains("height" + Lying.END + "Fold"));
		Assert.assertFalse(p().contains("space" + Lying.END));
		Assert.assertEquals(61, p().getInt("heightFold", 0));
	}

	private static int count(android.view.View w, String text) {
		int n = w instanceof android.widget.TextView && text.contentEquals(((android.widget.TextView) w).getText()) ? 1 : 0;
		if (w instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) w).getChildCount(); i++) n +=
			count(((android.view.ViewGroup) w).getChildAt(i), text);
		return n;
	}

	/** Each size of the page is one the keyboard asks for, or a slider would move nothing. */
	@Test
	public void everySizeOfThePageIsRead() {
		for (String end : new String[] { Lying.END, Lying.OPEN_END }) {
			int found = 0;
			for (String id : Shared.Settings.SLIDERS_ID) {
				if (!id.contains(end)) continue;
				found++;
				String name = id.substring(0, id.indexOf(end));
				Assert.assertTrue(id, Arrays.asList(id.endsWith("*") ? Lying.OF_MODE : Lying.OF_ALL).contains(name));
			}
			// Those of the two halves are drawn by the page itself.
			Assert.assertEquals(end, Lying.OF_MODE.length + Lying.OF_ALL.length - 2, found);
		}
	}

	/** A phone on its side is as wide as an unfolded one: each keeps its own sizes, whichever way the latter is held. */
	@Test
	@Config(qualifiers = SIDE)
	public void unfoldedApartFromTheSide() throws Exception {
		String inner = "w700dp-h780dp-port-160dpi",
			turned = "w780dp-h700dp-land-160dpi";
		p()
			.edit()
			.putBoolean(Lying.APART, true)
			.putInt("height" + MODE, 40)
			.putInt("height" + Lying.END + MODE, 34)
			.putInt("height" + Lying.OPEN_END + MODE, 60)
			.putInt("text" + Lying.END, 130)
			.commit();
		start(860);
		Assert.assertEquals(34, rowH(), .01f);
		RuntimeEnvironment.setQualifiers(turned);
		start(780);
		Assert.assertEquals("not asked for: that of any screen on its side", 34, rowH(), .01f);
		p().edit().putBoolean(Lying.OPEN_APART, true).commit();
		for (String s : new String[] { turned, inner }) {
			RuntimeEnvironment.setQualifiers(s);
			start(s == inner ? 700 : 780);
			Assert.assertEquals(s, 60, rowH(), .01f);
		}
		RuntimeEnvironment.setQualifiers(turned);
		start(780);
		Assert.assertEquals("not chosen, so that of the side", 1.3f, (Float) g("scale"), .001f);
		RuntimeEnvironment.setQualifiers(SIDE);
		start(860);
		Assert.assertEquals("the outer screen keeps its own", 34, rowH(), .01f);
	}

	/** The page of a wide screen offers them, that of a narrow one does not. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-port-160dpi")
	public void thePageOfAnUnfoldedScreen() throws Exception {
		p()
			.edit()
			.putBoolean(Lying.OPEN_APART, true)
			.putInt("text" + Lying.OPEN_END, 77)
			.commit();
		Reglages a = org.robolectric.Robolectric.buildActivity(
			Reglages.class,
			new android.content.Intent().putExtra(Reglages.PAGE, Reglages.SIZE)
		)
			.setup()
			.get();
		android.view.View all = a.getWindow().getDecorView();
		Assert.assertNotNull(says(all, "Écran déplié"));
		Assert.assertEquals(1, count(all, "77 %"));
		says(all, "Comme les autres écrans").performClick();
		Assert.assertFalse(p().contains("text" + Lying.OPEN_END));
		says(all, Mode.NARROW.title).performClick();
		org.robolectric.shadows.ShadowLooper.runUiThreadTasks();
		Assert.assertNull(says(all, "Écran déplié"));
	}

	/** The cases every phone keyboard answers: which sizes a screen takes, told from its own size alone. */
	@Test
	public void everyScreenOfThePhones() throws Exception {
		JSONArray cases = new JSONObject(
			new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), "screen_vectors.json")), "UTF-8")
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 10);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String name = x.getString("name");
			boolean lying = x.getBoolean("lying");
			RuntimeEnvironment.setQualifiers(
				"w" + x.getInt("width") + "dp-h" + x.getInt("height") + "dp-" + (lying ? "land" : "port") + "-160dpi"
			);
			SharedPreferences.Editor e = p().edit().clear();
			for (int j = 0; j < x.getJSONArray("on").length(); j++) e.putBoolean(x.getJSONArray("on").getString(j), true);
			JSONObject chosen = x.getJSONObject("chosen");
			for (Iterator<String> ids = chosen.keys(); ids.hasNext(); ) {
				String id = ids.next();
				e.putInt(id, chosen.getInt(id));
			}
			e.commit();
			Context c = RuntimeEnvironment.getApplication();
			Assert.assertEquals(name, lying, Lying.lies(c));
			Assert.assertEquals(name, x.getBoolean("unfolded"), Lying.unfolded(c));
			Assert.assertEquals(
				name,
				x.getInt("keys"),
				Lying.of(p(), Lying.lies(c), Lying.unfolded(c)).getInt("height" + MODE, 0)
			);
		}
	}
}

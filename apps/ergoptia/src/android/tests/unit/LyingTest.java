package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;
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
		int found = 0;
		for (String id : Shared.Settings.SLIDERS_ID) {
			if (!id.contains(Lying.END)) continue;
			found++;
			String name = id.substring(0, id.indexOf(Lying.END));
			Assert.assertTrue(id, Arrays.asList(id.endsWith("*") ? Lying.OF_MODE : Lying.OF_ALL).contains(name));
		}
		// Those of the two halves are drawn by the page itself.
		Assert.assertEquals(Lying.OF_MODE.length + Lying.OF_ALL.length - 2, found);
	}
}

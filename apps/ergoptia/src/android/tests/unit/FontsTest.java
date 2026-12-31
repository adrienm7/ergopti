package keyboard;

import android.content.res.Configuration;
import android.graphics.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.*;

/** The letters of the keys follow what the user asked of Android: its font, bold texts, larger ones. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class FontsTest extends Options {

	private Typeface face() throws Exception {
		return (Typeface) g("face");
	}

	/** How high the letter of a key is drawn, in pixels. */
	private int letter() throws Exception {
		Bitmap all = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
		v.draw(new Canvas(all));
		float[] at = at(Board.CHAR, "KeyJ");
		int half = (int) ((float) g("rowH") / 2.6f),
			wide = (int) ((float) g("unit") / 3),
			fill = all.getPixel((int) at[0] - wide, (int) at[1]),
			first = -1,
			last = -1;
		for (int y = (int) at[1] - half; y < at[1] + half; y++) for (int x = (int) at[0] - wide; x < at[0] + wide; x++) if (
			Palette.contrast(fill, all.getPixel(x, y)) > 3
		) {
			if (first < 0) first = y;
			last = y;
		}
		Assert.assertTrue("a letter is there", first >= 0);
		return last - first + 1;
	}

	@Test
	public void theFontOfTheDevice() throws Exception {
		open(1170);
		Assert.assertEquals(Typeface.DEFAULT, face());
		p.edit().putString("font", "monospace").commit();
		settle();
		Assert.assertNotEquals(Typeface.DEFAULT, face());
	}

	@Test
	public void boldTexts() throws Exception {
		open(1170);
		Assert.assertFalse(face().isBold());
		Configuration c = new Configuration(k.getResources().getConfiguration());
		c.fontWeightAdjustment = Configuration.FONT_WEIGHT_ADJUSTMENT_UNDEFINED;
		Assert.assertFalse(Fonts.bold(k.createConfigurationContext(c)));
		k.getResources().getConfiguration().fontWeightAdjustment = 300;
		p.edit().putInt("round", 7).commit();
		settle();
		Assert.assertTrue(face().isBold());
	}

	@Test
	public void largerTexts() throws Exception {
		open(1170);
		int usual = letter();
		RuntimeEnvironment.setFontScale(1.3f);
		start(1170);
		settle();
		int larger = letter();
		Assert.assertTrue(usual + " then " + larger, larger > usual * 1.2f && larger < usual * 1.4f);
		RuntimeEnvironment.setFontScale(2);
		start(1170);
		settle();
		int most = letter();
		Assert.assertTrue(larger + " then " + most, most >= larger && most < (float) g("rowH") * .8f);
	}
}

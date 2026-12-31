package keyboard;

import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** The keyboard notes each step of its first opening, once, for the measure on a real Android. */
@Config(qualifiers = "w390dp-h860dp-night-480dpi")
public class OpeningTest extends Bench {

	/** The process of the tests has opened other keyboards before. */
	@org.junit.Before
	public void newProcess() throws Exception {
		for (String name : new String[] { "BEGAN", "ENDED" }) {
			java.lang.reflect.Field f = Opening.class.getDeclaredField(name);
			f.setAccessible(true);
			java.util.Arrays.fill((long[]) f.get(null), 0);
		}
	}

	@Test
	public void everyStepIsNoted() throws Exception {
		start(1170);
		// They are read on another thread, however long that takes.
		ready();
		idle();
		v.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(10, 10, android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
		Assert.assertFalse("not before the keys", Opening.told().contains(Opening.NAMES[Opening.LANGUAGES]));
		org.robolectric.shadows.ShadowLooper.idleMainLooper(Clavier.TIDY_MS, java.util.concurrent.TimeUnit.MILLISECONDS);
		String first = Opening.told();
		Assert.assertFalse("the emojis are no part of an opening", first.contains(Opening.NAMES[Opening.EMOJIS]));
		String[] steps = first.split(";");
		Assert.assertEquals(first, Opening.NAMES.length - 1, steps.length);
		for (int i = 0; i < steps.length; i++) {
			String[] f = steps[i].split(" ");
			Assert.assertEquals(Opening.NAMES[i < Opening.EMOJIS ? i : i + 1], f[0]);
			Assert.assertTrue(steps[i], Long.parseLong(f[1]) >= 0 && Long.parseLong(f[2]) >= Long.parseLong(f[1]));
		}
		String[] drawn = steps[Opening.DRAWN].split(" "),
			languages = steps[steps.length - 1].split(" ");
		Assert.assertTrue("the keys wait for no file: " + first, Long.parseLong(languages[1]) >= Long.parseLong(drawn[2]));
		start(1170);
		Assert.assertEquals("a second keyboard is no first opening", first, Opening.told());
	}

	/** The drawing and the time limit may both ask for the work that waits: it is done once. */
	@Test
	public void whatWaitsIsDoneOnce() throws Exception {
		start(1170);
		Runnable tidying = (Runnable) f(k, "tidying");
		tidying.run();
		java.io.File words = new java.io.File(k.getFilesDir(), "words-xx-old.gz");
		java.util.Set<String> before = new java.util.TreeSet<String>(java.util.Arrays.asList(k.getFilesDir().list()));
		Assert.assertTrue(words.createNewFile());
		tidying.run();
		Assert.assertTrue("nothing is sorted again", words.isFile());
		Assert.assertTrue(words.delete());
		Assert.assertEquals(before, new java.util.TreeSet<String>(java.util.Arrays.asList(k.getFilesDir().list())));
	}
}

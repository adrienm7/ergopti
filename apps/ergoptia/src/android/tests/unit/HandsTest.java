package keyboard;

import android.content.SharedPreferences;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** Each way to hold the keys learns its own touch areas: one thumb does not fall where two do. */
public class HandsTest extends Bench {

	private static final String MODE = Mode.NARROW.key;

	/** How many touches are kept for the keys as these settings make them. */
	private int kept(SharedPreferences.Editor e) {
		e.commit();
		v.rebuild();
		lay();
		return v.aims.touches();
	}

	private SharedPreferences.Editor edit() {
		return Store.prefs(k).edit();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void keysPushedToOneSideAreForOneThumb() throws Exception {
		start(1170);
		for (int i = 0; i < 5; i++) chars("e ");
		int both = kept(edit());
		Assert.assertTrue(both > 0);
		Assert.assertEquals(
			"left",
			0,
			kept(
				edit()
					.putInt("width" + MODE, 70)
					.putInt("hand" + MODE, 1)
			)
		);
		chars("e ");
		int left = kept(edit());
		Assert.assertTrue(left > 0 && left < both);
		Assert.assertEquals("right", 0, kept(edit().putInt("hand" + MODE, 2)));
		Assert.assertEquals("narrow, in the middle", both, kept(edit().putInt("hand" + MODE, 0)));
		Assert.assertEquals("left again", left, kept(edit().putInt("hand" + MODE, 1)));
		Assert.assertEquals("whole again", both, kept(edit().putInt("width" + MODE, 100)));
	}

	@Test
	@Config(qualifiers = "w860dp-h390dp-land-320dpi")
	public void aScreenOnItsSideWithItsSizesLearnsApart() throws Exception {
		start(1720);
		for (int i = 0; i < 5; i++) chars("e ");
		int same = kept(edit());
		Assert.assertTrue(same > 0);
		Assert.assertEquals(0, kept(edit().putBoolean(Lying.APART, true)));
		Assert.assertEquals(same, kept(edit().putBoolean(Lying.APART, false)));
	}
}

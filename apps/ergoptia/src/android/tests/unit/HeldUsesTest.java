package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.List;
import org.junit.*;

/** The signs of a long press, the usual ones first for who wants it. */
public class HeldUsesTest extends Bench {

	private static final List<String> SIGNS = Arrays.asList("e", "é", "è", "ê");

	@Test
	public void theUsualSignsComeFirst() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		k.picked("ê");
		eq("ê");
		Assert.assertFalse("off: nothing is counted", p.contains(HeldUses.COUNTS));
		p.edit().putBoolean(HeldUses.ON, true).commit();
		Assert.assertEquals(SIGNS, HeldUses.sorted(p, SIGNS));
		k.picked("ê");
		k.picked("ê");
		k.picked("è");
		Assert.assertEquals(Arrays.asList("e", "ê", "è", "é"), HeldUses.sorted(p, SIGNS));
		Assert.assertFalse("they stay on this phone", Backup.write(k).contains(HeldUses.COUNTS));
		// What was usual gives way: all the counts are halved, and the small ones forgotten.
		for (int i = 0; i < 70; i++) HeldUses.use(p, "é");
		Assert.assertEquals("é", HeldUses.sorted(p, SIGNS).get(1));
		Assert.assertFalse(p.getString(HeldUses.COUNTS, "").contains("è"));
		Assert.assertEquals(Arrays.asList("e"), HeldUses.sorted(p, Arrays.asList("e")));
		p.edit().putBoolean(HeldUses.ON, false).commit();
		Assert.assertEquals("each at its place again", SIGNS, HeldUses.sorted(p, SIGNS));
	}

	/** Nothing is counted where a password is typed. */
	@Test
	public void aSecretIsNotCounted() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean(HeldUses.ON, true).commit();
		field(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
		k.picked("é");
		Assert.assertFalse(p.contains(HeldUses.COUNTS));
		// Nor where the application asks that nothing be learned.
		k.i.imeOptions |= android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		field(android.text.InputType.TYPE_CLASS_TEXT);
		k.picked("é");
		Assert.assertFalse(p.contains(HeldUses.COUNTS));
	}

	@Test
	public void damagedCountsAreDropped() throws Exception {
		SharedPreferences p = Store.prefs(org.robolectric.RuntimeEnvironment.getApplication());
		for (String s : new String[] { "é", "é x\n", "é 1", "é 99999999999\n" }) {
			p.edit().putString(HeldUses.COUNTS, s).commit();
			Known.mend(org.robolectric.RuntimeEnvironment.getApplication());
			Assert.assertFalse(s, p.contains(HeldUses.COUNTS));
		}
		p.edit().putString(HeldUses.COUNTS, "é 12\n").commit();
		Known.mend(org.robolectric.RuntimeEnvironment.getApplication());
		Assert.assertTrue(p.contains(HeldUses.COUNTS));
	}
}

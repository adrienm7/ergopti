package keyboard;

import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The word a key takes beside the other offers: the correction of Space, a hotstring, the calm of the keyboard. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class TakenWordsTest extends Bench {

	@Before
	public void open() throws Exception {
		start(1170);
		ready();
	}

	private void takes(String how, String... learned) throws Exception {
		Learned l = (Learned) ((java.util.concurrent.Future<?>) f(k, "learnedWords")).get();
		for (String w : learned) l.add(w, 50);
		Store.prefs(k).edit().putString(Learned.TAKE, how).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
	}

	private void typed(String s) throws Exception {
		k.f.e.clear();
		write(s);
	}

	/** How many offers say this. */
	private int offers(String label) {
		int n = 0;
		for (Tip t : v.tips) if (t.label.equals(label)) n++;
		return n;
	}

	/** Space does one thing: beside the word it takes, a correction is only offered. */
	@Test
	public void spaceTakesTheWordAndCorrectsNothingElse() throws Exception {
		typed("bonjuor");
		Assert.assertEquals("alone, the correction is what Space writes", 1, offers("bonjour"));
		Assert.assertTrue(v.tips.get(0).sure);
		takes("space", "bonjuorette");
		typed("bonjuor");
		Assert.assertEquals("bonjuorette", v.tips.get(0).label);
		Assert.assertEquals(" ", v.tips.get(0).taker);
		Assert.assertEquals(1, offers("bonjour"));
		for (Tip t : v.tips) Assert.assertFalse(t.label, t.sure);
		write(" ");
		eq("bonjuorette ");
	}

	/** The word taken is the correction too: it is offered once. */
	@Test
	public void theSameWordIsOfferedOnce() throws Exception {
		takes("space", "beaucoup");
		typed("beaucou");
		Assert.assertEquals("beaucoup", v.tips.get(0).label);
		Assert.assertEquals(" ", v.tips.get(0).taker);
		Assert.assertEquals(1, offers("beaucoup"));
	}

	/** The star first writes its hotstring; without one it takes the word, and says so to who does not see. */
	@Test
	public void theStarWritesItsHotstringFirst() throws Exception {
		takes("star", "zorblax", "abricotine");
		typed("zor");
		Assert.assertEquals("★", v.tips.get(0).taker);
		lay();
		shot(fr, "taken_star");
		Assert.assertTrue(described(), described().contains("Suggestion : zorblax, touche ★"));
		typed("abr");
		for (Tip t : v.tips) Assert.assertNull(t.label, t.taker);
		Assert.assertEquals(1, offers("abréviation"));
	}

	private String described() {
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		StringBuilder b = new StringBuilder();
		int all = n.createAccessibilityNodeInfo(-1).getChildCount();
		for (int i = 0; i < all; i++) b.append(n.createAccessibilityNodeInfo(i).getContentDescription()).append('\n');
		return b.toString();
	}

	/** In the calm the user asked for, Space writes a space; the star, struck on purpose, still takes the word. */
	@Test
	public void theCalmLeavesSpaceAlone() throws Exception {
		takes("space", "zorblax");
		v.quiet = true;
		typed("zor ");
		eq("zor ");
		takes("star");
		v.quiet = true;
		typed("zor★");
		eq("zorblax");
	}

	/** Words still being read are neither offered nor taken. */
	@Test
	public void noneIsTakenBeforeTheyAreRead() throws Exception {
		takes("space", "zorblax");
		Object words = f(k, "learnedWords");
		org.robolectric.util.ReflectionHelpers.setField(k, "showing", true);
		org.robolectric.util.ReflectionHelpers.setField(
			k,
			"learnedWords",
			new java.util.concurrent.CompletableFuture<Object>()
		);
		typed("zor");
		Assert.assertEquals(0, offers("zorblax"));
		org.robolectric.util.ReflectionHelpers.setField(k, "learnedWords", words);
		typed("zor");
		Assert.assertEquals(1, offers("zorblax"));
	}
}

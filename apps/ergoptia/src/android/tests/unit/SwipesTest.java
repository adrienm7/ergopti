package keyboard;

import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;

/** One finger that slides from a letter does what the user chose for this direction. */
public class SwipesTest extends Bench {

	private static final float FAR = 90;

	@Before
	public void open() {
		start(1080);
	}

	private void slide(float dx, float dy) throws Exception {
		float[] p = at(0, "KeyF");
		ev(0, p[0], p[1]);
		ev(2, p[0] + dx / 2, p[1] + dy / 2);
		ev(2, p[0] + dx, p[1] + dy);
		ev(1, p[0] + dx, p[1] + dy);
		lay();
	}

	private void gives(String move, String action) {
		Store.prefs(k).edit().putString(Gestes.key(Gestes.ALONE, move), action).commit();
	}

	@Test
	public void eachDirectionHasItsAction() throws Exception {
		k.f.e.append("un mot ");
		android.text.Selection.setSelection(k.f.e, 7);
		gives(Gestes.LEFT, "word");
		gives(Gestes.RIGHT, Bottom.TEXT + "=droite");
		gives(Gestes.UP, Bottom.TEXT + "=haut");
		gives(Gestes.DOWN, "newline");
		slide(-FAR, 0);
		eq("un ");
		slide(FAR, 10);
		eq("un droite");
		slide(10, -FAR);
		eq("un droitehaut");
		slide(0, FAR);
		eq("un droitehaut\n");
	}

	/** A slow phone gives no move for a quick slide: the place where the finger leaves says it all the same. */
	@Test
	public void theEndOfASlideCounts() throws Exception {
		k.f.e.append("un mot long ");
		android.text.Selection.setSelection(k.f.e, 12);
		gives(Gestes.LEFT, "word");
		float[] p = at(0, "KeyF");
		ev(0, p[0], p[1]);
		ev(1, p[0] - FAR, p[1]);
		lay();
		eq("un mot ");
		Store.prefs(k).edit().putBoolean("swipe", true).putBoolean("caps", false).commit();
		ev(0, p[0], p[1]);
		ev(1, p[0], p[1] - FAR);
		lay();
		String capital = k.f.e.toString().substring(7);
		Assert.assertEquals(1, capital.length());
		Assert.assertEquals(Hotstrings.upper(capital), capital);
		Assert.assertNotEquals(Hotstrings.lower(capital), capital);
	}

	@Test
	public void withoutAnActionTheLetterIsWritten() throws Exception {
		slide(-FAR, 0);
		Assert.assertEquals(1, k.f.e.length());
	}

	/** The capital of the slide upwards stays where no action took this direction. */
	@Test
	public void theOtherDirectionsKeepTheCapital() throws Exception {
		Store.prefs(k).edit().putBoolean("swipe", true).putBoolean("caps", false).commit();
		gives(Gestes.LEFT, "back");
		v.shift = 0;
		slide(0, -FAR);
		String capital = k.f.e.toString();
		Assert.assertEquals(Hotstrings.upper(capital), capital);
		Assert.assertEquals(1, capital.length());
		slide(-FAR, 0);
		eq("");
		gives(Gestes.UP, Bottom.TEXT + "=haut");
		slide(0, -FAR);
		eq("haut");
	}

	/** A finger that trembles on its key writes. */
	@Test
	public void aShortSlideWrites() throws Exception {
		gives(Gestes.LEFT, "hide");
		slide(-8, 3);
		Assert.assertEquals(1, k.f.e.length());
	}
}

package keyboard;

import android.graphics.RectF;
import java.util.Arrays;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;

/** The button that hides the keyboard: at the same corner whatever the bar shows, and never pressed for Enter. */
public class HideTest extends Bench {

	private int hidden;

	private void open(String screen, int width) throws Exception {
		org.robolectric.RuntimeEnvironment.setQualifiers(screen);
		start(width);
		final KeyboardView.Host real = v.host;
		v.host = (KeyboardView.Host) java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { KeyboardView.Host.class },
			(self, m, with) -> {
				if (m.getName().equals("tool") && with[0].equals(KeyboardView.HIDE_TOOL)) {
					hidden++;
					return null;
				}
				return m.invoke(real, with);
			}
		);
	}

	private RectF box(String name) throws Exception {
		return new RectF((RectF) g(name));
	}

	private void words(String... all) {
		v.tips = new java.util.ArrayList<Tip>();
		for (String w : all)
			v.tips.add(
				new Tip("", w, null) {
					public void run() {}
				}
			);
		v.invalidate();
		lay();
		fr.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
	}

	private static final Object[][] SCREENS = {
		{ "w320dp-h640dp-port-xhdpi", 640, "narrow" },
		{ "w411dp-h914dp-port-420dpi", 1080, "phone" },
		{ "w914dp-h411dp-land-420dpi", 2400, "side" },
		{ "w840dp-h900dp-xhdpi", 1680, "unfolded" },
	};

	/** At the very end, wider than its neighbors, with words or without, over the keys or under them. */
	@Test
	public void itsCornerNeverChanges() throws Exception {
		for (Object[] screen : SCREENS)
			for (boolean below : new boolean[] { false, true }) {
				Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
					.edit()
					.putBoolean(KeyboardView.BAR_BELOW, below)
					.commit();
				open((String) screen[0], (Integer) screen[1]);
				String said = screen[2] + (below ? "_below" : "");
				words();
				RectF hide = box("hideBox"),
					gear = box("gearBox");
				shot(fr, "hide_" + said);
				float dp = k.getResources().getDisplayMetrics().density;
				Assert.assertEquals(said, (float) g("barTo"), hide.right, 1);
				Assert.assertTrue(said, gear.right <= hide.left && gear.width() < hide.width());
				Assert.assertTrue(said, hide.width() >= 48 * dp && hide.height() >= 38 * dp);
				words("bonjour", "aujourd’hui", "bonsoir");
				shot(fr, "hide_" + said + "_words");
				Assert.assertEquals(said, hide, box("hideBox"));
				Assert.assertTrue("the others leave the bar to the words", box("gearBox").isEmpty());
				List<?> tips = (List<?>) g("tipBoxes");
				Assert.assertEquals(said + ": three words are seen", 3, tips.size());
				for (Object t : tips) Assert.assertFalse(said, RectF.intersects((RectF) t, hide));
				hidden = 0;
				ev(0, hide.centerX(), hide.centerY());
				ev(1, hide.centerX(), hide.centerY());
				Assert.assertEquals(said, 1, hidden);
			}
	}

	/** With the two signs of Android taken in, from the corner: hide, settings, the other keyboards. */
	@Test
	public void theOthersStandBesideIt() throws Exception {
		open("w840dp-h900dp-xhdpi", 1680);
		v.signs = true;
		words();
		Assert.assertTrue(box("worldBox").right <= box("gearBox").left);
		Assert.assertTrue(box("gearBox").right <= box("hideBox").left);
		shot(fr, "hide_signs");
		Store.prefs(k)
			.edit()
			.putString(Stand.WHERE + Stand.WIDE, Stand.LEFT)
			.commit();
		v.stand(Stand.LEFT, 1);
		words("un", "deux", "trois");
		shot(fr, "hide_left");
		Assert.assertEquals("at the thumb of a left hand", (float) g("barFrom"), box("hideBox").left, 1);
		Assert.assertEquals(3, ((List<?>) g("tipBoxes")).size());
	}

	/** A finger that falls short of Enter writes the line, and does not close the keyboard. */
	@Test
	public void enterUnderAFingerThatSlipsIsStillEnter() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean(KeyboardView.BAR_BELOW, true)
			.commit();
		open("w840dp-h900dp-xhdpi", 1680);
		words();
		RectF hide = box("hideBox");
		float dp = k.getResources().getDisplayMetrics().density;
		ev(0, hide.centerX(), (float) g("barTop") + 4 * dp);
		ev(1, hide.centerX(), (float) g("barTop") + 4 * dp);
		Assert.assertEquals(0, hidden);
		eq("\n");
	}

	/** Who keeps the arrow of Android under the keys, or turned the button off, does not see it. */
	@Test
	public void itCanBeTurnedOff() throws Exception {
		for (String off : Arrays.asList("tool" + KeyboardView.HIDE_TOOL, Clavier.SIGNS_BELOW)) {
			Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
				.edit()
				.clear()
				.putBoolean(off, off.equals(Clavier.SIGNS_BELOW))
				.commit();
			open("w411dp-h914dp-port-420dpi", 1080);
			words();
			Assert.assertTrue(off, box("hideBox").isEmpty());
			Assert.assertEquals(off, (float) g("barTo"), box("gearBox").right, 1);
		}
	}
}

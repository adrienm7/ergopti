package keyboard;

import android.graphics.RectF;
import java.util.Arrays;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;

/** The button that hides the keyboard: at the same corner, where the bar begins, whatever it shows, and never pressed for Enter. */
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
				Assert.assertEquals(said, (float) g("barFrom"), hide.left, 1);
				Assert.assertTrue(said, hide.right <= gear.left);
				Assert.assertEquals(
					said + ": the name of the layout ends the bar",
					(float) g("barTo"),
					box("nameBox").right,
					1
				);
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

	/** Three words that would miss a few dp with wide margins keep all their letters: theirs are the gaps of the keys. */
	@Test
	public void wordsAreNarrowedBeforeTheyAreCut() throws Exception {
		open("w390dp-h860dp-port-480dpi", 1170);
		String[] three = { "règle", "« regle »", "réglette" };
		words(three);
		shot(fr, "hide_narrowed");
		List<?> tips = (List<?>) g("tipBoxes");
		Assert.assertEquals(3, tips.size());
		float dp = k.getResources().getDisplayMetrics().density;
		android.graphics.Paint p = new android.graphics.Paint();
		p.setTypeface((android.graphics.Typeface) g("face"));
		p.setTextSize(14 * dp);
		for (int i = 0; i < 3; i++) Assert.assertTrue(
			three[i],
			((RectF) tips.get(i)).width() >= p.measureText(three[i]) + 8 * dp
		);
	}

	/** With the two signs of Android taken in: hide first, then the buttons, the other keyboards, settings, and the name. */
	@Test
	public void theOthersStandBesideIt() throws Exception {
		open("w840dp-h900dp-xhdpi", 1680);
		v.signs = true;
		words();
		Assert.assertTrue(box("hideBox").right <= box("worldBox").left);
		Assert.assertTrue(box("worldBox").right <= box("gearBox").left);
		Assert.assertTrue(box("gearBox").right <= box("nameBox").left);
		shot(fr, "hide_signs");
		Store.prefs(k)
			.edit()
			.putString(Stand.WHERE + Posture.UNFOLDED.end, Stand.LEFT)
			.commit();
		v.stand(Stand.LEFT, 1);
		words("un", "deux", "trois");
		shot(fr, "hide_left");
		Assert.assertEquals("a keyboard at the left hand mirrors the bar", (float) g("barTo"), box("hideBox").right, 1);
		Assert.assertEquals(3, ((List<?>) g("tipBoxes")).size());
	}

	/** A finger that falls short of the key under the button, the one of signs, presses it and does not close the keyboard. */
	@Test
	public void theKeyUnderAFingerThatSlipsIsStillThatKey() throws Exception {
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
		Assert.assertEquals("AltGr, the key under it", 1, v.alt);
	}

	/** Over the finger, the letters of a password would be read by whoever looks at the screen. */
	@Test
	public void noBubbleTellsAPassword() throws Exception {
		open("w411dp-h914dp-port-420dpi", 1080);
		Store.prefs(k).edit().putBoolean("bubble", true).commit();
		int text = android.text.InputType.TYPE_CLASS_TEXT;
		int[] fields = {
			text,
			text | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD,
			text | android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
			text | android.text.InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
			text,
		};
		for (int i = 0; i < fields.length; i++) {
			field(fields[i]);
			float[] key = at(0, "KeyS");
			android.graphics.Bitmap calm = drawn();
			ev(0, key[0], key[1]);
			int over = 0;
			android.graphics.Bitmap held = drawn();
			// Two rows above the finger, where only the bubble may change something.
			int y = (int) (key[1] - 1.1f * (float) g("rowH"));
			for (int x = (int) key[0] - 40; x < key[0] + 40; x++) if (calm.getPixel(x, y) != held.getPixel(x, y)) over++;
			ev(1, key[0], key[1]);
			Assert.assertEquals("field " + i, i == 0 || i == fields.length - 1, over > 0);
		}
	}

	private android.graphics.Bitmap drawn() {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			v.getWidth(),
			v.getHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		v.draw(new android.graphics.Canvas(b));
		return b;
	}

	private String lead() throws Exception {
		Board b = (Board) g("board");
		for (Board.Key q : b.keys) if (q.x < .5f && q.y < .5f) return q.kind == Board.CHAR ? q.code : "" + q.kind;
		return "";
	}

	/** At the left of 1, a wide keyboard has the key of the layout, unless it brings nothing or the copied texts need it. */
	@Test
	public void theKeyBeforeTheOne() throws Exception {
		open("w840dp-h900dp-xhdpi", 1680);
		int kept = 0,
			own = 0;
		for (Store.Item t : Store.items(k)) {
			keyboard.Layout l = Store.layout(k, t.id);
			// Big keys have no row of digits.
			if (l.big != null) continue;
			v.setLayout(l);
			lay();
			String first = lead(),
				sign = l.rows.containsKey("Backquote") ? l.at("Backquote", 0) : null;
			if (first.equals("Backquote")) {
				own++;
				Assert.assertNotNull(t.id, sign);
				int same = 0;
				for (Board.Key q : ((Board) g("board")).keys)
					if (sign.equals(q.kind == Board.CHAR ? l.at(q.code, 0) : q.kind == Board.TEXT ? q.code : null)) same++;
				Assert.assertEquals(t.id + " types " + sign + " once", 1, same);
			} else {
				kept++;
				Assert.assertEquals(t.id, "" + Board.CLIPS, first);
			}
		}
		Assert.assertTrue(own + " and " + kept, own > 100 && kept > 0);
		v.setLayout(Store.layout(k, "ergopti"));
		lay();
		shot(fr, "lead_ergopti");
		Assert.assertEquals("Backquote", lead());
		float[] key = at(0, "Backquote");
		ev(0, key[0], key[1]);
		ev(1, key[0], key[1]);
		Assert.assertEquals(1, k.f.e.length());
		v.setLayout(Store.layout(k, "bepo"));
		lay();
		shot(fr, "lead_bepo");
		Store.prefs(k)
			.edit()
			.putBoolean("tool" + KeyboardView.CLIPS_TOOL, false)
			.commit();
		v.rebuild();
		lay();
		Assert.assertEquals("out of the bar, they stay here", "" + Board.CLIPS, lead());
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
			Assert.assertEquals(off, (float) g("barTo"), box("nameBox").right, 1);
			Assert.assertTrue(box("quietBox").right <= box("nameBox").left);
		}
	}
}

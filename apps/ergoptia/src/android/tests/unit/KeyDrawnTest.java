package keyboard;

import android.graphics.*;
import android.view.MotionEvent;
import java.lang.reflect.Method;
import java.util.*;
import org.junit.*;

/** What is written on each key, whatever holds the keyboard: a layer, an accent that waits, a finger, a setting. */
public class KeyDrawnTest extends KeysBench {

	/** What was drawn: the texts with their color, then what is filled. */
	private static final class Seen extends Canvas {

		final List<String> texts = new ArrayList<>();
		final List<Integer> inks = new ArrayList<>(),
			fills = new ArrayList<>(),
			lines = new ArrayList<>();

		/** The key itself, over its shadow. */
		int body() {
			return fills.get(fills.size() - 1);
		}

		private void fill(Paint p) {
			(p.getStyle() == Paint.Style.STROKE ? lines : fills).add(p.getColor());
		}

		@Override
		public void drawText(String s, float x, float y, Paint p) {
			texts.add(s);
			inks.add(p.getColor());
		}

		@Override
		public void drawRoundRect(RectF r, float x, float y, Paint p) {
			fill(p);
		}

		@Override
		public void drawRoundRect(float l, float t, float r, float b, float x, float y, Paint p) {
			fill(p);
		}

		@Override
		public void drawPath(Path path, Paint p) {
			fill(p);
		}

		@Override
		public void drawRect(float l, float t, float r, float b, Paint p) {
			texts.add("bar");
			inks.add(p.getColor());
		}
	}

	private Seen seen(Board.Key k, boolean hit) throws Exception {
		Seen c = new Seen();
		Method m = KeyboardView.class.getDeclaredMethod(
			"drawKey",
			Canvas.class,
			Board.Key.class,
			RectF.class,
			int.class,
			boolean.class
		);
		m.setAccessible(true);
		m.invoke(v, c, k, new RectF(), v.level(), hit);
		return c;
	}

	private List<Board.Key> keys() throws Exception {
		return ((Board) g("board")).keys;
	}

	private static String bare(String s) {
		return s.length() > 1 && s.charAt(0) == Layout.NO_BREAK ? s.substring(1) : s;
	}

	/** A letter has what it writes in its middle, and in its corners what the other layers write, unless it is the same. */
	@Test
	public void theSignsOfALetter() throws Exception {
		prefs().edit().putBoolean(KeyboardView.CORNER_ALT, true).putBoolean(KeyboardView.CORNER_BOTH, true).commit();
		int corners = 0,
			faded = 0;
		for (boolean capitals : new boolean[] { false, true }) {
			prefs().edit().putBoolean("capitals", capitals).commit();
			lay();
			Layout l = (Layout) g("layout");
			List<String> accents = new ArrayList<>(
				l.dead.keySet().size() > 2 ? new ArrayList<>(l.dead.keySet()).subList(0, 2) : l.dead.keySet()
			);
			accents.add(null);
			for (String dead : accents)
				for (int layer = 0; layer < 4; layer++) for (Board.Key k : keys()) {
					if (k.kind != Board.CHAR) continue;
					v.dead = dead;
					v.shift = layer & 1;
					v.alt = layer >> 1;
					Seen s = seen(k, false);
					String v0 = l.at(k.code, layer),
						then = l.after(dead, v0),
						shown = l.show(then == null ? v0 : then),
						at = k.code + " " + layer + " " + dead;
					if (capitals && then == null && Layout.letter(v0)) shown = Hotstrings.upper(shown);
					List<String> expected = new ArrayList<>();
					String third = bare(l.show(l.at(k.code, 2))),
						fourth = bare(l.show(l.at(k.code, 3))),
						upper = l.at(k.code, 1),
						plain = Layout.letter(v0) && capitals ? l.show(v0) : shown;
					if (dead == null) {
						if (v.alt == 0 && !third.equals(plain)) expected.add(third);
						if (layer < 3 && !fourth.equals(plain) && !(v.alt == 0 && fourth.equals(third))) expected.add(fourth);
						if (layer == 0 && upper != null && !Layout.letter(v0) && !l.show(upper).equals(plain)) expected.add(
							bare(l.show(upper))
						);
					}
					expected.removeAll(Collections.singleton(""));
					List<String> got = new ArrayList<>(s.texts);
					if (!shown.isEmpty()) {
						Assert.assertEquals(at, bare(shown), got.remove(0));
						boolean fades = dead != null && then == null && !(Layout.isDead(v0) && v0.substring(1).equals(dead));
						if (fades) faded++;
					}
					Assert.assertEquals(at, expected.toString(), got.toString());
					corners += got.size();
				}
		}
		Assert.assertTrue(corners + " corners, " + faded + " faded", corners > 100 && faded > 50);
	}

	/** Under a finger, what is written keeps a contrast one can read; a key that writes nothing on this layer is paler. */
	@Test
	public void underAFinger() throws Exception {
		Palette colors = (Palette) g("colors");
		Board.Key f = key(Board.CHAR, "KeyF");
		Seen rest = seen(f, false),
			held = seen(f, true);
		Assert.assertEquals(colors.key, rest.body());
		Assert.assertEquals(colors.pressed, held.body());
		Assert.assertEquals(Palette.readable(colors.ink, colors.pressed, Palette.TEXT), (int) held.inks.get(0));
		// The same picture in the settings has no finger on it.
		v.preview(Mode.NARROW);
		Assert.assertEquals(colors.key, seen(f, true).body());
		Layout l = (Layout) g("layout");
		String[] was = l.rows.get("KeyF");
		l.rows.put("KeyF", new String[] { null, null, null, null });
		Assert.assertTrue(rest.body() >>> 24 > seen(f, false).body() >>> 24);
		l.rows.put("KeyF", was);
	}

	/** Shift and Alt say how long they stay: two taps draw a long bar, one of Alt a short one. */
	@Test
	public void theBarOfALayer() throws Exception {
		prefs().edit().putString("rowFold", "alt,space,shift,back").commit();
		lay();
		Board.Key shift = key(Board.SHIFT, null),
			alt = key(Board.ALT, null);
		String made = "";
		for (int i = 0; i < 3; i++) {
			v.shift = v.alt = i;
			made += Collections.frequency(seen(shift, false).texts, "bar");
			made += Collections.frequency(seen(alt, false).texts, "bar");
		}
		Assert.assertEquals("000111", made);
	}

	/** The color the key has now, with the fingers that are on it. */
	private int shown(Board.Key k) throws Exception {
		float[] p = middle(k);
		return draw().getPixel((int) p[0], (int) (p[1] - (float) g("rowH") * .3f));
	}

	/** A finger shows on its key as long as it stays, in every style: Backspace and the arrows act as soon as they are touched. */
	@Test
	public void everyKeyShowsTheFingerOnIt() throws Exception {
		for (String look : new String[] { "bare", "outline", "flat" }) {
			prefs().edit().putString("rowFold", "shift,left,space,right,word,back").putString("look", look).commit();
			open(Shared.Defaults.LAYOUT);
			for (int kind : new int[] { Board.BACK, Board.WORD, Board.LEFT, Board.RIGHT, Board.SPACE, Board.SHIFT }) {
				Board.Key k = key(kind, null);
				int before = shown(k);
				ev(MotionEvent.ACTION_DOWN, middle(k));
				Assert.assertNotEquals(look + " " + kind, before, shown(k));
				pass(1200);
				if (kind == Board.BACK) Assert.assertNotEquals(look + ", held", before, shown(k));
				ev(MotionEvent.ACTION_CANCEL, middle(k));
				pass(1200);
			}
		}
	}

	// ----- The bar -----

	private Seen bar() throws Exception {
		Seen c = new Seen();
		Method m = KeyboardView.class.getDeclaredMethod("drawBar", Canvas.class);
		m.setAccessible(true);
		m.invoke(v, c);
		return c;
	}

	private Tip change(String label, String left) {
		Tip t = tip(label);
		t.change = true;
		t.left = left;
		return t;
	}

	/** What can be done to a selection is never cut: the star says « Hotstring » alone, then the last ones are left out. */
	@Test
	public void theChangesOfASelection() throws Exception {
		prefs().edit().putBoolean("tipInput", false).commit();
		lay();
		String[] labels = {
			"Supprimer la sélection",
			"Tout en majuscules",
			"Mettre entre guillemets",
			"Traduire le passage",
		};
		for (String keyed : Shared.Choices.TIP_KEY_ID) {
			prefs().edit().putString(KeyboardView.TIP_KEY, keyed).commit();
			v.tips = new ArrayList<>(Arrays.asList(change("Très longue expansion", Hotstrings.MAGIC)));
			for (String l : labels) v.tips.add(change(l, null));
			Seen s = bar();
			Assert.assertFalse(keyed, s.texts.contains("Très longue expansion"));
			for (String t : s.texts)
				Assert.assertTrue(
					keyed + ": " + t,
					t.isEmpty() || t.equals("bar") || t.equals("★") || Arrays.asList(labels).contains(t)
				);
			Assert.assertTrue(keyed, s.texts.contains(labels[0]));
			Assert.assertTrue(keyed, ((List<?>) g("drawn")).size() < v.tips.size());
			v.tips = v.tips.subList(0, 1);
			Assert.assertTrue(keyed + ": with room, it is whole", bar().texts.contains("Très longue expansion"));
		}
	}

	/** Three long words are cut to share the bar; one that must stay whole is not, nor the emoji behind them. */
	@Test
	public void theWordsThatAreCut() throws Exception {
		Tip whole = tip("482 913"),
			behind = tip("🙂");
		whole.whole = true;
		behind.behind = true;
		v.tips = new ArrayList<>(
			Arrays.asList(
				tip("anticonstitutionnellement, anticonstitutionnellement"),
				whole,
				tip("incompréhensibilité"),
				behind
			)
		);
		List<String> texts = bar().texts;
		Assert.assertTrue(texts.toString(), texts.contains(whole.label));
		Assert.assertTrue(texts.toString(), texts.contains("🙂"));
		Assert.assertTrue(texts.toString(), texts.get(0).endsWith("…") && texts.get(0).startsWith("anti"));
	}

	/** The whole bar goes to what is offered; with « barStay » the buttons keep it, and nothing is offered over them. */
	@Test
	public void theNumbersOfTheBar() throws Exception {
		v.tips = new ArrayList<>(Arrays.asList(tip("un"), tip("deux")));
		java.lang.reflect.Field chord = KeyboardView.class.getDeclaredField("chord");
		chord.setAccessible(true);
		chord.set(v, "Alt+");
		Assert.assertEquals("[1, un, 2, deux]", bar().texts.toString().replace("bar, ", ""));
		chord.set(v, "");
		Assert.assertEquals("[un, deux]", bar().texts.toString().replace("bar, ", ""));
	}

	// ----- The star -----

	/** The star that glows is lit once a hotstring is ready, or always; still when the phone has no animation. */
	@Test
	public void theStarThatGlows() throws Exception {
		prefs().edit().putString("rowFold", "star,space,back").putString(Dress.STAR, "shift_edge").commit();
		lay();
		Board.Key star = key(Board.STAR, null);
		int dark = seen(star, false).inks.get(0);
		Assert.assertEquals("alone, unlit", 1, seen(star, false).texts.size());
		prefs().edit().putString(KeyboardView.GLOW_WHEN, "always").commit();
		Seen lit = seen(star, false);
		Assert.assertTrue("drawn once for each glow", lit.texts.size() > 1);
		Assert.assertTrue("and its edge", lit.lines.size() > 0);
		Assert.assertNotEquals(dark, (int) lit.inks.get(0));
		android.provider.Settings.Global.putFloat(
			c.getContentResolver(),
			android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,
			0
		);
		java.lang.reflect.Method scale = android.animation.ValueAnimator.class.getMethod("setDurationScale", float.class);
		scale.invoke(null, 0f);
		try {
			int first = seen(star, false).lines.get(0);
			pass(1500);
			Assert.assertEquals("without animation it keeps one color", first, (int) seen(star, false).lines.get(0));
		} finally {
			scale.invoke(null, 1f);
		}
	}
}

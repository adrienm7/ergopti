package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The boards: shapes, columns, rows, center and modes. */
public class ShapesTest extends Bench {

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void columns() throws Exception {
		start(1170);
		for (String l : Board.LAST)
			for (String m : Board.MIDDLE) {
				Store.prefs(k).edit().putString("lastFold", l).putString("middleFold", m).commit();
				ShadowLooper.idleMainLooper();
				lay();
				shot(fr, "col_" + l + "_" + m);
				Assert.assertEquals(l + m, !l.equals("hide"), has("BracketRight"));
				Assert.assertEquals(l + m, !m.equals("hide"), has("KeyB"));
				if ((l.equals("show") || l.equals("hide")) && !m.equals("inline")) {
					Assert.assertEquals(l + m, x("KeyJ"), x("KeyM"), 2);
					Assert.assertEquals(l + m, x("KeyK"), x("Comma"), 2);
					Assert.assertEquals(l + m, x("KeyF"), x("KeyC"), 2);
				}
				if (m.equals("right") && l.equals("show")) Assert.assertTrue(x("KeyB") > x("Slash"));
			}
		String[] order = {
			"third B A",
			"third-swapped A B",
			"left B A",
			"left-swapped A B",
			"sides B A",
			"sides-swapped A B",
		};
		for (String o : order) {
			String[] w = o.split(" ");
			Store.prefs(k).edit().putString("lastFold", w[0]).putString("middleFold", "right").commit();
			ShadowLooper.idleMainLooper();
			lay();
			float low = x("Backslash"),
				up = x("BracketRight"),
				from = x("IntlBackslash"),
				to = x("KeyB");
			boolean swapped = w[1].equals("A");
			Assert.assertEquals(o, swapped, up < low);
			Assert.assertEquals(o, w[0].startsWith("third"), Math.min(low, up) > to);
			Assert.assertEquals(o, w[0].startsWith("left"), Math.max(low, up) < from);
		}
		String[] names = Board.lastNames((Layout) g("layout"));
		Assert.assertEquals("3e rangée : « ^ » à gauche, « ¨ » à droite", names[6]);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void shapes() throws Exception {
		start(1838);
		for (String s : Store.SHAPES) {
			Store.prefs(k).edit().putString("shapeOpen", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "shape_" + s);
		}
		Store.prefs(k)
			.edit()
			.putString("shapeOpen", "corne")
			.putInt("widthOpen", 70)
			.putInt("handOpen", 2)
			.putString("own_ergopti", "{\"KeyJ\":[\"k!\",null,null,null]}")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "shape_hand");
		v.shift = 0;
		tap(0, "KeyJ");
		eq("k!");
	}

	/** The bar starts and ends with the keys: the button that hides the keyboard begins it, the name of the layout ends it. */
	private void barEnds(String name) throws Exception {
		Board b = (Board) g("board");
		RectF first = new RectF(),
			last = new RectF(),
			at = new RectF();
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (Board.Key q : b.keys)
			if (q.y == 0) {
				box.invoke(v, q, at);
				if (first.isEmpty() || at.left < first.left) first.set(at);
				if (last.isEmpty() || at.right > last.right) last.set(at);
			}
		shot(fr, name);
		// The margins are the space between two keys, the same on both sides.
		float gap = Shared.Defaults.SPACE * v.getResources().getDisplayMetrics().density;
		Assert.assertEquals(gap, first.left, 1);
		Assert.assertEquals(gap, v.getWidth() - last.right, 1);
		Assert.assertEquals(last.right, ((RectF) g("nameBox")).right, 1);
		// The button that hides the keyboard is always the first one, and begins where the keys begin.
		RectF hide = new RectF((RectF) g("hideBox"));
		Assert.assertEquals(first.left, hide.left, 1);
		Assert.assertTrue(((RectF) g("gearBox")).right <= ((RectF) g("nameBox")).left);
		ready();
		after("je suis tr");
		lay();
		shot(fr, name + "_words");
		Assert.assertEquals("it does not move under the words", hide, g("hideBox"));
		Assert.assertTrue(((RectF) g("emojiBox")).right <= last.right + 1);
		Assert.assertTrue(hide.right <= ((RectF) ((java.util.List<?>) g("pills")).get(0)).left);
		after("je suis ");
		lay();
		shot(fr, name + "_space");
		Assert.assertTrue(hide.right <= ((RectF) g("moreBox")).left);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void barEndsFolded() throws Exception {
		start(1170);
		barEnds("bar_folded");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void barEndsOpen() throws Exception {
		start(1838);
		barEnds("bar_open");
	}

	/** The keys between the hands stand as far from them as two keys do, or as far as the user wants. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void middleApart() throws Exception {
		start(1838);
		float d = v.getResources().getDisplayMetrics().density;
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (int want : new int[] { -1, 0, 20, 60, 150 }) {
			if (want >= 0) Store.prefs(k).edit().putInt("apartOpen", want).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "apart_" + want);
			RectF five = new RectF(),
				six = new RectF(),
				left = new RectF(),
				right = new RectF();
			for (Board.Key q : ((Board) g("board")).keys)
				if (q.y == 0) {
					if ("5".equals(q.code)) box.invoke(v, q, five);
					if ("6".equals(q.code)) box.invoke(v, q, six);
					if (q.kind == Board.UNDO) box.invoke(v, q, left);
					if (q.kind == Board.REDO) box.invoke(v, q, right);
				}
			float gap = Math.max(want < 0 ? Shared.Defaults.SPACE : want, Shared.Defaults.SPACE) * d;
			Assert.assertEquals(left.left - five.right, six.left - right.right, 1);
			if (want < 150) Assert.assertEquals("" + want, gap, left.left - five.right, 1);
			Assert.assertTrue(five.width() >= 21 * d);
			Assert.assertTrue(at("Minus").x + 1 <= ((Board) g("board")).width + .001f);
		}
	}

	private void digits(String s) throws Exception {
		for (char c : s.toCharArray()) tap(Board.TEXT, String.valueOf(c));
	}

	/** A field for digits opens the digits; the letters stay one tap away, and a copied code is taken out of its message. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void pad() throws Exception {
		start(1170);
		Assert.assertFalse(v.padded());
		int[] types = {
			InputType.TYPE_CLASS_NUMBER,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL | InputType.TYPE_NUMBER_FLAG_SIGNED,
			InputType.TYPE_CLASS_PHONE,
			InputType.TYPE_CLASS_DATETIME,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD,
		};
		String[] typed = { "0123456789", "-12,5.0", "+33*6#", "26/12-9:30", "4821" };
		for (int i = 0; i < types.length; i++) for (String sides : Shared.Choices.PAD_SIDES_ID) {
			set(Pad.SIDES, sides);
			field(types[i]);
			Assert.assertTrue(v.padded());
			digits(typed[i]);
			eq(typed[i]);
			tap(Board.BACK, null);
			eq(typed[i].substring(0, typed[i].length() - 1));
			if (sides.equals("left")) shot(fr, "pad_" + i);
			Board b = (Board) g("board");
			for (Board.Key p : b.keys)
				for (Board.Key q : b.keys)
					Assert.assertFalse(
						p.kind + "/" + q.kind,
						p != q &&
							p.x < q.x + q.w - .01f &&
							q.x < p.x + p.w - .01f &&
							p.y < q.y + q.h - .01f &&
							q.y < p.y + p.h - .01f
					);
		}
		set(Pad.SIDES, "left");
		field(types[0]);
		tap(Board.PAGE, null);
		Assert.assertFalse(v.padded());
		k.onUpdateSelection(0, 0, 0, 0, -1, -1);
		Assert.assertEquals("Pavé numérique", v.tips.get(0).label);
		v.tips.get(0).run();
		Assert.assertTrue(v.padded());

		android.content.ClipboardManager m = (android.content.ClipboardManager) k.getSystemService(
			Context.CLIPBOARD_SERVICE
		);
		m.setPrimaryClip(ClipData.newPlainText("a", "Votre code est 493 021. Ne le donnez à personne."));
		ShadowLooper.idleMainLooper();
		k.captured();
		Assert.assertEquals("493021", v.tips.get(0).label);
		lay();
		shot(fr, "pad_code");
		v.tips.get(0).run();
		eq("493021");

		for (String s : Shared.Choices.PAD_SHAPE_ID) {
			set(Pad.SHAPE, s, Pad.ORDER, Pad.ORDERS[1], Pad.LETTERS, "always");
			field(types[0]);
			shot(fr, "pad_shape_" + s);
		}
		Store.prefs(k).edit().putBoolean(Pad.MIXED, true).commit();
		field(types[4]);
		digits("0123456789");
		eq("0123456789");
		Store.prefs(k).edit().putBoolean(Pad.ON, false).commit();
		field(types[0]);
		Assert.assertFalse(v.padded());
		field(InputType.TYPE_CLASS_TEXT);
		Assert.assertFalse(v.padded());
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void padOpen() throws Exception {
		start(1838);
		field(InputType.TYPE_CLASS_NUMBER);
		digits("42");
		eq("42");
		shot(fr, "pad_open");
	}

	/** Every gap between two keys is the same to the pixel, side by side and one above the other. */
	private void gaps() throws Exception {
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		List<RectF> all = new java.util.ArrayList<RectF>();
		for (Board.Key q : ((Board) g("board")).keys) {
			RectF r = new RectF();
			box.invoke(v, q, r);
			all.add(r);
		}
		float d = v.getResources().getDisplayMetrics().density,
			wide = 2 * Math.round((Shared.Defaults.SPACE * d) / 2),
			high = 2 * Math.round((Shared.Defaults.LINES * d) / 2);
		int seen = 0;
		for (RectF a : all)
			for (RectF b : all) {
				boolean beside = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 2 * d,
					under = Math.min(a.right, b.right) - Math.max(a.left, b.left) > 2 * d;
				if (beside && b.left > a.left && b.left - a.right < 3 * wide) {
					Assert.assertEquals(a + " " + b, wide, b.left - a.right, 0);
					seen++;
				}
				if (under && b.top > a.top && b.top - a.bottom < 3 * high) {
					Assert.assertEquals(a + " " + b, high, b.top - a.bottom, 0);
					seen++;
				}
			}
		Assert.assertTrue(seen > 60);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void gapsOpen() throws Exception {
		start(1838);
		gaps();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void gapsFolded() throws Exception {
		start(1170);
		gaps();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void variant() throws Exception {
		start(1170);
		String r = Bottom.swap(Bottom.COMPACT, "shift", "enter");
		Assert.assertNull(Bottom.swap("shift,space,back", "shift", "enter"));
		Store.prefs(k).edit().putBoolean("deadFold", false).putString("rowFold", r).commit();
		idle();
		lay();
		Board b = (Board) g("board");
		Assert.assertEquals(11f, b.width, .01f);
		for (Board.Key q : b.keys) Assert.assertFalse("Backslash".equals(q.code) || "BracketRight".equals(q.code));
		Assert.assertTrue(at(Board.SHIFT, null)[0] > 1000);
		Assert.assertTrue(at(Board.ENTER, null)[0] < 500);
		shot(fr, "variant");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void models() throws Exception {
		start(1170);
		for (String[] m : Bottom.MODELS) {
			Store.prefs(k).edit().putBoolean("deadFold", false).putString("rowFold", m[2]).commit();
			idle();
			v.shift = 0;
			lay();
			for (int q : new int[] { Board.SPACE, Board.BACK, Board.SHIFT, Board.STAR, Board.ENTER }) at(q, null);
			shot(fr, "model_" + m[0].charAt(0));
		}
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void icons() throws Exception {
		start(1838);
		StringBuilder r = new StringBuilder();
		for (String id : Bottom.IDS) if (!id.equals("|")) r.append(id).append(":1,");
		Store.prefs(k)
			.edit()
			.putString("rowOpen", r.toString())
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		idle();
		v.shift = 0;
		lay();
		shot(fr, "icons");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void center() throws Exception {
		start(1838);
		for (String shape : Store.SHAPES)
			for (String[] m : Center.MODELS) {
				if (shape.equals("compact")) continue;
				Store.prefs(k).edit().putString("shapeOpen", shape).putString("centerOpen", m[2]).commit();
				ShadowLooper.idleMainLooper();
				lay();
				Board b = (Board) g("board");
				int cells = 0;
				for (Center.Row r : Center.parse(m[2]))
					for (Bottom.Cell c : r.cells) cells += c.id.equals(Bottom.UP_DOWN) ? 2 : 1;
				String w = shape + " " + m[0];
				for (int i = 0; i < b.keys.size(); i++) {
					Board.Key x = b.keys.get(i);
					Assert.assertTrue(w, x.x > -.01f && x.x + x.w < b.width + .01f && x.y + x.h < b.height() + .01f);
					if (i >= b.keys.size() - cells) for (int j = 0; j < i; j++) {
						Board.Key y = b.keys.get(j);
						Assert.assertFalse(
							w + " " + x.kind + x.code + " on " + y.kind + y.code,
							x.x + x.w > y.x + .01f && y.x + y.w > x.x + .01f && x.y + x.h > y.y + .01f && y.y + y.h > x.y + .01f
						);
					}
				}
				if (shape.equals("iso") || shape.equals("moonlander")) shot(fr, "center_" + shape + "_" + Center.model(m[2]));
				Assert.assertEquals(m[2], Center.write(Center.parse(m[2])).replace(".0", ""), m[2].replace(".0", ""));
			}
		Store.prefs(k)
			.edit()
			.putString("shapeOpen", "iso")
			.putString("centerOpen", Center.MODELS[6][2])
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		v.shift = 0;
		k.f.e.append("un deux trois");
		Selection.setSelection(k.f.e, 2);
		tap(Board.DELETE_WORD, null);
		eq("un trois");
		tap(Board.DELETE, null);
		eq("untrois");
		tap(Board.UNDO, null);
		Assert.assertEquals("Personnalisé", Center.name("back:3*2"));
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void evenOpen() throws Exception {
		start(1838);
		for (String shape : Store.SHAPES) {
			Store.prefs(k).edit().putString("shapeOpen", shape).commit();
			ShadowLooper.idleMainLooper();
			lay();
			even(shape);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void evenFolded() throws Exception {
		start(1170);
		for (String[] m : Bottom.MODELS) {
			Store.prefs(k).edit().putString("rowFold", m[2]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			even(m[0]);
			shot(fr, "even_" + m[0].charAt(0));
		}
		tap(Board.ALT, null);
		shot(fr, "even_alt");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void modes() throws Exception {
		start(1838);
		Assert.assertEquals(Mode.SPLIT, Mode.now(Store.prefs(k), Posture.UNFOLDED));
		float apart = x("KeyY") - x("KeyT");
		k.act("hands");
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "mode_whole");
		Assert.assertEquals(Mode.WHOLE, Mode.now(Store.prefs(k), Posture.UNFOLDED));
		Assert.assertEquals(x("KeyT") - x("KeyR"), x("KeyY") - x("KeyT"), 2);
		Assert.assertFalse(has("Backslash"));
		Assert.assertTrue(apart > 1.5f * (x("KeyY") - x("KeyT")));
		// Each mode keeps its own settings.
		Store.prefs(k).edit().putInt("heightWhole", 70).commit();
		ShadowLooper.idleMainLooper();
		float tall = (float) g("rowH");
		k.tool(8);
		k.close();
		k.act("hands");
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertTrue(tall > (float) g("rowH"));
		Store.prefs(k).edit().putString("shapeOpen", "compact").putInt("gapOpen", 25).commit();
		for (int i = 0; i < Center.MODELS.length; i += 3) {
			Store.prefs(k).edit().putString("centerOpen", Center.MODELS[i][2]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "mode_split_" + i);
			Assert.assertTrue(x("KeyY") - x("KeyT") > 2 * (x("KeyT") - x("KeyR")));
			Assert.assertEquals(x("KeyJ"), x("KeyM"), 2);
		}
		Assert.assertEquals(Mode.NARROW, Mode.now(Store.prefs(k), Posture.UPRIGHT));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void forward() throws Exception {
		String on = Bottom.forward(Bottom.COMPACT, true);
		Assert.assertTrue(Bottom.forward(on) && !Bottom.forward(Bottom.COMPACT));
		Assert.assertEquals(Bottom.write(Bottom.parse(Bottom.COMPACT)), Bottom.forward(on, false));
		start(1170);
		Store.prefs(k).edit().putString("rowFold", on).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		even("forward");
		shot(fr, "forward");
		at(Board.DELETE_WORD, null);
		at(Board.LEFT, null);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void hands() throws Exception {
		start(1838);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		Board b = (Board) g("board");
		int back = 0,
			enter = 0;
		for (Board.Key q : b.keys) {
			Assert.assertNotEquals(Board.TAB, q.kind);
			if (q.kind == Board.BACK) back++;
			if (q.kind == Board.ENTER) enter++;
			if (q.kind == Board.ARROW_UP || q.kind == Board.ARROW_DOWN) Assert.assertEquals(.5f, q.h, .01f);
		}
		Assert.assertEquals(1, back);
		Assert.assertEquals(1, enter);
		for (int kind : new int[] { Board.UNDO, Board.CUT, Board.COPY, Board.PASTE }) tap(kind, null);
		Store.prefs(k).edit().putString("shapeOpen", "iso").commit();
		ShadowLooper.idleMainLooper();
		lay();
		tap(Board.CAPS, null);
		Assert.assertEquals(2, v.shift);
		tap(Board.CAPS, null);
		Assert.assertEquals(0, v.shift);
	}

	/** The open keyboard erases and moves from its center; the last row gives the place to emojis and dictation. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void centerErases() throws Exception {
		start(1838);
		shot(fr, "center_default");
		for (int kind : new int[] { Board.BACK, Board.WORD, Board.WORD_LEFT, Board.WORD_RIGHT, Board.EMOJI, Board.VOICE })
			at(kind, null);
		int backs = 0;
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == Board.BACK) backs++;
		Assert.assertEquals(1, backs);
		// Without them in the center, Backspace comes back to the last row.
		Store.prefs(k).edit().putString("centerOpen", "").commit();
		ShadowLooper.idleMainLooper();
		lay();
		at(Board.BACK, null);
		at(Board.WORD, null);
	}

	/**
	 * The digits: over the whole width on a phone, in the columns of the letters between two halves, with the key the
	 * layout has at the right of 0; and one key wide each beside a key the user asks for.
	 */
	private void digitsFit(String w) throws Exception {
		Board b = (Board) g("board");
		float end = 0,
			zero = 0;
		for (Board.Key q : b.keys) {
			end = Math.max(end, q.x + q.w);
			if ("0".equals(q.code)) zero = q.x + q.w;
		}
		v.shift = 0;
		tap(Board.CHAR, "Minus");
		eq("%");
		Assert.assertEquals(w, end - 1, zero, .001f);
		shot(fr, "digits_wide_" + w);
		Store.prefs(k)
			.edit()
			.putString(
				"zero" + Mode.now(Store.prefs(k), w.equals("open") ? Posture.UNFOLDED : Posture.UPRIGHT).key,
				"undo,redo"
			)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		b = (Board) g("board");
		float undo = -1,
			last = -1;
		for (Board.Key q : b.keys) {
			if (q.kind == Board.UNDO && q.y == 0) undo = Math.max(undo, q.x);
			if (q.kind == Board.TEXT && q.code.matches("[0-9]")) {
				Assert.assertEquals(w + q.code, 1, q.w, .001f);
				if (q.code.equals("0")) last = q.x;
			}
		}
		Assert.assertEquals(w, last + 1, undo, .001f);
		shot(fr, "digits_" + w);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void columnsFolded() throws Exception {
		start(1170);
		shot(fr, "columns_usual");
		columns("Fold", "columns_folded");
	}

	/** A wide screen follows the narrow one until it makes its own choice. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void columnsOpen() throws Exception {
		start(1838);
		android.content.SharedPreferences p = Store.prefs(k);
		set("zeroFold", "undo,redo", "beyondFold", Board.AS_KEYBOARD, "middleFold", "hide");
		Assert.assertEquals("undo,redo", Mode.SPLIT.zero(p));
		Assert.assertEquals(Board.AS_KEYBOARD, Mode.WHOLE.beyond(p));
		Assert.assertEquals("hide", Mode.SPLIT.middle(p));
		set("zeroOpen", Mode.ZEROS[1], "beyondOpen", "");
		Assert.assertEquals(Mode.ZEROS[1], Mode.SPLIT.zero(p));
		Assert.assertEquals("", Mode.SPLIT.beyond(p));
		Assert.assertEquals("undo,redo", Mode.WHOLE.zero(p));
		set("zeroOpen", Mode.AS_NARROW);
		Assert.assertEquals("undo,redo", Mode.SPLIT.zero(p));
		p.edit().putBoolean("digitsFold", false).commit();
		Assert.assertFalse(Mode.SPLIT.digits(p));
		p.edit().putBoolean("digitsOpen", true).commit();
		Assert.assertTrue(Mode.SPLIT.digits(p));
		p.edit().clear().commit();
		columns("Open", "columns_open");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void digitsOpen() throws Exception {
		start(1838);
		digitsFit("open");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void digitsFolded() throws Exception {
		start(1170);
		digitsFit("folded");
	}

	/** Any key may stand in the columns of the edges, at the right of 0 and in the center: what only cuts the last row is no key there. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void anyKeyAnywhere() throws Exception {
		start(1838);
		for (String id : Bottom.IDS) {
			String cell = id.equals(Bottom.TEXT) ? "text=a=b" : id;
			Store.prefs(k)
				.edit()
				.putString("edgeOpen", "undo," + cell)
				.putString("beyondOpen", "undo," + cell)
				.putString("zeroOpen", cell)
				.putString("centerOpen", "back," + cell)
				.commit();
			ShadowLooper.idleMainLooper();
			lay();
			int ups = 0,
				downs = 0;
			for (Board.Key q : ((Board) g("board")).keys) {
				Assert.assertTrue(id + " " + q.code, q.kind >= 0);
				if (q.kind == Board.ARROW_UP) ups++;
				if (q.kind == Board.ARROW_DOWN) downs++;
			}
			if (id.equals(Bottom.UP_DOWN)) Assert.assertTrue(ups + " up, " + downs + " down", ups >= 3 && ups == downs);
			shot(fr, "x");
		}
	}
}

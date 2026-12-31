package keyboard;

import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.RectF;
import java.io.File;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The pictures of the themes: each is drawn, and each letter reads over whatever stands behind its key. */
@Config(qualifiers = "w390dp-h860dp-notnight-hdpi")
public class SceneTest extends BigBench {

	private static final int WIDE = 585,
		HALF = 4,
		BIG_HALF = 24;
	/** Where a key is seen without its letter, for a key as wide as a column. */
	private static final float BESIDE = .2f;
	/** A sheet of keyboards: how many stand side by side. */
	private static final int ACROSS = 5,
		SMALL = 390,
		GAP = 14;
	private SharedPreferences p;

	@org.junit.Before
	public void downloaded() throws Exception {
		pictures(org.robolectric.RuntimeEnvironment.getApplication());
	}

	private void open(int wide) throws Exception {
		start(wide);
		p = Store.prefs(k);
		p.edit().putBoolean("caps", false).commit();
		worn();
	}

	/** Waits for the picture, which is drawn beside the keys. */
	private void worn() throws Exception {
		ShadowLooper.idleMainLooper();
		lay();
		java.lang.reflect.Field work = Fond.class.getDeclaredField("WORK");
		work.setAccessible(true);
		((ExecutorService) work.get(null))
			.submit(
				new Callable<Void>() {
					public Void call() {
						return null;
					}
				}
			)
			.get();
		ShadowLooper.idleMainLooper();
	}

	private Bitmap drawn() {
		Bitmap b = Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888);
		fr.draw(new Canvas(b));
		return b;
	}

	/** The cases both phones answer alike (key_opacity_vectors.json, which says how each reads). */
	@Test
	public void aKeyHidesWhatItsLetterNeeds() throws Exception {
		JSONObject all = new JSONObject(
			Store.text(new File(System.getProperty("ergopti.touch"), "key_opacity_vectors.json"))
		);
		JSONArray cases = all.getJSONArray("cases");
		Assert.assertTrue(cases.length() > 0);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject c = cases.getJSONObject(i);
			JSONArray key = c.getJSONArray("key");
			Assert.assertEquals(
				c.toString(),
				c.getInt("percent"),
				behind(all.getJSONObject("pictures").getJSONObject(c.getString("picture"))).opacity(
					key.getInt(0),
					key.getInt(1),
					key.getInt(2),
					key.getInt(3),
					Color.parseColor(c.getString("fill")),
					Color.parseColor(c.getString("sign")),
					c.getDouble("contrast")
				)
			);
		}
	}

	private static Behind behind(JSONObject picture) throws Exception {
		int w = picture.getInt("w"),
			h = picture.getInt("h");
		int[] pixels = new int[w * h];
		java.util.Arrays.fill(pixels, Color.parseColor(picture.getString("ground")));
		JSONArray spots = picture.getJSONArray("spots");
		for (int s = 0; s < spots.length(); s++) {
			JSONArray spot = spots.getJSONArray(s);
			for (int y = 0; y < spot.getInt(3); y++) for (int x = 0; x < spot.getInt(2); x++) pixels[
				(spot.getInt(1) + y) * w + spot.getInt(0) + x
			] = Color.parseColor(spot.getString(4));
		}
		return new Behind(pixels, w, h, w);
	}

	/** A line of each kind paints where it says: a tall and a wide keyboard each take their own picture. */
	@Test
	public void aSceneIsDrawnAsItIsWritten() {
		String ground = "C 0000ff 100\nB\n",
			tall = ground + "D dot\nO 0 0 40\nE\nC ff0000 100\nU dot 500 350 100 0\nF M0 0L100 0L100 100Z",
			wide = "L 0 0 1000 0 0 000000 100 100 ffffff 100\nB\nC 00ff00 100\nS 20 M0 180L1000 180";
		Bitmap b = Scene.drawn(tall + "\n\n" + wide, 500, 350);
		Assert.assertEquals(0xffff0000, b.getPixel(250, 175));
		Assert.assertEquals(0xffff0000, b.getPixel(45, 20));
		Assert.assertEquals(0xff0000ff, b.getPixel(20, 45));
		b = Scene.drawn(tall + "\n\n" + wide, 1000, 360);
		Assert.assertEquals(0xff00ff00, b.getPixel(500, 180));
		Assert.assertTrue(Color.red(b.getPixel(900, 20)) > 200);
		Assert.assertTrue(Color.red(b.getPixel(50, 20)) < 40);
	}

	/** Over the picture of every theme, at both shapes of a keyboard, a letter reads on each point seen through its key. */
	@Test
	public void everyLetterReadsOverEveryPicture() throws Exception {
		int seen = 0;
		for (int wide : new int[] { WIDE, 1200 }) {
			open(wide);
			for (int i = 0; i < Palette.READY.length; i++) {
				if (Shared.Themes.READY_SCENE[i].isEmpty()) continue;
				p.edit().putString("theme", Palette.READY[i]).commit();
				worn();
				seen++;
				Bitmap picture = Scene.drawn(Scene.read(k, v.colors.scene), fr.getWidth(), fr.getHeight());
				for (float x = 0; x + 50 < fr.getWidth(); x += 97) for (
					float y = v.getTop();
					y + 60 < fr.getHeight();
					y += 83
				) reads(Palette.READY[i], picture, new RectF(x, y, x + 50, y + 60));
			}
		}
		Assert.assertTrue("" + seen, seen > 150);
	}

	private void reads(String theme, Bitmap picture, RectF key) throws Exception {
		java.lang.reflect.Method see = KeyboardView.class.getDeclaredMethod("see", RectF.class, int.class, int.class);
		see.setAccessible(true);
		RectF own = new RectF(key);
		own.offset(-v.getLeft(), -v.getTop());
		int fill = (Integer) see.invoke(v, own, v.colors.key, v.colors.ink);
		Assert.assertTrue(theme + " hides its picture", fill >>> 24 < 255);
		for (int x = (int) key.left; x < key.right; x += 3) for (int y = (int) key.top; y < key.bottom; y += 3) {
			double c = Palette.contrast(
				v.colors.ink,
				Palette.mix(picture.getPixel(x, y), fill | 0xff000000, (fill >>> 24) / 255f)
			);
			Assert.assertTrue(theme + " at " + x + ", " + y + ": " + c, c >= Palette.TEXT - .05);
		}
	}

	/** A line no scene has is refused at once: the catalog is written by a program that knows them all. */
	@Test
	public void whatIsNoSceneIsRefused() {
		for (String wrong : new String[] { "D sun\nB", "U sun 0 0 100 0", "F A1", "D sun\nD ray\nE" })
			try {
				Scene.drawn(wrong + "\n\nB", 100, 100);
				Assert.fail(wrong);
			} catch (IllegalArgumentException e) {
				Assert.assertNotNull(wrong, e.getMessage());
			}
	}

	/** With its bright and dark spots, a picture stands behind every style of key, big keys included: each sign still reads. */
	@Test
	public void everyStyleOfKeyReadsOverAPicture() throws Exception {
		for (String id : new String[] { Store.LAYOUT, "board-honeycomb", "board-thumb-fr" })
			for (String look : KeyboardView.LOOKS)
				for (String theme : new String[] { "planets", "hearts" }) {
					board(id, NARROW);
					Store.prefs(k).edit().putString("look", look).putString("theme", theme).commit();
					worn();
					Bitmap b = drawn();
					for (Board.Key q : keys())
						if (q.kind == Board.CHAR) {
							float unit = (float) g("unit"),
								high = (float) g("rowH");
							float[] at =
								layout().big != null
									? middle(q)
									: new float[] {
											// Beside the letter, which covers most of the middle of a small key.
											(float) g("side") + (q.x + BESIDE) * unit,
											(float) g("keysTop") + (q.y + q.h / 2) * high,
										};
							around(
								id + " " + look + " " + theme + " " + q.code,
								b,
								at[0],
								at[1],
								layout().big != null ? BIG_HALF : HALF,
								v.colors.ink
							);
						}
				}
	}

	/** The commands without a key of their own get one over a picture, and those in color keep their contrast. */
	@Test
	public void everyStyleOfCommandReadsOverAPicture() throws Exception {
		for (String style : Dress.STYLES) {
			open(WIDE);
			p.edit()
				.putString("theme", "planets")
				.putString("style", style)
				.putString("look", KeyboardView.LOOKS[0])
				.commit();
			worn();
			Bitmap b = drawn();
			for (Board.Key q : keys())
				if (q.kind == Board.SHIFT || q.kind == Board.BACK) {
					Dress d = Dress.of(style, v.colors, q.kind, (q.x + q.w / 2) / ((Board) g("board")).width, false);
					float unit = (float) g("unit"),
						high = (float) g("rowH");
					around(
						style + " " + q.kind,
						b,
						(float) g("side") + (q.x + BESIDE) * unit,
						(float) g("keysTop") + (q.y + q.h / 2) * high,
						HALF,
						d.ink
					);
				}
		}
	}

	/** The middle of a key: a line of a big letter covers less than half of it, and the rest is what it is read on. */
	private void around(String what, Bitmap b, float x, float y, int half, int ink) throws Exception {
		double least = Palette.contrast(ink, v.colors.key) >= Palette.TEXT ? Palette.TEXT : Palette.SIGN;
		int reads = 0,
			all = 0;
		for (int i = -half; i <= half; i++) for (int j = -half; j <= half; j++) {
			all++;
			int seen = b.getPixel((int) x + v.getLeft() + i, (int) y + v.getTop() + j);
			if (Palette.contrast(ink, seen) >= least - .1) reads++;
		}
		Assert.assertTrue(what + ": " + reads + " of " + all, reads * 2 > all);
	}

	/** The bar over a picture, above or below the keys: its offers and its buttons are read on what holds them. */
	@Test
	public void theBarReadsOverAPicture() throws Exception {
		for (boolean below : new boolean[] { false, true }) {
			open(WIDE);
			p.edit()
				.putString("theme", "planets")
				.putBoolean("barBelow", below)
				.putBoolean("barStay", true)
				.putBoolean("tool" + KeyboardView.KEYBOARDS_TOOL, true)
				.commit();
			worn();
			idle();
			chars("bonj");
			v.speaks("fr");
			// A gray end, a button for the keyboards: what the bar shows elsewhere or at other times.
			for (Tip t : v.tips) t.stands = 2;
			v.signs = true;
			Bitmap b = drawn();
			java.util.List<RectF> held = new java.util.ArrayList<RectF>((java.util.List<RectF>) g("pills"));
			Assert.assertFalse(held.isEmpty());
			for (String box : new String[] { "gearBox", "worldBox", "hideBox" }) held.add((RectF) g(box));
			for (RectF r : held)
				if (!r.isEmpty()) around(
					"bar " + r,
					b,
					r.left + r.height() / 2,
					r.top + HALF + 2,
					HALF,
					v.colors.contrastOnBack()
				);
		}
		p.edit().putBoolean("bar", false).commit();
		worn();
		Assert.assertEquals(0, v.bar, 0);
		drawn();
	}

	/** What a person sees: every theme with a picture, on one sheet to look at. */
	@Test
	public void theSheetOfThePictures() throws Exception {
		open(WIDE);
		int count = 0;
		for (String scene : Shared.Themes.READY_SCENE) if (!scene.isEmpty()) count++;
		int high = (SMALL * fr.getHeight()) / fr.getWidth();
		Bitmap sheet = Bitmap.createBitmap(
			ACROSS * (SMALL + GAP),
			((count + ACROSS - 1) / ACROSS) * (high + GAP),
			Bitmap.Config.ARGB_8888
		);
		Canvas c = new Canvas(sheet);
		c.drawColor(Palette.WHITE);
		int at = 0;
		for (int i = 0; i < Palette.READY.length; i++) {
			if (Shared.Themes.READY_SCENE[i].isEmpty()) continue;
			p.edit().putString("theme", Palette.READY[i]).commit();
			worn();
			float x = (at % ACROSS) * (SMALL + GAP),
				y = (at / ACROSS) * (high + GAP);
			c.drawBitmap(
				drawn(),
				null,
				new RectF(x, y, x + SMALL, y + high),
				new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)
			);
			at++;
		}
		android.widget.ImageView shown = new android.widget.ImageView(k);
		shown.setImageBitmap(sheet);
		shown.layout(0, 0, sheet.getWidth(), sheet.getHeight());
		shot(shown, "scenes");
	}
}

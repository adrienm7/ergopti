package keyboard;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.view.View;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.Shadows;

/** The widgets their user composes: what the shared cases say of them, how they look, and what a touch does. */
public class ComposedTest extends WidgetBench {

	private static final Path ANSWERS = CASES.resolveSibling("composed_widget_vectors.json");
	private static final int INK = 0xff202020;

	private static JSONArray answers(String of) throws Exception {
		return new JSONObject(new String(Files.readAllBytes(ANSWERS), StandardCharsets.UTF_8)).getJSONArray(of);
	}

	private static JSONObject part(String kind, String... fields) throws Exception {
		JSONObject part = new JSONObject().put(Composed.KIND, kind);
		for (int i = 0; i < fields.length; i += 2) part.put(fields[i], fields[i + 1]);
		return part;
	}

	private static JSONObject figure(String metric) throws Exception {
		return part(Composed.FIGURE, Composed.METRIC, metric);
	}

	private static JSONObject button(String action, String label, String... value) throws Exception {
		JSONObject b = part(Composed.BUTTON, Composed.ACTION, action, Composed.LABEL, label);
		return value.length == 0 ? b : b.put(Composed.VALUE, value[0]);
	}

	/** Keeps one of these parts, and the choice of the widget that shows it. */
	private Choice made(String size, JSONObject... parts) throws Exception {
		JSONObject d = Composed.made("Essai").put(Composed.SIZE, size).put(Composed.PARTS, new JSONArray(parts));
		Assert.assertEquals("", Composed.keep(c, d));
		return of(d);
	}

	private static Choice of(JSONObject d) {
		Choice o = new Choice(Composed.WIDGET);
		o.made = d.optString(Composed.ID);
		return o;
	}

	private Faces.Shown draw(Choice o, Figures f, String size) {
		int[] place = Widgets.place(size);
		JSONObject d = Widgets.shows(c, o, Say.of(c), f);
		Faces.Shown s = Faces.draw(c, Say.of(c), o, d, Widgets.tones(c, o), place[0], place[1], 2, 1);
		Assert.assertEquals(size, s.size);
		return s;
	}

	private byte[] png(int wide, int high, int color) {
		Bitmap b = Bitmap.createBitmap(wide, high, Bitmap.Config.ARGB_8888);
		b.eraseColor(color);
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, out);
		return out.toByteArray();
	}

	private String picture(int wide, int high, int color) throws Exception {
		return Composed.picture(c, new ByteArrayInputStream(png(wide, high, color)));
	}

	private void lock(boolean on) {
		Shadows.shadowOf((android.app.KeyguardManager) c.getSystemService("keyguard")).setIsDeviceLocked(on);
	}

	private Intent next() {
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		return Shadows.shadowOf((android.app.Application) c).getNextStartedActivity();
	}

	private static String copied(android.content.Context c) {
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		android.content.ClipData d = ((android.content.ClipboardManager) c.getSystemService("clipboard")).getPrimaryClip();
		return d == null ? null : "" + d.getItemAt(0).getText();
	}

	// ======= The shared cases =======

	@Test
	public void eachDescriptionIsReadAsOnEverySystem() throws Exception {
		JSONArray all = answers("read");
		for (int i = 0; i < all.length(); i++) {
			JSONObject it = all.getJSONObject(i);
			Assert.assertEquals(
				it.getString("name"),
				it.getString("refused"),
				Composed.refused(it.getJSONObject("description"))
			);
		}
		Assert.assertTrue(all.length() > 20);
	}

	@Test
	public void eachSizeShowsWhatEverySystemWould() throws Exception {
		JSONArray all = answers("shown");
		int n = 0;
		for (int i = 0; i < all.length(); i++) {
			JSONObject it = all.getJSONObject(i);
			if (!it.getString("platform").equals("android")) continue;
			List<Integer> left = new ArrayList<Integer>(),
				drawn = Composed.shown(it.getJSONArray("parts"), it.getString("size"), it.getBoolean("locked"), left);
			Assert.assertEquals(it.getString("name"), "" + it.getJSONArray("drawn"), "" + new JSONArray(drawn));
			Assert.assertEquals(it.getString("name"), "" + it.getJSONArray("left"), "" + new JSONArray(left));
			n++;
		}
		Assert.assertTrue(n > 4);
	}

	/** A file of someone else may hold anything. */
	@Test
	public void whatIsNoPartIsRefused() throws Exception {
		JSONObject d = Composed.made("Essai");
		Assert.assertEquals(Composed.KIND, Composed.refused(d.put(Composed.PARTS, new JSONArray("[3]"))));
		Assert.assertEquals(Composed.PARTS, Composed.refused(d.put(Composed.PARTS, "speed")));
		Assert.assertEquals(Composed.PARTS, Composed.keep(c, d));
		Assert.assertTrue("nothing refused is kept", Composed.all(c).isEmpty());
	}

	// ======= How they look =======

	private static JSONObject[] several() throws Exception {
		return new JSONObject[] {
			figure("speed"),
			figure("words"),
			figure("time"),
			figure("accuracy"),
			figure("saved"),
			figure("streak"),
			part(Composed.TEXT, Composed.TEXT, "Penser au pain, au lait et au rendez-vous de demain matin chez le dentiste"),
			button("copy", "Adresse", "1 rue des Lilas"),
			button("stats", "Mesures"),
			button("dictation", "Dicter une note"),
			button("exercise", "Exercice"),
		};
	}

	/** Every set of parts, in each size: no text leaves the widget nor covers another. */
	@Test
	public void noTextTouchesAnother() throws Exception {
		Figures f = busy();
		JSONObject[] all = several();
		String file = picture(300, 200, 0xff3366aa);
		int seen = 0;
		for (int figures = 0; figures <= 6; figures++) for (int text = 0; text <= 1; text++) for (
			int buttons = 0;
			buttons <= 4;
			buttons++
		) for (int image = 0; image <= 1; image++) {
			List<JSONObject> parts = new ArrayList<JSONObject>(Arrays.asList(all).subList(0, figures));
			if (text == 1) parts.add(all[6]);
			parts.addAll(Arrays.asList(all).subList(7, 7 + buttons));
			if (parts.isEmpty()) continue;
			// The file stays: only the description of before names it no more.
			if (image == 1) parts.add(part(Composed.IMAGE, Composed.IMAGE_FILE, file));
			for (String size : Shared.Composed.SIZES) {
				JSONObject d = Composed.made("Essai")
					.put(Composed.SIZE, size)
					.put(Composed.TITLE, "Ma journée de travail bien remplie")
					.put(Figures.LOCKED, false)
					.put(Figures.STATE, Figures.READY)
					.put(Composed.PARTS, new JSONArray(parts));
				for (int i = 0; i < figures; i++) d.getJSONArray(Composed.PARTS)
					.getJSONObject(i)
					.put(Figures.STATE, Figures.READY)
					.put(Composed.VALUE, 1234);
				int[] place = Widgets.place(size);
				Choice o = new Choice(Composed.WIDGET);
				Faces.Shown s = Faces.draw(c, Say.of(c), o, d, Widgets.tones(c, o), place[0], place[1], 1, 1);
				String where = figures + " figures, " + text + " text, " + buttons + " buttons, " + image + ", " + size;
				for (int i = 0; i < s.texts.size(); i++) {
					Rect r = s.texts.get(i);
					Assert.assertTrue(
						where + " " + r + " in " + s.w + "x" + s.h,
						r.left >= 0 && r.top >= 0 && r.right <= s.w + 1 && r.bottom <= s.h
					);
					for (int k = 0; k < i; k++) Assert.assertFalse(
						where + " " + r + " over " + s.texts.get(k),
						Rect.intersects(r, s.texts.get(k))
					);
				}
				if (s.touched != null) {
					int many = s.buttons.size(),
						rows = (many + s.columns - 1) / s.columns;
					float high = (s.h - s.touched[1] - s.touched[3] - (rows - 1) * Shared.Widgets.LOOK_GAP) / rows;
					Assert.assertTrue(where + ": a button of " + high, high >= 43.9f);
				}
				seen++;
			}
		}
		Assert.assertTrue("" + seen, seen > 300);
		Assert.assertNotNull(f);
	}

	@Test
	public void eachPartIsSaid() throws Exception {
		Figures f = busy();
		Choice o = made("4x4", several());
		String s = draw(o, f, "4x4").spoken;
		Say say = Say.of(c);
		Assert.assertTrue(s, s.startsWith("Essai"));
		for (String name : new String[] { "text.speed", "name.words", "name.typing_time", "name.accuracy", "name.saved" })
			Assert.assertTrue(name + " in " + s, s.contains(say.get(name) + " : "));
		Assert.assertTrue(s, s.contains("Penser au pain"));
		int words = f.of("number", new Choice("number").set("metric", "words")).getInt("value");
		Assert.assertTrue(s, s.contains(say.get("name.words") + " : " + say.number(words) + " " + say.get("unit.words")));
	}

	/** In some languages the name of a figure is longer than its tile. */
	@Test
	public void aNameKeepsAllItsWordsOverItsLines() {
		Face f = new Face(new android.graphics.Canvas(), 100, 100, Widgets.tones(c, new Choice("goal")), false);
		String[] l = f.split("un deux trois quatre cinq", 12, Face.REGULAR, 32, 2);
		Assert.assertEquals(2, l.length);
		Assert.assertEquals("un deux trois quatre cinq", l[0] + " " + l[1]);
	}

	@Test
	public void theTitleIsShownWhereItHasRoomAndAlwaysSaid() throws Exception {
		Figures f = busy();
		JSONObject d = Composed.made("Essai").put(Composed.TITLE, "Matin");
		Composed.keep(c, d);
		int with = draw(of(d), f, "4x2").texts.size();
		d.remove(Composed.TITLE);
		Composed.keep(c, d);
		Assert.assertEquals(with - 1, draw(of(d), f, "4x2").texts.size());
		d.put(Composed.TITLE, "Matin").put(
			Composed.PARTS,
			new JSONArray(Arrays.asList(figure("speed"), part(Composed.TEXT, Composed.TEXT, "pain"), button("stats", "Voir")))
		);
		Composed.keep(c, d);
		Faces.Shown s = draw(of(d), f, "4x2");
		Assert.assertEquals("a figure, its unit, the text and the button", 4, s.texts.size());
		Assert.assertTrue(s.spoken, s.spoken.contains("Matin"));
	}

	/** Without the statistics no figure is a zero: they are off, or not there yet. */
	@Test
	public void figuresThatAreNotThereAreNeverZeros() throws Exception {
		Choice o = made("4x2", figure("speed"), figure("accuracy"));
		c.getSharedPreferences(Stats.FILE, 0).edit().clear().commit();
		Store.prefs(c).edit().putBoolean(Stats.ON, true).commit();
		Stats.restart();
		String s = draw(o, Figures.of(c, now), "4x2").spoken;
		Assert.assertTrue(s, s.contains(Say.of(c).get("name.accuracy") + " : –"));
		Store.prefs(c).edit().putBoolean(Stats.ON, false).commit();
		s = draw(o, Figures.of(c, now), "4x2").spoken;
		Assert.assertTrue(s, s.contains(Say.of(c).get("state.off")));
		Assert.assertFalse(s, s.contains("–"));
	}

	/** The picture fills the widget, and what is written over it stands on the same tiles as without it. */
	@Test
	public void aPictureShowsAroundOpaqueTiles() throws Exception {
		Figures f = busy();
		String file = picture(400, 100, 0xff10c040);
		JSONObject image = part(Composed.IMAGE, Composed.IMAGE_FILE, file);
		Choice o = made("4x4", figure("words"), image);
		Faces.Shown s = draw(o, f, "4x4");
		int middle = s.picture.getWidth() / 2;
		int above = s.picture.getPixel(middle, s.picture.getHeight() / 4);
		Assert.assertTrue(Integer.toHexString(above), android.graphics.Color.green(above) > 170);
		Assert.assertEquals(
			"the tile",
			Integer.toHexString(Widgets.tones(c, o).tile),
			Integer.toHexString(s.picture.getPixel(40, s.picture.getHeight() - 40))
		);
		Assert.assertTrue(s.spoken, s.spoken.contains(Say.of(c).get("composed.part_image")));
		o = made("4x4", part(Composed.IMAGE, Composed.IMAGE_FILE, picture(9, 9, INK)));
		Assert.assertEquals("nothing over a picture alone", 0, draw(o, f, "4x4").texts.size());
	}

	/** Shared from another device, a description may come without its picture. */
	@Test
	public void aPictureThatIsNotThereLeavesTheRest() throws Exception {
		Choice o = made("4x2", figure("words"), part(Composed.IMAGE, Composed.IMAGE_FILE, "aaaaaaaa.png"));
		String s = draw(o, busy(), "4x2").spoken;
		Assert.assertFalse(s, s.contains(Say.of(c).get("composed.part_image")));
		Assert.assertTrue(s, s.contains(Say.of(c).get("name.words")));
	}

	/** Each color of the list reads on the tiles, by day and by night, as see-through as may be. */
	@Test
	public void eachColorReads() throws Exception {
		Set<Integer> seen = new HashSet<Integer>();
		for (String color : Shared.Composed.COLORS)
			for (int share : Shared.Composed.TRANSPARENCY)
				for (String theme : new String[] { "light", "dark" }) {
					Store.prefs(c).edit().putString("theme", theme).commit();
					JSONObject d = Composed.made("Essai").put(Composed.COLOR, color).put(Composed.TRANSPARENCY, share);
					Composed.keep(c, d);
					Tones t = Widgets.tones(c, of(d));
					Assert.assertTrue(color, Palette.contrast(t.accentText, t.tile) >= Palette.TEXT);
					Assert.assertTrue(color, Palette.contrast(t.accent, t.tile) >= Palette.SIGN);
					Assert.assertEquals(share == 0, t.opacity == 100);
					if (share == 0 && theme.equals("dark")) seen.add(t.accent);
				}
		Assert.assertEquals("each color is another one", Shared.Composed.COLORS.length, seen.size());
	}

	/** With figures alone, the chosen color is still seen. */
	@Test
	public void theColorShowsWithoutAButton() throws Exception {
		Set<Integer> seen = new HashSet<Integer>();
		Figures f = busy();
		for (String color : new String[] { "theme", "red", "green" }) {
			JSONObject d = Composed.made("Essai").put(Composed.COLOR, color);
			Composed.keep(c, d);
			Bitmap b = draw(of(d), f, "4x2").picture;
			int[] all = new int[b.getWidth() * b.getHeight()];
			b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
			seen.add(Arrays.hashCode(all));
		}
		Assert.assertEquals(3, seen.size());
	}

	// ======= What is private =======

	@Test
	public void aLockedPhoneShowsNothingTheUserWrote() throws Exception {
		Figures f = busy();
		JSONObject d = Composed.made("Essai")
			.put(Composed.TITLE, "Secret du titre")
			.put(Composed.SIZE, "4x4")
			.put(
				Composed.PARTS,
				new JSONArray(
					Arrays.asList(
						figure("words"),
						part(Composed.TEXT, Composed.TEXT, "Secret du texte"),
						button("copy", "Code", "1234"),
						button("stats", "Mesures"),
						part(Composed.IMAGE, Composed.IMAGE_FILE, picture(9, 9, INK))
					)
				)
			);
		Composed.keep(c, d);
		lock(true);
		List<JSONObject> left = draw(of(d), f, "4x4").buttons;
		String s = draw(of(d), f, "4x4").spoken;
		Assert.assertFalse(s, s.contains("Secret") || s.contains(Say.of(c).get("composed.part_image")));
		Assert.assertTrue(s, s.contains(Say.of(c).get("name.words")));
		Assert.assertEquals(1, left.size());
		Assert.assertEquals("stats", left.get(0).getString(Composed.ACTION));
		lock(false);
		s = draw(of(d), f, "4x4").spoken;
		Assert.assertTrue(s, s.contains("Secret du titre") && s.contains("Secret du texte"));
	}

	@Test
	public void whatIsPrivateAloneSaysItIsHidden() throws Exception {
		Choice o = made("2x2", part(Composed.TEXT, Composed.TEXT, "Secret"));
		lock(true);
		Assert.assertEquals(Figures.LOCKED, Widgets.shows(c, o, Say.of(c), busy()).getString(Figures.STATE));
		lock(false);
		Assert.assertEquals(Figures.READY, Widgets.shows(c, o, Say.of(c), busy()).getString(Figures.STATE));
	}

	/** One made on a computer may hold nothing this phone has. */
	@Test
	public void whatThisPhoneHasNotIsSaid() throws Exception {
		Choice o = made("2x2", part("clock"));
		for (boolean locked : new boolean[] { false, true }) {
			lock(locked);
			JSONObject d = Widgets.shows(c, o, Say.of(c), busy());
			Assert.assertEquals("composed.nothing", d.getString("told"));
		}
		lock(false);
		Assert.assertEquals("composed.gone", Widgets.shows(c, new Choice("mine"), Say.of(c), busy()).getString("told"));
		Composed.remove(c, o.made);
		Assert.assertEquals("composed.none", Widgets.shows(c, o, Say.of(c), busy()).getString("told"));
	}

	// ======= On the home screen =======

	private View seen(int id) {
		return Shadows.shadowOf(android.appwidget.AppWidgetManager.getInstance(c)).getViewFor(id);
	}

	@Test
	public void eachButtonDoesWhatItSays() throws Exception {
		Figures f = busy();
		Choice o = made(
			"4x2",
			button("copy", "Adresse", "1 rue des Lilas"),
			button("stats", "Mesures"),
			button("settings", "Réglages")
		);
		int[] place = Widgets.place("4x4");
		View v = Widgets.views(c, o, f, place[0], place[1], 1).apply(c, new android.widget.FrameLayout(c));
		List<View> all = new ArrayList<View>(),
			cells = new ArrayList<View>();
		all(v, all);
		for (View one : all) if (one.getId() == R.id.widget_cell && one.hasOnClickListeners()) cells.add(one);
		Assert.assertEquals(3, cells.size());
		Assert.assertEquals("Adresse", "" + cells.get(0).getContentDescription());
		cells.get(0).performClick();
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		for (Intent i : Shadows.shadowOf((android.app.Application) c).getBroadcastIntents())
			if (Widgets.COPY.equals(i.getAction())) new Widget().onReceive(c, i);
		Assert.assertEquals("1 rue des Lilas", copied(c));
		cells.get(1).performClick();
		Assert.assertEquals(Reglages.STATS, next().getIntExtra(Reglages.PAGE, -1));
		cells.get(2).performClick();
		Assert.assertEquals(Reglages.MENU, next().getIntExtra(Reglages.PAGE, 0));
		v.performClick();
		Assert.assertEquals(Reglages.WIDGETS, next().getIntExtra(Reglages.PAGE, -1));
		// A small one has room for two.
		o = made("2x2", button("stats", "Un"), button("clips", "Deux"), button("exercise", "Trois"), figure("speed"));
		place = Widgets.place("2x2");
		Assert.assertEquals(
			2,
			cells(Widgets.views(c, o, f, place[0], place[1], 1).apply(c, new android.widget.FrameLayout(c)))
		);
	}

	@Test
	public void aTouchOnOneWithoutButtonsOpensItsPage() throws Exception {
		Choice o = made("2x2", figure("speed"));
		int[] place = Widgets.place("2x2");
		Widgets.views(c, o, busy(), place[0], place[1], 1).apply(c, new android.widget.FrameLayout(c)).performClick();
		Assert.assertEquals(Reglages.WIDGETS, next().getIntExtra(Reglages.PAGE, -1));
	}

	/** Two of them stand side by side: adding or changing one leaves the other. */
	@Test
	public void eachShowsItsOwn() throws Exception {
		Choice one = made("2x2", part(Composed.TEXT, Composed.TEXT, "Premier")),
			two = made("2x2", part(Composed.TEXT, Composed.TEXT, "Second"));
		Widgets.next(c, one);
		int first = put(Composed.WIDGET);
		Widgets.next(c, two);
		int second = put(Composed.WIDGET);
		Assert.assertTrue(
			"" + seen(first).getContentDescription(),
			("" + seen(first).getContentDescription()).contains("Premier")
		);
		Assert.assertTrue(
			"" + seen(second).getContentDescription(),
			("" + seen(second).getContentDescription()).contains("Second")
		);
		JSONObject d = Composed.of(c, one.made);
		d.getJSONArray(Composed.PARTS).getJSONObject(0).put(Composed.TEXT, "Changé");
		Composed.keep(c, d);
		Assert.assertTrue(("" + seen(first).getContentDescription()).contains("Changé"));
		Assert.assertTrue(("" + seen(second).getContentDescription()).contains("Second"));
		Composed.remove(c, one.made);
		Assert.assertTrue(("" + seen(first).getContentDescription()).contains(Say.of(c).get("composed.gone")));
	}

	// ======= Their pictures =======

	@Test
	public void aPictureIsMadeSmallerAndErasedWithItsWidget() throws Exception {
		int most = Shared.Composed.IMAGE_SIDE;
		String large = picture(3 * most, most, INK),
			tall = picture(most / 2, most + 200, INK);
		Assert.assertTrue(large, large.matches(Shared.Composed.IMAGE_PATTERN));
		Assert.assertEquals(most, Composed.picture(c, large).getWidth());
		Assert.assertEquals(most, Composed.picture(c, tall).getHeight());
		String small = picture(30, 20, INK);
		Assert.assertEquals(30, Composed.picture(c, small).getWidth());
		Choice o = made("4x2", part(Composed.IMAGE, Composed.IMAGE_FILE, large));
		File folder = new File(c.getFilesDir(), "composed");
		Assert.assertEquals("those nothing shows are gone", Collections.singletonList(large), Arrays.asList(folder.list()));
		Composed.remove(c, o.made);
		Assert.assertEquals(0, folder.list().length);
	}

	@Test
	public void whatIsNoPictureIsRefused() throws Exception {
		try {
			Composed.picture(c, new ByteArrayInputStream("pas une image".getBytes(StandardCharsets.UTF_8)));
			Assert.fail("a text is no picture");
		} catch (IOException e) {
			Assert.assertEquals("no picture", e.getMessage());
		}
	}

	@Test
	public void theyAreListedByName() throws Exception {
		for (String name : new String[] { "Soir", "Matin", "Matin" }) Composed.keep(c, Composed.made(name));
		StringBuilder b = new StringBuilder();
		for (JSONObject d : Composed.all(c)) b.append(d.getString(Composed.NAME)).append(' ');
		Assert.assertEquals("Matin Matin Soir ", b.toString());
	}
}

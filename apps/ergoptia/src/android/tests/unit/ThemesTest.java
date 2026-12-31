package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.PowerManager;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.SeekBar;
import android.widget.TextView;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The ready-made themes, that of the night, the shapes and the movements of the keys, and a theme sent as text. */
@Config(qualifiers = "w390dp-h860dp-notnight-hdpi")
public class ThemesTest extends Bench {

	private static final int WIDE = 585;
	/** The width of a keyboard on the sheet, and how many stand side by side. */
	private static final int SMALL = 390,
		ACROSS = 4,
		TITLE = 34,
		GAP = 14;

	private SharedPreferences p;

	private void open() throws Exception {
		start(WIDE);
		p = Store.prefs(k);
		p.edit().putBoolean("caps", false).putString("mine", "").commit();
		worn();
	}

	private void worn() {
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
	}

	private Bitmap drawn() {
		Bitmap b = Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888);
		fr.draw(new Canvas(b));
		return b;
	}

	private static void reads(String what, int ink, int on, double least) {
		double c = Palette.contrast(ink, on);
		Assert.assertTrue(what + ": " + c, c >= least - .05);
	}

	/** Every text of every theme reads at AAA, in each style of the keys and for each choice of Enter and of the commands. */
	@Test
	public void everyThemeReads() throws Exception {
		open();
		for (int i = 0; i < Palette.READY.length; i++) {
			String id = Palette.READY[i];
			reads(id + " as it stands", Shared.Themes.READY_INK[i], Shared.Themes.READY_KEY[i], Palette.TEXT);
			for (int shade : new int[] { Shared.Defaults.COMMANDS, 0, 100 })
				for (String enter : Palette.ENTERS) {
					p.edit().putInt(Palette.COMMANDS, shade).putString(Palette.ENTER, enter).commit();
					Palette q = Palette.of(k, id);
					reads(id + " letters", q.ink, q.key, Palette.TEXT);
					reads(id + " commands", q.specialInk, q.special, Palette.TEXT);
					reads(id + " enter", q.enterInk, q.enter, Palette.TEXT);
					reads(id + " above", q.contrastOnBack(), q.top, Palette.TEXT);
					reads(id + " below", q.contrastOnBack(), q.back, Palette.TEXT);
					reads(id + " corner", q.dim, q.key, Palette.SIGN);
					reads(id + " mark", q.mark, q.key, Palette.SIGN);
					for (String style : Dress.STYLES)
						for (int kind = 0; kind < 30; kind++) for (boolean on : new boolean[] { true, false })
							for (int at = 0; at < 5; at++) {
								Dress d = Dress.of(style, q, kind, at / 4f, on);
								reads(id + " " + style + " " + kind, d.ink, d.bare ? q.back : d.fill, Palette.SIGN);
								if (d.bare) reads(id + " " + style + " above " + kind, d.ink, q.top, Palette.SIGN);
							}
					for (String star : Shared.Look.STARS_ID) {
						Dress d = Dress.star(star, Dress.STYLES[0], q);
						reads(id + " star " + star, d.ink, d.fill, Palette.SIGN);
					}
				}
		}
	}

	/** Those made for contrast border each key with a line that stands out at 3:1, unless the user picked another one. */
	@Test
	public void contrastThemesHaveStrongBorders() throws Exception {
		open();
		int found = 0;
		for (int i = 0; i < Palette.READY.length; i++) {
			Palette q = Palette.of(k, Palette.READY[i]);
			Assert.assertEquals(Shared.Themes.READY_GROUP[i].equals("contrast"), q.strongEdge);
			if (!q.strongEdge) continue;
			found++;
			for (int fill : new int[] { q.key, q.special, q.enter })
				reads(Palette.READY[i], q.edge(fill), q.back, Shared.Look.CONTRAST_EDGE);
			p.edit().putString(Palette.EDGE, "darker").commit();
			Assert.assertFalse(Palette.of(k, Palette.READY[i]).strongEdge);
			p.edit().remove(Palette.EDGE).commit();
		}
		Assert.assertEquals(3, found);
	}

	/** Black is black: a pixel that is off is what an AMOLED screen saves. */
	@Test
	public void blackThemesAreBlack() throws Exception {
		open();
		int seen = 0;
		for (int i = 0; i < Palette.READY.length; i++) {
			if (!Shared.Themes.READY_GROUP[i].equals("black")) continue;
			seen++;
			p.edit().putString("theme", Palette.READY[i]).commit();
			worn();
			Bitmap b = drawn();
			Assert.assertEquals(Palette.BLACK, b.getPixel(1, 1));
			Assert.assertEquals(Palette.BLACK, b.getPixel(1, b.getHeight() - 2));
		}
		Assert.assertTrue(seen >= 4);
	}

	/** What stands on two very different colors still reads on both, or is the best of black and white. */
	@Test
	public void anyTwoGroundsKeepTheirText() throws Exception {
		open();
		Random r = new Random(3);
		for (int n = 0; n < 2000; n++) {
			Palette q = Palette.of(k, "dark");
			q.top = Palette.BLACK | r.nextInt(1 << 24);
			q.back = Palette.BLACK | r.nextInt(1 << 24);
			int ink = q.onGround(q.accent, Palette.SIGN);
			double worst = Math.min(Palette.contrast(ink, q.top), Palette.contrast(ink, q.back)),
				black = Math.min(Palette.contrast(Palette.BLACK, q.top), Palette.contrast(Palette.BLACK, q.back)),
				white = Math.min(Palette.contrast(Palette.WHITE, q.top), Palette.contrast(Palette.WHITE, q.back));
			Assert.assertTrue(
				Integer.toHexString(q.top) + " " + Integer.toHexString(q.back) + " " + worst,
				worst >= Palette.SIGN - .05 || worst >= Math.max(black, white)
			);
		}
	}

	/** The night has its own theme once the user chose one, and the day keeps its own. */
	@Test
	public void theNightHasItsTheme() throws Exception {
		open();
		p.edit().putString("theme", "paper").putString(Palette.NIGHT, "ocean").commit();
		Assert.assertEquals(Shared.Themes.READY_KEY[index("paper")], Palette.of(k).key);
		RuntimeEnvironment.setQualifiers("+night");
		start(WIDE);
		Assert.assertEquals(Shared.Themes.READY_KEY[index("ocean")], v.colors.key);
		Store.prefs(k).edit().putString(Palette.NIGHT, "").commit();
		worn();
		Assert.assertEquals(Shared.Themes.READY_KEY[index("paper")], v.colors.key);
	}

	/** How many themes the group of this one holds. */
	private static int count(int theme) {
		int all = 0;
		for (String g : Shared.Themes.READY_GROUP) if (g.equals(Shared.Themes.READY_GROUP[theme])) all++;
		return all;
	}

	private static int index(String id) {
		return java.util.Arrays.asList(Palette.READY).indexOf(id);
	}

	/** Each shape, each finish draws its own keys; the letters stay where they were, and a tap writes the same. */
	@Test
	public void everyShapeIsDrawn() throws Exception {
		open();
		List<Bitmap> all = new ArrayList<Bitmap>();
		for (String look : KeyboardView.LOOKS)
			for (String shape : KeyShape.SHAPES) {
				p.edit().putString("look", look).putString(KeyShape.SHAPE, shape).putInt("round", 12).commit();
				worn();
				Bitmap b = drawn();
				if (!look.equals("bare")) for (Bitmap other : all) Assert.assertFalse(look + " " + shape, other.sameAs(b));
				all.add(b);
				shot(fr, "shape_" + look + "_" + shape);
			}
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals(1, k.f.e.length());
	}

	private boolean stillMoving() throws Exception {
		return ((Motion) g("motion")).moves(android.os.SystemClock.uptimeMillis());
	}

	/** A struck key moves for a moment and comes back exactly to its place; nothing moves until the user asks for it. */
	@Test
	public void aStruckKeyMoves() throws Exception {
		open();
		p.edit().putString(Clavier.CORRECT, "off").putBoolean("bar", false).putInt("tips", 0).commit();
		worn();
		float[] at = at(Board.CHAR, "KeyF");
		for (String how : Motion.MOTIONS) {
			p.edit().putString(Motion.MOTION, how).commit();
			worn();
			Bitmap rest = drawn();
			ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
			ev(MotionEvent.ACTION_UP, at[0], at[1]);
			boolean none = how.equals(Motion.MOTIONS[0]);
			Assert.assertEquals(how, !none, stillMoving());
			ShadowLooper.idleMainLooper(Motion.LASTS_MS / 3, TimeUnit.MILLISECONDS);
			Assert.assertEquals(how, none, rest.sameAs(drawn()));
			ShadowLooper.idleMainLooper(Motion.LASTS_MS, TimeUnit.MILLISECONDS);
			Assert.assertFalse(how, stillMoving());
			Assert.assertTrue(how, rest.sameAs(drawn()));
		}
	}

	/** Neither in power saving, nor when Android removes the animations. */
	@Test
	public void nothingMovesWhenItMustNot() throws Exception {
		open();
		p.edit().putString(Motion.MOTION, "pop").commit();
		worn();
		float[] at = at(Board.CHAR, "KeyF");
		PowerManager power = (PowerManager) k.getSystemService(Context.POWER_SERVICE);
		Shadows.shadowOf(power).setIsPowerSaveMode(true);
		k.onStartInputView(k.i, false);
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
		Assert.assertFalse(stillMoving());
		Shadows.shadowOf(power).setIsPowerSaveMode(false);
		k.onStartInputView(k.i, false);
		java.lang.reflect.Method scale = android.animation.ValueAnimator.class.getMethod("setDurationScale", float.class);
		scale.invoke(null, 0f);
		try {
			ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
			ev(MotionEvent.ACTION_UP, at[0], at[1]);
			Assert.assertFalse(stillMoving());
		} finally {
			scale.invoke(null, 1f);
		}
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
		Assert.assertTrue(stillMoving());
	}

	/** A theme written as text and read again gives the very same colors and keys. */
	@Test
	public void aThemeTravelsAsText() throws Exception {
		open();
		for (String id : Palette.READY) {
			p.edit().clear().putString("theme", id).putString(KeyShape.SHAPE, "leaf").putInt("round", 9).commit();
			Palette before = Palette.of(k);
			String text = ThemeText.write(p, before);
			Assert.assertFalse(text, text.contains("\n"));
			p.edit().clear().commit();
			Map<String, Object> read = ThemeText.read("Voici mon thème : " + text + " Il est beau, a=b");
			Assert.assertNotNull(text, read);
			ThemeText.wear(p, read);
			ShadowLooper.idleMainLooper();
			Palette after = Palette.of(k);
			Assert.assertArrayEquals(
				id,
				new int[] { before.back, before.top, before.key, before.special, before.ink, before.enter, before.accent },
				new int[] { after.back, after.top, after.key, after.special, after.ink, after.enter, after.accent }
			);
			Assert.assertEquals("leaf", p.getString(KeyShape.SHAPE, ""));
			Assert.assertEquals(9, p.getInt("round", 0));
			for (Map.Entry<String, ?> e : p.getAll().entrySet())
				Assert.assertTrue(e.toString(), Known.takes(e.getKey(), e.getValue()));
		}
	}

	/** What is no theme changes nothing, and what a theme says wrongly is left out. */
	@Test
	public void aStrangeTextIsRefused() throws Exception {
		open();
		StringBuilder page = new StringBuilder("theme-clavier:1 fond=000000 touches=111111 accent=ffffff ");
		while (page.length() < 5000) page.append("mots ");
		for (String wrong : new String[] {
			null,
			"",
			"bonjour",
			"theme-clavier:1",
			"theme-clavier:1 fond=0000",
			"theme-clavier:2 fond=000000 touches=111111 accent=ffffff",
			"theme-clavier:1 fond=000000 touches=zzzzzz accent=ffffff",
			"theme-clavier:1 fond=000000 touches=111111",
			page.toString(),
		})
			Assert.assertNull(wrong, ThemeText.read(wrong));
		Map<String, Object> read = ThemeText.read(
			"theme-clavier:1 fond=000000 touches=111111 accent=ffffff lettres=12 forme=étoile arrondi=999 espace=-4 theme=x mine=a"
		);
		Assert.assertEquals(new java.util.HashSet<String>(java.util.Arrays.asList("cBack", "cKey", "cHot")), read.keySet());
	}

	private static List<View> all(View in, Class<?> type) {
		List<View> l = new ArrayList<View>();
		if (type.isInstance(in)) l.add(in);
		if (in instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) in).getChildCount(); i++) l.addAll(
			all(((ViewGroup) in).getChildAt(i), type)
		);
		return l;
	}

	private static View titled(View in, String text) {
		// A theme may have the name of a setting.
		for (View t : all(in, TextView.class))
			if (!(t instanceof ThemeTile) && ((TextView) t).getText().toString().equals(text)) return t;
		throw new AssertionError("no « " + text + " »");
	}

	private static void press(View v) {
		while (!v.hasOnClickListeners()) v = (View) v.getParent();
		v.performClick();
	}

	/** Draws the cards in view, as the frames of the page would. */
	private static void cards(View root) throws Exception {
		ThemeCards all = (ThemeCards) all(root, ThemeCards.class).get(0);
		for (int i = 0; i < 2; i++) {
			while (all.next());
			Fond.WORK.submit(() -> {}).get();
			ShadowLooper.idleMainLooper();
		}
		while (all.next());
	}

	private static int drawn(List<View> tiles, ThemeTile more) {
		int n = more.keys == null ? 0 : 1;
		for (View t : tiles) if (((ThemeTile) t).keys != null) n++;
		return n;
	}

	/** A card shows the user's own keyboard in its theme, once in view, with its picture. */
	@Test
	@Config(qualifiers = "w390dp-h3400dp-notnight-hdpi")
	public void theCards() throws Exception {
		open();
		p.edit().putString("theme", "planets").commit();
		Reglages r = page();
		r.show(Reglages.THEME);
		View root = r.findViewById(android.R.id.content);
		root.findViewWithTag("sky").performClick();
		root.measure(
			View.MeasureSpec.makeMeasureSpec(WIDE, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(5000, View.MeasureSpec.EXACTLY)
		);
		root.layout(0, 0, WIDE, 5000);
		List<View> tiles = all(root, ThemeTile.class);
		ThemeCards all = (ThemeCards) all(root, ThemeCards.class).get(0);
		while (all.next());
		Fond.WORK.submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
		ThemeTile waits = all.card("paper", "", false);
		waits.layout(0, 0, 1, 1);
		waits.ready = true;
		all.addView(waits);
		int before = drawn(tiles, waits);
		Assert.assertTrue("a frame is never held back", all.onPreDraw());
		Assert.assertEquals("one card a frame", before + 1, drawn(tiles, waits));
		all.removeView(waits);
		cards(root);
		Assert.assertTrue("nor is one without a card to draw", all.onPreDraw());
		for (View t : tiles) Assert.assertNotNull(((ThemeTile) t).theme, ((ThemeTile) t).keys);
		for (View t : tiles)
			Assert.assertEquals(
				((ThemeTile) t).theme,
				!((ThemeTile) t).colors.scene.isEmpty(),
				((ThemeTile) t).scene != null
			);
		shot(root, "page_cards");
	}

	private static View said(View in, String text) {
		for (View t : all(in, View.class)) if (text.contentEquals(String.valueOf(t.getContentDescription()))) return t;
		throw new AssertionError("nothing says « " + text + " »");
	}

	/** The lists of a person's themes, as iOS keeps them. */
	@Test
	public void theListsOfBothPhones() throws Exception {
		org.json.JSONObject all = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "theme_list_vectors.json")
				),
				"UTF-8"
			)
		);
		List<String> known = new ArrayList<String>();
		for (int i = 0; i < all.getJSONArray("known").length(); i++) known.add(all.getJSONArray("known").getString(i));
		org.json.JSONArray cases = all.getJSONArray("cases");
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject one = cases.getJSONObject(i);
			Assert.assertEquals(
				one.toString(),
				one.getString("gives"),
				ThemePages.with(one.getString("list"), one.getString("theme"), one.getBoolean("in"), one.getInt("most"), known)
			);
		}
		// It follows the theme, whose own line says enough.
		Map<String, Object> none = new java.util.HashMap<String, Object>(),
			worn = new java.util.HashMap<String, Object>();
		worn.put(ThemePages.LAST, "paper");
		Assert.assertTrue(Changes.between(none, worn).isEmpty());
	}

	/** The heart of a card keeps its theme, and the last ones worn come first; what another version knew is skipped. */
	@Test
	public void theThemesOneLikes() throws Exception {
		open();
		p.edit().putString(ThemePages.LAST, "of_tomorrow,paper").commit();
		Reglages r = page();
		r.show(Reglages.THEME);
		View root = r.findViewById(android.R.id.content);
		View liked = root.findViewWithTag(ThemePages.LIKED);
		Assert.assertEquals("no chip without a favorite", View.GONE, liked.getVisibility());
		Assert.assertEquals(View.VISIBLE, root.findViewWithTag(ThemePages.LAST).getVisibility());
		root.findViewWithTag("sky").performClick();
		String planets = Palette.named("planets"),
			eclipse = Palette.named("eclipse");
		said(root, "Ajouter « " + planets + " » aux favoris").performClick();
		said(root, "Ajouter « " + eclipse + " » aux favoris").performClick();
		Assert.assertEquals("eclipse,planets", p.getString(ThemePages.LIKED, ""));
		Assert.assertEquals(View.VISIBLE, liked.getVisibility());
		liked.performClick();
		Assert.assertEquals(2, all(root, ThemeTile.class).size());
		said(root, "Retirer « " + eclipse + " » des favoris").performClick();
		said(root, "Retirer « " + planets + " » des favoris").performClick();
		Assert.assertEquals("the page in use keeps its chip", View.VISIBLE, liked.getVisibility());
		said(root, "Ajouter « " + eclipse + " » aux favoris").performClick();
		root.findViewWithTag("").performClick();
		Assert.assertEquals(2 * Shared.Themes.GROUPS_ID.length + 1, all(root, ThemeTile.class).size());
		said(root, "Retirer « " + eclipse + " » des favoris").performClick();
		Assert.assertEquals(View.GONE, liked.getVisibility());
		root.findViewWithTag("sky").performClick();
		said(root, "Thème " + planets).performClick();
		Assert.assertEquals("planets", Palette.theme(p));
		Assert.assertEquals("planets,paper", p.getString(ThemePages.LAST, ""));
		root.findViewWithTag(ThemePages.LAST).performClick();
		Assert.assertEquals(2, all(root, ThemeTile.class).size());
		for (String key : new String[] { ThemePages.LIKED, ThemePages.LAST })
			Assert.assertTrue(key, Known.takes(key, p.getString(key, "")));
		// The list does not grow for ever.
		StringBuilder many = new StringBuilder();
		for (String id : Palette.READY) many.append(id).append(',');
		p.edit().putString(ThemePages.LAST, many.toString()).commit();
		said(root, "Thème " + planets).performClick();
		Assert.assertEquals(Shared.Tuning.THEMES_RECENT, ThemePages.kept(p, ThemePages.LAST).size());
	}

	/** The page of the themes: a tile wears its theme, a copied text too, and the sliders change the keyboard they show. */
	@Test
	public void thePageOfTheThemes() throws Exception {
		open();
		Reglages r = page();
		r.show(Reglages.THEME);
		View root = r.findViewById(android.R.id.content);
		Assert.assertEquals("two of each group", 2 * Shared.Themes.GROUPS_ID.length, all(root, ThemeTile.class).size());
		for (int g = 0; g < Shared.Themes.GROUPS_ID.length; g++) {
			root.findViewWithTag(Shared.Themes.GROUPS_ID[g]).performClick();
			int own = 0;
			for (String of : Shared.Themes.READY_GROUP) if (of.equals(Shared.Themes.GROUPS_ID[g])) own++;
			Assert.assertEquals(Shared.Themes.GROUPS_NAME[g], own, all(root, ThemeTile.class).size());
		}
		press(titled(root, "Tous"));
		press(titled(root, "Tout voir (" + count(index("ocean")) + ")"));
		List<View> tiles = all(root, ThemeTile.class);
		Assert.assertEquals(count(index("ocean")), tiles.size());
		root.measure(
			View.MeasureSpec.makeMeasureSpec(WIDE, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(7000, View.MeasureSpec.EXACTLY)
		);
		root.layout(0, 0, WIDE, 7000);
		cards(root);
		shot(root, "page_themes");
		// The tiles stand by group, which is not the order of the list.
		for (View tile : tiles)
			if (tile.getContentDescription().equals("Thème " + Palette.named("ocean"))) tile.performClick();
		Assert.assertEquals("ocean", Palette.theme(p));
		press(titled(root, "Copier le thème"));
		ClipboardManager board = (ClipboardManager) r.getSystemService(Context.CLIPBOARD_SERVICE);
		String text = board.getPrimaryClip().getItemAt(0).getText().toString();
		board.setPrimaryClip(ClipData.newPlainText("", "rien"));
		press(titled(root, "Coller un thème reçu"));
		Assert.assertEquals("ocean", Palette.theme(p));
		board.setPrimaryClip(ClipData.newPlainText("", text));
		press(titled(root, "Coller un thème reçu"));
		Assert.assertEquals("custom", Palette.theme(p));
		Assert.assertEquals(Shared.Themes.READY_KEY[index("ocean")], p.getInt("cKey", 0));

		// The page made again in the new colors shows the same group.
		android.os.Bundle kept = new android.os.Bundle();
		r.onSaveInstanceState(kept);
		Assert.assertEquals(Shared.Themes.READY_GROUP[index("ocean")], kept.getString("looks"));
		android.widget.EditText field = null;
		for (View e : all(root, android.widget.EditText.class))
			if (Shared.Texts.THEMES_SEARCH.contentEquals(String.valueOf(((TextView) e).getHint()))) field =
				(android.widget.EditText) e;
		field.setText("  PLANÈ");
		Assert.assertEquals("one found, whatever the group", 1, all(root, ThemeTile.class).size());
		field.setText("zzz");
		Assert.assertEquals(0, all(root, ThemeTile.class).size());
		titled(root, Shared.Texts.THEMES_NOT_FOUND);
		field.setText("");
		Assert.assertEquals(count(index("ocean")), all(root, ThemeTile.class).size());
		root.findViewWithTag("").performClick();
		field.setText("planè");
		Assert.assertEquals(1, all(root, ThemeTile.class).size());

		r = org.robolectric.Robolectric.buildActivity(Reglages.class).setup(kept).get();
		r.show(Reglages.THEME);
		root = r.findViewById(android.R.id.content);
		Assert.assertEquals(count(index("ocean")), all(root, ThemeTile.class).size());
		ShadowLooper.idleMainLooper();
		press(titled(root, "Touches"));
		SeekBar hue = null;
		for (View b : all(root, SeekBar.class)) if ("Teinte".contentEquals(b.getContentDescription())) hue = (SeekBar) b;
		android.os.Bundle to = new android.os.Bundle();
		to.putFloat(android.view.accessibility.AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, 300);
		hue.performAccessibilityAction(android.R.id.accessibilityActionSetProgress, to);
		float[] hsv = new float[3];
		Color.colorToHSV(p.getInt("cKey", 0), hsv);
		Assert.assertEquals(300, hsv[0], 3);
		root.measure(
			View.MeasureSpec.makeMeasureSpec(WIDE, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(9000, View.MeasureSpec.EXACTLY)
		);
		root.layout(0, 0, WIDE, 9000);
		shot(root, "page_editor");
	}

	/** The theme of the wallpaper wears the colors Android draws from it, unlike the one that follows the night, and says so. */
	@Test
	public void theWallpaperGivesItsColors() throws Exception {
		open();
		for (String qualifier : new String[] { "+notnight", "+night" }) {
			org.robolectric.RuntimeEnvironment.setQualifiers(qualifier);
			boolean night = Palette.night(k);
			Palette wall = Palette.of(k, "dynamic"),
				system = Palette.of(k, "system");
			Assert.assertEquals(
				k.getColor(night ? android.R.color.system_accent2_900 : android.R.color.system_accent2_100),
				wall.back
			);
			Assert.assertEquals(
				k.getColor(night ? android.R.color.system_accent2_700 : android.R.color.system_accent2_10),
				wall.key
			);
			Assert.assertNotEquals(system.back, wall.back);
			Assert.assertTrue(Palette.contrast(wall.ink, wall.key) >= Shared.Look.CONTRAST_TEXT);
		}
		String said = Shared.Texts.THEMES_WALLPAPER_HINT.replace("{theme}", "Couleurs du fond d’écran");
		Assert.assertTrue(told(said));
	}

	/** An Android that draws no color from the wallpaper says from which one it does. */
	@Test
	@org.robolectric.annotation.Config(sdk = 26)
	public void anOlderAndroidHasNoColorsOfTheWallpaper() throws Exception {
		open();
		Assert.assertTrue(told(Shared.Texts.THEMES_WALLPAPER_OLD.replace("{theme}", "Couleurs du fond d’écran")));
	}

	private boolean told(String text) throws Exception {
		Reglages a = page();
		a.show(Reglages.THEME);
		View root = a.findViewById(android.R.id.content);
		root.measure(
			View.MeasureSpec.makeMeasureSpec(WIDE, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(4000, View.MeasureSpec.EXACTLY)
		);
		root.layout(0, 0, WIDE, 4000);
		shot(root, "page_wallpaper_" + android.os.Build.VERSION.SDK_INT);
		java.util.ArrayList<View> found = new java.util.ArrayList<View>();
		a.getWindow().getDecorView().findViewsWithText(found, text, View.FIND_VIEWS_WITH_TEXT);
		return !found.isEmpty();
	}

	/** Every theme on one sheet, to look at them together. */
	@Test
	public void sheet() throws Exception {
		open();
		List<String> ids = new ArrayList<String>(java.util.Arrays.asList(Palette.READY)),
			names = new ArrayList<String>(java.util.Arrays.asList(Palette.READY_NAMES));
		for (int i = 0; i < Palette.THEMES.length; i++) if (!Palette.THEMES[i].equals("custom")) {
			ids.add(Palette.THEMES[i]);
			names.add(Palette.THEME_NAMES[i]);
		}
		// Its suggestions wait for the words.
		idle();
		chars("bonj");
		Bitmap sheet = null;
		Canvas c = null;
		Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
		ink.setTextSize(20);
		for (int i = 0; i < ids.size(); i++) {
			p.edit().putString("theme", ids.get(i)).commit();
			worn();
			Bitmap b = drawn();
			int high = (b.getHeight() * SMALL) / b.getWidth(),
				step = high + TITLE + GAP;
			if (sheet == null) {
				sheet = Bitmap.createBitmap(
					ACROSS * (SMALL + GAP) + GAP,
					((ids.size() + ACROSS - 1) / ACROSS) * step + GAP,
					Bitmap.Config.ARGB_8888
				);
				c = new Canvas(sheet);
				c.drawColor(0xff808488);
			}
			int x = GAP + (i % ACROSS) * (SMALL + GAP),
				y = GAP + (i / ACROSS) * step;
			ink.setColor(Palette.WHITE);
			c.drawText(names.get(i), x, y + TITLE - 11, ink);
			c.drawBitmap(b, null, new android.graphics.Rect(x, y + TITLE, x + SMALL, y + TITLE + high), ink);
		}
		try (FileOutputStream o = new FileOutputStream("out/shots/themes_sheet.png")) {
			sheet.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
	}
}

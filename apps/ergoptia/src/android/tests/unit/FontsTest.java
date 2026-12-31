package keyboard;

import android.app.Activity;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.*;
import android.graphics.fonts.*;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The letters of the keys follow what the user asked of Android: its font, bold texts, larger ones. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class FontsTest extends Options {

	private Typeface face() throws Exception {
		return (Typeface) g("face");
	}

	/** How high the letter of a key is drawn, in pixels. */
	private int letter() throws Exception {
		Bitmap all = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
		v.draw(new Canvas(all));
		float[] at = at(Board.CHAR, "KeyJ");
		int half = (int) ((float) g("rowH") / 2.6f),
			wide = (int) ((float) g("unit") / 3),
			fill = all.getPixel((int) at[0] - wide, (int) at[1]),
			first = -1,
			last = -1;
		for (int y = (int) at[1] - half; y < at[1] + half; y++) for (int x = (int) at[0] - wide; x < at[0] + wide; x++) if (
			Palette.contrast(fill, all.getPixel(x, y)) > 3
		) {
			if (first < 0) first = y;
			last = y;
		}
		Assert.assertTrue("a letter is there", first >= 0);
		return last - first + 1;
	}

	@Test
	public void theFontOfTheDevice() throws Exception {
		open(1170);
		Assert.assertEquals(Typeface.DEFAULT, face());
		p.edit().putString("font", "monospace").commit();
		settle();
		Assert.assertNotEquals(Typeface.DEFAULT, face());
	}

	@Test
	public void boldTexts() throws Exception {
		open(1170);
		Assert.assertFalse(face().isBold());
		Configuration c = new Configuration(k.getResources().getConfiguration());
		c.fontWeightAdjustment = Configuration.FONT_WEIGHT_ADJUSTMENT_UNDEFINED;
		Assert.assertFalse(Fonts.bold(k.createConfigurationContext(c)));
		k.getResources().getConfiguration().fontWeightAdjustment = 300;
		p.edit().putInt("round", 7).commit();
		settle();
		Assert.assertTrue(face().isBold());
	}

	@Test
	public void largerTexts() throws Exception {
		open(1170);
		int usual = letter();
		RuntimeEnvironment.setFontScale(1.3f);
		start(1170);
		settle();
		int larger = letter();
		Assert.assertTrue(usual + " then " + larger, larger > usual * 1.2f && larger < usual * 1.4f);
		RuntimeEnvironment.setFontScale(2);
		start(1170);
		settle();
		int most = letter();
		Assert.assertTrue(larger + " then " + most, most >= larger && most < (float) g("rowH") * .8f);
	}

	private static float wide(Typeface t, String text) {
		Paint p = new Paint();
		p.setTypeface(t);
		p.setTextSize(100);
		return p.measureText(text);
	}

	/** Each font of the app opens, writes its own way, and leaves to Android what it lacks. */
	@Test
	public void theFontsOfTheApp() throws Exception {
		open(1170);
		Set<Float> widths = new HashSet<Float>();
		widths.add(wide(Typeface.DEFAULT, "Voix ambiguë"));
		for (Fonts.Carried f : Fonts.carried(k)) {
			p.edit().putString("font", f.id).commit();
			settle();
			Assert.assertTrue(f.id + " writes as another", widths.add(wide(face(), "Voix ambiguë")));
			for (String s : new String[] { "★", "я", "ω" }) Assert.assertTrue(f.id + " " + s, wide(face(), s) > 10);
			Assert.assertNotNull(Store.asset(k, "fonts/" + f.id + ".txt"));
		}
		Assert.assertEquals(6, widths.size());
	}

	/** The list in the settings shows each on keys, and takes the one that is touched. */
	@Test
	public void chosenInTheSettings() throws Exception {
		open(1170);
		a = page();
		press(Reglages.STYLE, "Police des touches");
		ListView all = list(dialog().getWindow().getDecorView());
		shot(dialog().getWindow().getDecorView(), "fonts_picker");
		int at = -1;
		for (int i = 0; i < all.getAdapter().getCount(); i++) {
			View line = all.getAdapter().getView(i, null, all);
			Assert.assertNotNull(line.getContentDescription());
			if (line.getContentDescription().toString().startsWith("Luciole, ")) at = i;
			Assert.assertEquals(i == 0, line.isSelected());
		}
		all.performItemClick(null, at, at);
		settle(a);
		Assert.assertEquals("luciole", p.getString("font", ""));
		Assert.assertNotNull(find(a.getWindow().getDecorView(), TextView.class, "Luciole"));
	}

	private static ListView list(View w) {
		if (w instanceof ListView) return (ListView) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			ListView l = list(((ViewGroup) w).getChildAt(i));
			if (l != null) return l;
		}
		return null;
	}

	private void give(byte[] file) throws Exception {
		Uri u = Uri.parse("content://fonts/mine");
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(u, new ByteArrayInputStream(file));
		press(Reglages.STYLE, "Police des touches");
		dialog().getButton(DialogInterface.BUTTON_NEUTRAL).performClick();
		settle(a);
		ShadowActivity shown = Shadows.shadowOf((Activity) a);
		shown.receiveResult(shown.getNextStartedActivityForResult().intent, Activity.RESULT_OK, new Intent().setData(u));
		settle(a);
	}

	/** A file of the user writes the keys; one that is no font changes nothing. */
	@Test
	public void aFileOfTheUser() throws Exception {
		open(1170);
		a = page();
		give("no font".getBytes());
		Assert.assertEquals("sans-serif", p.getString("font", "sans-serif"));
		byte[] font;
		try (InputStream in = k.getAssets().open("fonts/lexend.ttf")) {
			font = in.readAllBytes();
		}
		give(font);
		Assert.assertEquals(Fonts.OWN, p.getString("font", ""));
		Assert.assertNotNull(find(a.getWindow().getDecorView(), TextView.class, "Mon fichier de police"));
		Assert.assertEquals(
			wide(Fonts.family(k, "lexend"), "Voix ambiguë"),
			wide(Fonts.family(k, Fonts.OWN), "Voix ambiguë"),
			.01f
		);
		new File(k.getFilesDir(), "keys-own.ttf").delete();
		Fonts.family(k, "lexend");
		Assert.assertEquals("a font that left", Typeface.DEFAULT, Fonts.family(k, Fonts.OWN));
	}

	/** The fonts of the phone, by the names people know. */
	@Test
	public void theFontsOfThePhone() throws Exception {
		Assert.assertEquals("Noto Serif", Fonts.name("NotoSerif-Regular.ttf"));
		Assert.assertEquals("Samsung One", Fonts.name("SamsungOne-Regular.otf"));
		Assert.assertEquals("Roboto", Fonts.name("Roboto-Regular.ttf"));
		open(1170);
		for (Map.Entry<String, String> f : Fonts.phone().entrySet()) {
			Assert.assertTrue(f.getKey(), wide(Fonts.family(k, f.getValue()), "a") > 0);
			Assert.assertEquals(f.getKey(), Fonts.called(k, f.getValue(), new String[0], new String[0]));
		}
	}

	private static TextView reads(View v, String text) {
		if (v instanceof TextView && text.contentEquals(((TextView) v).getText())) return (TextView) v;
		if (!(v instanceof ViewGroup)) return null;
		for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			TextView t = reads(((ViewGroup) v).getChildAt(i), text);
			if (t != null) return t;
		}
		return null;
	}

	/** The pages take the font of the keys when asked, and get theirs back. */
	@Test
	public void theFontOfThePages() throws Exception {
		open(1170);
		p.edit().putString("font", "lexend").putInt("letterSpace", 12).commit();
		Reglages page = Robolectric.buildActivity(Reglages.class).setup().visible().get();
		View all = page.getWindow().getDecorView();
		page.show(Reglages.STYLE);
		TextView title = reads(all, Reglages.PAGES[Reglages.STYLE]);
		Assert.assertNotNull("the title of the page", title);
		Typeface usual = title.getTypeface();
		p.edit().putBoolean(PageFont.ON, true).commit();
		settle();
		Assert.assertNotEquals(usual, title.getTypeface());
		Assert.assertEquals(.12f, title.getLetterSpacing(), .001f);
		// What a page builds later is written so too.
		page.show(Reglages.STYLE);
		settle();
		TextView line = reads(all, "Police des touches");
		Assert.assertNotNull("the line of the font", line);
		Assert.assertEquals(.12f, line.getLetterSpacing(), .001f);
		p.edit().putBoolean(PageFont.ON, false).commit();
		settle();
		Assert.assertEquals(usual, title.getTypeface());
		Assert.assertEquals(0, line.getLetterSpacing(), 0);
	}

	/** The room between the letters widens a word of the keyboard, and moves no letter alone on its key. */
	@Test
	public void theRoomBetweenLetters() throws Exception {
		open(1170);
		Paint paint = (Paint) g("p");
		Assert.assertEquals(0, paint.getLetterSpacing(), 0);
		p.edit().putInt("letterSpace", 20).commit();
		settle();
		Assert.assertEquals(.2f, paint.getLetterSpacing(), .001f);
	}

	/** The fonts of the phone of these tests: Android gives its own list on a real one. */
	@Implements(SystemFonts.class)
	public static class Phone {

		static final Set<Font> ALL = new LinkedHashSet<>();

		@Implementation
		protected static Set<Font> getAvailableFonts() {
			return ALL;
		}
	}

	private File font(String as, String of) throws Exception {
		File f = new File(k.getFilesDir(), as);
		try (InputStream in = k.getAssets().open("fonts/" + of + ".ttf"); OutputStream out = new FileOutputStream(f)) {
			out.write(in.readAllBytes());
		}
		return f;
	}

	/** Only the upright letters of the usual weight are offered, once each, and the one that is touched is taken. */
	@Test
	@Config(shadows = FontsTest.Phone.class)
	public void aFontOfThePhone() throws Exception {
		open(1170);
		Phone.ALL.clear();
		Assert.assertTrue(Fonts.phone().isEmpty());
		File lexend = font("MyLexend-Regular.ttf", "lexend"),
			broken = font("Broken-Regular.ttf", "lexend");
		Phone.ALL.add(new Font.Builder(lexend).setWeight(400).setSlant(FontStyle.FONT_SLANT_UPRIGHT).build());
		Phone.ALL.add(new Font.Builder(lexend).setWeight(700).setSlant(FontStyle.FONT_SLANT_UPRIGHT).build());
		Phone.ALL.add(new Font.Builder(lexend).setWeight(400).setSlant(FontStyle.FONT_SLANT_ITALIC).build());
		Phone.ALL.add(
			new Font.Builder(font("My-Lexend.ttf", "luciole")).setWeight(400).setSlant(FontStyle.FONT_SLANT_UPRIGHT).build()
		);
		Phone.ALL.add(new Font.Builder(broken).setWeight(400).setSlant(FontStyle.FONT_SLANT_UPRIGHT).build());
		Phone.ALL.add(new Font.Builder(k.getAssets(), "fonts/lexend.ttf").setWeight(400).setSlant(0).build());
		try (OutputStream out = new FileOutputStream(broken)) {
			out.write("no font".getBytes());
		}
		Assert.assertEquals(Collections.singletonMap("My Lexend", Fonts.PHONE + lexend.getPath()), Fonts.phone());
		a = page();
		p.edit().putBoolean("heavy", true).commit();
		press(Reglages.STYLE, "Police des touches");
		dialog().getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle(a);
		ListView all = list(dialog().getWindow().getDecorView());
		Assert.assertEquals(1, all.getCount());
		Assert.assertNotNull(all.getItemAtPosition(0));
		all.performItemClick(null, 0, 0);
		settle(a);
		Assert.assertEquals(Fonts.PHONE + lexend.getPath(), p.getString("font", ""));
		Assert.assertEquals(
			wide(Fonts.family(k, "lexend"), "Voix ambiguë"),
			wide(Fonts.family(k, p.getString("font", "")), "Voix ambiguë"),
			.01f
		);
		Assert.assertEquals("My Lexend", Fonts.called(k, p.getString("font", ""), new String[0], new String[0]));
		Assert.assertEquals(
			"a choice that left",
			"first",
			Fonts.called(k, "gone", new String[] { "a" }, new String[] { "first" })
		);
	}

	/** Where the font of the user cannot be written, the page says so and the keys keep theirs. */
	@Test
	public void aFontThatCannotBeKept() throws Exception {
		open(1170);
		File taken = new File(k.getFilesDir(), "keys-own.ttf");
		Assert.assertTrue(new File(taken, "in").mkdirs());
		try (InputStream in = k.getAssets().open("fonts/lexend.ttf")) {
			Fonts.keep(k, in);
			Assert.fail("kept");
		} catch (IOException e) {
			Assert.assertEquals("fichier non enregistré", e.getMessage());
		}
		Assert.assertFalse(p.contains("font"));
	}

	@Test
	public void lighterTexts() throws Exception {
		open(1170);
		k.getResources().getConfiguration().fontWeightAdjustment = -50;
		Assert.assertFalse(Fonts.bold(k));
	}

	/** A dialog is written as its page, bold where it was, and a sample of a font keeps its own. */
	@Test
	public void theFontOfTheDialogs() throws Exception {
		open(1170);
		p.edit().putString("font", "lexend").putBoolean("heavy", false).putBoolean(PageFont.ON, true).commit();
		a = page();
		PageFont seen = org.robolectric.util.ReflectionHelpers.getField(a, "pageFont");
		TextView plain = new TextView(a),
			none = new TextView(a),
			bold = new TextView(a),
			medium = new TextView(a),
			own = new TextView(a);
		plain.setTypeface(Typeface.DEFAULT);
		none.setTypeface(null);
		bold.setTypeface(Typeface.DEFAULT_BOLD);
		medium.setTypeface(Fonts.medium());
		own.setTypeface(Typeface.MONOSPACE);
		own.setTag(PageFont.OWN);
		LinearLayout l = new LinearLayout(a);
		for (TextView t : new TextView[] { plain, none, bold, medium, own }) l.addView(t);
		l.addView(new View(a));
		android.app.AlertDialog d = new android.app.AlertDialog.Builder(a).setView(l).show();
		seen.onWindowFocusChanged(true);
		settle(a);
		Assert.assertEquals("a page in front looks for no dialog", Typeface.DEFAULT, plain.getTypeface());
		seen.onWindowFocusChanged(false);
		seen.onWindowFocusChanged(false);
		settle(a);
		Typeface face = Fonts.family(k, "lexend");
		Assert.assertEquals(Typeface.create(face, Typeface.NORMAL), plain.getTypeface());
		Assert.assertEquals(Typeface.create(face, Typeface.NORMAL), none.getTypeface());
		Assert.assertEquals(Typeface.create(face, Typeface.BOLD), bold.getTypeface());
		Assert.assertEquals(Typeface.create(face, Typeface.BOLD), medium.getTypeface());
		Assert.assertEquals(Typeface.MONOSPACE, own.getTypeface());
		p.edit().putBoolean("heavy", true).commit();
		settle(a);
		Assert.assertEquals(Typeface.create(face, Typeface.BOLD), plain.getTypeface());
		d.dismiss();
	}
}

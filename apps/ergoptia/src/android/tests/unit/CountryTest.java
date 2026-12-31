package keyboard;

import android.content.SharedPreferences;
import android.graphics.Color;
import android.view.View;
import java.util.Arrays;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What follows the language of the sentence and the country of the user, and the colors and spaces one may ask for. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class CountryTest extends Bench {

	private static final int SENTENCES =
		android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;
	private Predictor p;

	private void open() throws Exception {
		start(1170);
		ready();
		p = (Predictor) f(k, "words");
	}

	private void put(String key, Object value) {
		SharedPreferences.Editor e = Store.prefs(k).edit();
		if (value instanceof Boolean) e.putBoolean(key, (Boolean) value);
		else if (value instanceof Integer) e.putInt(key, (Integer) value);
		else e.putString(key, (String) value);
		e.commit();
		ShadowLooper.idleMainLooper();
	}

	/** The words are read again aside: waits until they answer as they should. */
	private void becomes(String expected, java.util.concurrent.Callable<String> asked) throws Exception {
		for (int i = 0; i < 400 && !java.util.Objects.equals(expected, asked.call()); i++) {
			Thread.sleep(50);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertEquals(expected, asked.call());
	}

	@Test
	public void englishIsWrittenAsInItsCountry() throws Exception {
		open();
		String before = "I think this is their favorit";
		Assert.assertEquals("favorite", p.correct(before, null));
		put(Region.ENGLISH, "gb");
		becomes("favourite", () -> p.correct(before, null));
		Assert.assertNull("what is typed is right in both", p.correct("I think this is their favorite", null));
		Assert.assertEquals("Colour", p.written("Color"));
		Assert.assertEquals("a word that only starts so", "laboratory", p.written("laboratory"));
		put(Region.ENGLISH, "us");
		becomes("Color", () -> p.written("Color"));
	}

	/** The cases both phones answer alike (country_vectors.json, which says how each reads). */
	@Test
	public void eachWordTakesTheSpellingOfTheCountry() throws Exception {
		open();
		org.json.JSONArray cases = new org.json.JSONObject(
			Store.text(new java.io.File(System.getProperty("ergopti.touch"), "country_vectors.json"))
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 6);
		String now = "";
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject one = cases.getJSONObject(i);
			String country = one.getString("country");
			if (!country.equals(now)) {
				put(Region.ENGLISH, (now = country));
				boolean isAmerican = country.equals("us");
				becomes(isAmerican ? "Color" : "Colour", () -> p.written("Color"));
			}
			String answer = one.isNull("answer") ? null : one.getString("answer");
			Assert.assertEquals(one.toString(), answer, p.correct(one.getString("before"), one.optString("next", null)));
		}
	}

	@Test
	public void theCountryOfThePhoneIsTheFirstChoice() throws Exception {
		RuntimeEnvironment.setQualifiers("+en-rAU");
		android.content.Context c = RuntimeEnvironment.getApplication();
		Assert.assertEquals("au", Region.country(c, "en"));
		Assert.assertEquals("", Region.country(c, "de"));
		Assert.assertNotNull(region(c, "en"));
		Assert.assertNull("no country known", region(c, "de"));
		RuntimeEnvironment.setQualifiers("+de-rCH");
		ergopti.dictionary.Letters l = Store.letters(c);
		Assert.assertEquals("Strasse", region(c, "de").write("Straße", l));
		Assert.assertEquals("Haus", region(c, "de").write("Haus", l));
		RuntimeEnvironment.setQualifiers("+de-rDE");
		Assert.assertNull(region(c, "de"));
	}

	/** Canada writes « colour » and « centre » as Britain does, « realize » as the United States. */
	@Test
	public void canadaMixesTheTwoSpellings() throws Exception {
		RuntimeEnvironment.setQualifiers("+en-rCA");
		android.content.Context c = RuntimeEnvironment.getApplication();
		ergopti.dictionary.Letters l = Store.letters(c);
		Region canada = region(c, "en");
		String[][] written = {
			{ "Color", "Colour" },
			{ "favorite", "favourite" },
			{ "center", "centre" },
			{ "traveled", "travelled" },
			{ "paychecks", "paycheques" },
			{ "realize", "realize" },
			{ "analyzed", "analyzed" },
			{ "aluminum", "aluminum" },
			{ "mom", "mom" },
		};
		for (String[] w : written) Assert.assertEquals(w[1], canada.write(w[0], l));
	}

	private static Region region(android.content.Context c, String language) throws Exception {
		return Region.of(c, language, new ergopti.dictionary.Rules(Store.asset(c, "words/context.toml")));
	}

	/** Quebec leaves a space before « : » and « » » alone. */
	@Test
	public void quebecKeepsItsSigns() throws Exception {
		open();
		Assert.assertEquals(Apart.FRENCH, p.apartIn("je crois "));
		put(Region.FRENCH, "ca");
		Assert.assertEquals(Apart.CANADIAN, p.apartIn("je crois "));
		Assert.assertTrue(Apart.takes("!", "je crois ", Apart.CANADIAN));
		Assert.assertFalse(Apart.takes(":", "je crois ", Apart.CANADIAN));
		Assert.assertEquals(0, Extras.tie("je crois ", "!", Apart.CANADIAN));
		Assert.assertEquals('\u00a0', Extras.tie("je crois ", ":", Apart.CANADIAN));
	}

	/** A language whose corrections are only offered keeps what is typed, and the others are still corrected. */
	@Test
	public void eachLanguageIsCorrectedOrNot() throws Exception {
		open();
		field(SENTENCES);
		write("I think they beleive ");
		eq("I think they believe ");
		put(Predictor.FIXES + "en", false);
		becomes("false", () -> "" + p.fixes("I think they "));
		k.f.e.clear();
		write("I think they beleive ");
		eq("I think they beleive ");
		k.f.e.clear();
		write("il faut fiare attention ");
		eq("il faut faire attention ");
	}

	@Test
	public void theSpaceBarTellsTheLanguage() throws Exception {
		open();
		write("I think they ");
		Assert.assertNull("off", g("written"));
		put(KeyboardView.LANGUAGE_CUE, true);
		write("know ");
		Assert.assertEquals("en", g("written"));
		shot(v, "language_cue");
		k.f.e.clear();
		write("je crois ");
		Assert.assertEquals("fr", g("written"));
		field(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
		write("je crois ");
		Assert.assertNull("a password tells nothing", g("written"));
		java.util.Set<Integer> all = new java.util.HashSet<Integer>();
		for (String[] l : Languages.ALL) {
			int color = v.colors.language(l[0]);
			all.add(color);
			Assert.assertTrue(l[1], Palette.contrast(color, v.colors.key) >= Palette.TEXT);
		}
		Assert.assertEquals(Languages.ALL.length, all.size());
	}

	@Test
	public void twoWordsAreOfferedAsOne() throws Exception {
		open();
		Assert.assertEquals("porte-monnaie", p.whole("mon porte monnaie"));
		Assert.assertEquals("Porte-monnaie", p.whole("Porte monnaie"));
		Assert.assertEquals("something", p.whole("some thing"));
		for (String s : new String[] { "monnaie", "", "porte  monnaie", "a way", "l’porte monnaie", "il mange" })
			Assert.assertNull(s, p.whole(s));
		field(SENTENCES);
		write("leur porte monnaie");
		Assert.assertFalse(bar(), bar().contains("porte-monnaie"));
		put(Predictor.WHOLE, true);
		k.f.e.clear();
		write("leur porte monnaie");
		for (Tip t : v.tips)
			if (t.label.equals("porte-monnaie")) {
				t.run();
				break;
			}
		eq("leur porte-monnaie ");
	}

	/** With one language there is nothing to tell apart. */
	@Test
	public void oneLanguageAlone() throws Exception {
		open();
		Assert.assertEquals("en", p.language("I think they "));
		put(Predictor.LANGUAGE + "fr", false);
		becomes(null, () -> p.language("I think they "));
		Assert.assertEquals("no French, no space of its own", "", p.apartIn("I think "));
		Assert.assertTrue(p.fixes("I think they "));
	}

	/** Before the words are read, nothing is told and nothing breaks. */
	@Test
	public void beforeTheWordsAreRead() {
		RuntimeEnvironment.setQualifiers("+fr-rFR");
		Predictor none = new Predictor(RuntimeEnvironment.getApplication());
		Assert.assertNull(none.language("je crois "));
		Assert.assertNull(none.whole("porte monnaie"));
		Assert.assertEquals(Apart.FRENCH, none.apartIn("je crois "));
		Assert.assertEquals(0, none.shortened().length);
	}

	/** « color » is Spanish too: it takes the spelling of Britain in an English sentence only. */
	@Test
	public void aWordOfTwoLanguagesKeepsItsOwn() throws Exception {
		open();
		put(Region.ENGLISH, "gb");
		words(k, "es");
		put(Predictor.LANGUAGE + "es", true);
		becomes("es", () -> p.language("creo que no hay "));
		Assert.assertFalse(p.suggest("creo que no hay colo", 12).contains("colour"));
		Assert.assertFalse(p.suggest("I think they like the colo", 12).contains("color"));
		Assert.assertTrue(p.suggest("I think they like the colo", 12).contains("colour"));
	}

	@Test
	public void theAccentIsThatOfTheApplication() throws Exception {
		int red = 0xffe02020;
		int[] icon = new int[100];
		Arrays.fill(icon, Palette.WHITE);
		Assert.assertEquals("no color", 0, AppColor.main(icon));
		Arrays.fill(icon, 0, 30, red);
		Arrays.fill(icon, 30, 40, 0xff2020e0);
		Arrays.fill(icon, 40, 100, 0x10e0e020);
		Assert.assertEquals(red, AppColor.main(icon));
		open();
		int usual = v.colors.accent;
		Assert.assertEquals("hidden by Android", 0, AppColor.of(k, "org.example.none"));
		Assert.assertEquals(0, AppColor.of(k, ""));
		android.content.pm.PackageInfo info = new android.content.pm.PackageInfo();
		info.packageName = "org.example.red";
		info.applicationInfo = new android.content.pm.ApplicationInfo();
		info.applicationInfo.packageName = info.packageName;
		Shadows.shadowOf(k.getPackageManager()).installPackage(info);
		Shadows.shadowOf(k.getPackageManager()).setApplicationIcon(
			info.packageName,
			new android.graphics.drawable.ColorDrawable(red)
		);
		k.i.packageName = info.packageName;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
		Assert.assertEquals("off", usual, v.colors.accent);
		put(AppColor.ON, true);
		settle();
		Assert.assertEquals(red, v.colors.accent);
		Assert.assertTrue(Palette.contrast(v.colors.accentInk, red) >= Palette.SIGN);
	}

	/** The space left before Backspace writes nothing and erases nothing. */
	@Test
	public void theSpaceBeforeBackspaceDoesNothing() throws Exception {
		open();
		Board.Key full = back();
		float x = full.x,
			w = full.w;
		put(KeyboardView.BACK_GAP, 30);
		settle();
		Board.Key less = back();
		Assert.assertEquals(x + .3f, less.x, .001f);
		Assert.assertEquals(w - .3f, less.w, .001f);
		Assert.assertNull(found(x + .15f, less));
		Assert.assertSame(less, found(less.x + less.w / 2, less));
		Assert.assertNotSame("the key beside it", less, found(x - .5f, less));
		shot(v, "back_gap");
	}

	private Board.Key back() throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == Board.BACK) return q;
		throw new AssertionError("no Backspace");
	}

	private Board.Key found(float x, Board.Key row) throws Exception {
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("find", float.class, float.class);
		m.setAccessible(true);
		return (Board.Key) m.invoke(
			v,
			(Float) g("side") + x * (Float) g("unit"),
			(Float) g("keysTop") + (row.y + row.h / 2) * (Float) g("rowH")
		);
	}
}

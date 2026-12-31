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

/** The suggestions, the corrections and what is learned. */
public class WordsTest extends Bench {

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void words() throws Exception {
		start(1838);
		ready();
		chars("bonj");
		Assert.assertTrue(bar(), bar().contains(":bonjour;"));
		v.tips.get(0).run();
		eq("bonjour ");
		chars("j'etai");
		shot(fr, "words");
		for (Tip t : v.tips)
			if (t.label.equals("étais")) {
				t.run();
				break;
			}
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().matches("bonjour j.étais "));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipKeys() throws Exception {
		start(1170);
		ready();
		for (String s : Shared.Choices.TIP_KEY_ID) {
			Store.prefs(k).edit().putString(KeyboardView.TIP_KEY, s).commit();
			after("ct");
			lay();
			shot(fr, "tipkey_star_" + s);
			after("la maisno");
			lay();
			shot(fr, "tipkey_space_" + s);
			Assert.assertTrue(v.tips.get(0).sure);
			Assert.assertTrue(tipBox(0).right <= tipBox(1).left);
		}
	}

	/** The cursor put back in a word offers what it could be; a corrected word gives back what was typed. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void touchedWord() throws Exception {
		start(1170);
		ready();
		Assert.assertEquals("bonjour toi ", after("bonjourtoi "));

		after("la maison est la");
		k.f.setSelection(6, 6);
		k.onUpdateSelection(0, 0, 6, 6, -1, -1);
		Assert.assertFalse(bar(), v.tips.isEmpty());
		Assert.assertFalse(bar(), bar().contains(":maison;"));
		lay();
		shot(fr, "touched");
		String first = v.tips.get(0).label;
		v.tips.get(0).run();
		eq("la " + first + " est la");

		after("un cote de");
		k.f.setSelection(5, 5);
		k.onUpdateSelection(0, 0, 5, 5, -1, -1);
		// The next word told which one it is; the others stay within reach.
		eq("un côté de");
		Assert.assertTrue(bar(), bar().contains("« cote »;:côte;"));

		after("la maisno est");
		eq("la maison est");
		android.text.style.SuggestionSpan[] marks = k.f.e.getSpans(0, 9, android.text.style.SuggestionSpan.class);
		Assert.assertEquals("maisno", marks[0].getSuggestions()[0]);
		k.f.setSelection(6, 6);
		k.onUpdateSelection(0, 0, 6, 6, -1, -1);
		Assert.assertEquals("« maisno »", v.tips.get(0).label);
		v.tips.get(0).run();
		eq("la maisno est");
	}

	@Test
	public void codes() {
		Assert.assertEquals("1234", Pad.code("1234"));
		Assert.assertEquals("123456", Pad.code("G-123456 est votre code Google"));
		Assert.assertEquals("123456", Pad.code("Code : 123-456"));
		Assert.assertEquals("90210", Pad.code("Code postal 90210."));
		for (String s : new String[] {
			"rien",
			"123",
			"26/12/2026",
			"12:30",
			"06 12 34 56 78 90",
			"1234 ou 5678 9012",
			"3,1415",
		})
			Assert.assertNull(s, Pad.code(s));
		Assert.assertNull(Pad.code(null));
	}

	/** Two fingers on keys that repeat: once both are up, nothing more is erased. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void twoRepeats() throws Exception {
		start(1170);
		k.f.e.append("un texte assez long pour perdre beaucoup de lettres");
		float[] back = at(Board.BACK, null);
		java.lang.reflect.Method down = KeyboardView.class.getDeclaredMethod("down", int.class, float.class, float.class);
		down.setAccessible(true);
		down.invoke(v, 0, back[0], back[1]);
		down.invoke(v, 1, back[0] + 4, back[1]);
		v.stop();
		int left = k.f.e.length();
		ShadowLooper.idleMainLooper(3, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(left, k.f.e.length());
	}

	/** A suggestion tapped while a letter is still held never crashes, and writes the word that was seen or none. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipOverHeldLetter() throws Exception {
		start(1170);
		ready();
		java.lang.reflect.Method down = KeyboardView.class.getDeclaredMethod("down", int.class, float.class, float.class);
		down.setAccessible(true);
		v.shift = 0;
		for (String held : new String[] { "KeyU", "KeyZ", "KeyP" })
			for (int i = 0; i < 4; i++) {
				after("bonjo");
				lay();
				shot(fr, "held");
				if (i >= ((java.util.List<?>) g("tipBoxes")).size()) break;
				RectF box = tipBox(i);
				String seen = v.tips.get(i).label;
				float[] p = at(Board.CHAR, held);
				down.invoke(v, 0, p[0], p[1]);
				down.invoke(v, 1, box.centerX(), box.centerY());
				v.stop();
				String e = k.f.e.toString();
				Assert.assertTrue(held + " " + seen + " " + e, e.startsWith("bonjo") || e.contains(seen));
			}
	}

	/** The bar is full of words, before and after a space, and the emojis stay in reach at its end. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void fullBar() throws Exception {
		start(1170);
		ready();
		// A first word brings the emojis.
		after("chat");
		pictured();
		for (String s : new String[] { "je ", "le chat ", "bon", "je suis tr", "un gr" }) {
			after(s);
			lay();
			shot(fr, "full_" + s.replace(' ', '_'));
			int n = ((java.util.List<?>) g("tipBoxes")).size();
			RectF emoji = (RectF) g("emojiBox");
			Assert.assertTrue(s + n, n >= 3);
			Assert.assertTrue(s, tipBox(n - 1).right <= emoji.left);
			Assert.assertTrue(s + " " + (emoji.left - tipBox(n - 1).right), emoji.left - tipBox(n - 1).right < 60 * 3);
		}
		after("le chat");
		Assert.assertTrue(bar(), bar().contains("🐱") || bar().contains("🐈"));
		for (Tip t : v.tips)
			if (t.left == null && (t.label.equals("🐱") || t.label.equals("🐈"))) {
				t.run();
				Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("le chat "));
				break;
			}
		RectF emoji = (RectF) g("emojiBox");
		after("bon");
		lay();
		ev(0, emoji.centerX(), emoji.centerY());
		ev(1, emoji.centerX(), emoji.centerY());
		Assert.assertNotNull(picker());
	}

	android.graphics.RectF tipBox(int i) throws Exception {
		return (android.graphics.RectF) ((java.util.List<?>) g("tipBoxes")).get(i);
	}

	/** A hotstring says which key writes it, apart from the words; a lone suggestion stands in the middle. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipKinds() throws Exception {
		start(1170);
		ready();
		chars("ct");
		Assert.assertEquals("c'était", v.tips.get(0).label.replace('’', '\''));
		Assert.assertTrue(v.tips.get(0).starred());
		Assert.assertFalse("one more letter comes before the star", v.tips.get(1).starred());
		Assert.assertFalse(v.tips.get(0).sure);
		lay();
		shot(fr, "tip_hotstring");
		for (int i = 1; i < v.tips.size(); i++) if (
			v.tips.get(i).left == null && v.tips.get(i - 1).left != null
		) Assert.assertEquals("the space between two keys, and no more", tipBox(i - 1).right, tipBox(i).left, 1);

		v.tips = new java.util.ArrayList<Tip>(v.tips.subList(0, 1));
		v.invalidate();
		shot(fr, "tip_alone");
		Assert.assertEquals(v.getWidth() / 2f, tipBox(0).centerX(), 1);
		Store.prefs(k)
			.edit()
			.putString(KeyboardView.TIP_PLACE, "left")
			.putBoolean(KeyboardView.TIP_AS_KEYS, false)
			.putInt(KeyboardView.TIP_ROUND, 0)
			.commit();
		ShadowLooper.idleMainLooper();
		v.invalidate();
		shot(fr, "tip_left");
		Assert.assertTrue(tipBox(0).centerX() < v.getWidth() / 3f);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void casing() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("words_fr", false).putBoolean("words_en", false).commit();
		idle();
		tip("ct", "ct★", "c’était");
		tip("Ct", "Ct★", "C’était");
		tip("CT", "CT★", "C’ÉTAIT");
		tip("Bjr", "Bjr★", "Bonjour");
		tip("BJR", "BJR★", "BONJOUR");
		k.f.e.clear();
		k.f.e.append("cT");
		Selection.setSelection(k.f.e, 2);
		k.onUpdateSelection(0, 0, 2, 2, -1, -1);
		Assert.assertFalse(bar(), bar().contains("ct★") || bar().contains("cT★"));
		k.f.e.clear();
		k.f.e.append("CT");
		Selection.setSelection(k.f.e, 2);
		k.onUpdateSelection(0, 0, 2, 2, -1, -1);
		lay();
		shot(fr, "casing");
		Store.prefs(k).edit().putBoolean("tipInput", true).commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "casing_input");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void mail() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("words_fr", false).putBoolean("words_en", false).commit();
		ShadowLooper.idleMainLooper();
		// In a sentence: the capital goes at the @, and no hotstring touches the rest.
		Assert.assertEquals(1, v.shift);
		k.value("E");
		for (String c : "tait".split("")) k.value(c);
		k.value("@");
		eq("etait@");
		lay();
		shot(fr, "mail");
		Assert.assertEquals("etait@gmail.com", v.tips.get(0).label);
		for (String c : "exemple.fr".split("")) k.value(c);
		k.value(" ");
		eq("etait@exemple.fr ");
		Assert.assertEquals("[etait@exemple.fr]", Mails.known(Store.prefs(k)).toString());
		// A capital inside was meant; a mention alone is left as it is.
		k.f.e.clear();
		for (String c : "JeanP@".split("")) k.value(c);
		eq("JeanP@");
		k.f.e.clear();
		k.value("@");
		eq("@");
		// In a field for an address: no capital, no space, the known one offered.
		k.f.e.clear();
		k.i.inputType =
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(0, v.shift);
		Assert.assertEquals("etait@exemple.fr", v.tips.get(0).label);
		v.tips.get(0).run();
		k.value(" ");
		eq("etait@exemple.fr");
		// A field that asks for no learning, then a password: nothing is kept.
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		k.f.e.clear();
		for (String c : "x@exemple.fr".split("")) k.value(c);
		k.onFinishInputView(true);
		Assert.assertEquals(1, Mails.known(Store.prefs(k)).size());
		EditorInfo hint = new EditorInfo();
		hint.inputType = InputType.TYPE_CLASS_TEXT;
		hint.hintText = "Votre e-mail";
		Assert.assertTrue(Mails.field(hint));
		hint.hintText = "Message";
		Assert.assertFalse(Mails.field(hint));
	}

	/** What a long press on a word offers, as on iOS. */
	@Test
	public void aHeldWordIsLearnedOrForgotten() throws Exception {
		start(1170);
		ready();
		org.json.JSONArray cases = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "held_word_vectors.json")
				),
				"UTF-8"
			)
		).getJSONArray("cases");
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			String word = x.getString("word"),
				label = x.getString("offered").equals("typed") ? "« " + word + " »" : word;
			if (x.optBoolean("again")) learn(word);
			Store.prefs(k).edit().putBoolean(Learned.ON, x.getBoolean("learns")).commit();
			k.f.e.clear();
			write(x.getString("offered").equals("typed") || x.optBoolean("again") ? word : word.substring(0, 5));
			if (x.optBoolean("again")) k.back();
			Tip held = null;
			for (Tip t : v.tips) if (t.label.equals(label)) held = t;
			Assert.assertNotNull(x + " in " + bar(), held);
			StringBuilder expected = new StringBuilder();
			for (int j = 0; j < x.getJSONArray("answers").length(); j++) {
				String answer = x.getJSONArray("answers").getString(j);
				expected.append(
					answer.equals("keep") ? ":Garder;" : (answer.equals("learn") ? ":Apprendre « " : ":Oublier « ") + word + " »;"
				);
			}
			Assert.assertEquals(x.toString(), expected.length() > 0, held.held != null);
			if (held.held == null) continue;
			held.held.run();
			Assert.assertEquals(x.toString(), expected.toString(), bar());
			v.tips.get(v.tips.size() - 1).run();
			Assert.assertTrue(x + " in " + bar(), bar().contains(label));
		}
		k.f.e.clear();
		write("bonjuor ");
		eq("bonjuor ");
		Assert.assertTrue(new Learned(k).owns("bonjuor"));
	}

	/** Learns a word from the bar. */
	private void learn(String word) throws Exception {
		Store.prefs(k).edit().putBoolean(Learned.ON, true).commit();
		k.f.e.clear();
		write(word);
		for (Tip t : v.tips) if (t.label.equals("« " + word + " »")) t.held.run();
		Assert.assertEquals("Apprendre « " + word + " »", v.tips.get(0).label);
		v.tips.get(0).run();
		Assert.assertFalse("no correction any more: " + bar(), bar().contains("« "));
	}

	/** A long press on a suggestion asks, then sends the word away for good; the settings give it back. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void suggestionForgotten() throws Exception {
		start(1170);
		ready();
		write("bonj");
		Assert.assertEquals("bonjour", v.tips.get(0).label);
		shot(fr, "forget_before");
		android.graphics.RectF r = new android.graphics.RectF(tipBox(0));
		press(0, r);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(":Oublier « bonjour »;:Garder;", bar());
		eq("bonj");
		shot(fr, "forget");
		press(1, r);
		v.tips.get(1).run();
		Assert.assertTrue(bar(), bar().contains(":bonjour;"));
		// A short press writes it once the finger leaves; it is drawn again by then.
		shot(fr, "forget_kept");
		press(0, r);
		eq("bonj");
		press(1, r);
		eq("bonjour ");
		k.f.e.clear();
		write("bonj");
		v.tips.get(0).held.run();
		v.tips.get(0).run();
		Assert.assertFalse(bar(), bar().contains("bonjour"));
		write("ou bonjour bonjour bonj");
		Assert.assertFalse(bar(), bar().contains(":bonjour;"));
		k.f.e.clear();
		write("bonjuor ");
		eq("bonjuor ");
		Learned l = new Learned(k);
		Assert.assertEquals("[bonjour]", l.banned().toString());
		Assert.assertFalse(l.known().toString(), l.known().contains("bonjour"));
		l.allow("bonjour");
		Assert.assertTrue(new Learned(k).banned().isEmpty());
	}

	private Tip first() {
		return v.tips.isEmpty() ? null : v.tips.get(0);
	}

	/** The bar says first what a key will write, once, and how much of it is typed. */
	private void offers(String key, String word, int stands) throws Exception {
		Assert.assertEquals(bar(), word, first().label);
		Assert.assertEquals(key, first().taker);
		Assert.assertEquals(stands, first().stands);
		int same = 0;
		for (Tip t : v.tips) {
			if (t.label.equals(word)) same++;
			Assert.assertTrue("one key writes one offer", t == first() || !key.equals(" ") || !t.bySpace());
		}
		Assert.assertEquals(bar(), 1, same);
		lay();
		shot(fr, "taken_" + (key.equals(" ") ? "space" : "star"));
	}

	private String said(Tip t) {
		return org.robolectric.util.ReflectionHelpers.callStaticMethod(
			KeyboardView.class,
			"spoken",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(Tip.class, t)
		);
	}

	/** A learned word that is the correction too is offered once, and a tap or its key writes it. */
	@Test
	public void theWordOfAKeyIsOfferedOnce() throws Exception {
		start(1170);
		ready();
		k.learned().add("bonjour", 20);
		for (String how : new String[] { "star", "space" }) {
			String key = how.equals("star") ? Hotstrings.MAGIC : " ";
			Store.prefs(k).edit().putString(Learned.TAKE, how).commit();
			ShadowLooper.idleMainLooper();
			after("un bonjou");
			offers(key, "bonjour", 6);
			Assert.assertEquals(
				how.equals("star") ? "Suggestion : bonjour, touche ★" : "Suggestion, avec Espace : bonjour",
				said(first())
			);
			Assert.assertFalse("the correction is not said again", v.tips.stream().anyMatch(t -> t.sure));
			first().run();
			Assert.assertEquals("un bonjour", k.f.e.toString().trim());
		}
		Assert.assertEquals("un ", after("un "));
		Assert.assertTrue("nothing is typed", first() == null || first().taker == null);
		// Another learned word than the correction: both are offered.
		k.learned().add("bonjouxel", 40);
		after("un bonjou");
		offers(" ", "bonjouxel", 6);
		Assert.assertTrue(bar(), v.tips.stream().anyMatch(t -> t.label.equals("bonjour")));
		// Left alone, the text changes only for the star, which is asked for.
		v.quiet = true;
		after("un bonjou");
		Assert.assertTrue(bar(), v.tips.stream().noneMatch(Tip::bySpace));
		Assert.assertEquals("un bonjou ", after("un bonjou "));
		Store.prefs(k).edit().putString(Learned.TAKE, "star").commit();
		ShadowLooper.idleMainLooper();
		after("un bonjou");
		offers(Hotstrings.MAGIC, "bonjouxel", 6);
		v.quiet = false;
		// A hotstring of that key comes before the learned word.
		k.learned().add("bjrolax", 40);
		after("bjr");
		Assert.assertTrue(bar(), first().starred() && first().taker == null);
		Assert.assertTrue(bar(), v.tips.stream().noneMatch(t -> t.taker != null));
	}

	/** What an offer shows of the letters typed, as the other phone shows it (offer_vectors.json). */
	@Test
	public void anOfferShowsWhatItsKeyAdds() throws Exception {
		java.nio.file.Path file = java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "offer_vectors.json");
		org.json.JSONArray all = new org.json.JSONObject(
			new String(java.nio.file.Files.readAllBytes(file), "UTF-8")
		).getJSONArray("cases");
		Assert.assertTrue(all.length() > 10);
		for (int i = 0; i < all.length(); i++) {
			org.json.JSONObject x = all.getJSONObject(i);
			String word = x.getString("word");
			int at = Tip.stands(word, x.getString("typed"));
			Assert.assertEquals(x.getString("stands"), word.substring(0, at));
			Assert.assertEquals(x.getString("left"), word.substring(at));
		}
		for (int ink : new int[] { Palette.WHITE, Palette.BLACK })
			for (int back : new int[] { 0xff202020, 0xfff0f0f0, 0xff102a60 }) {
				int read = Palette.readable(ink, back, Palette.TEXT);
				Assert.assertTrue(Palette.contrast(Palette.added(read, back), back) >= Palette.TEXT);
			}
	}

	/** The last offers and the long names give way as on the other phone (room_vectors.json). */
	@Test
	public void theLastOffersAndTheLongNamesGiveWay() throws Exception {
		java.nio.file.Path file = java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "room_vectors.json");
		org.json.JSONObject all = new org.json.JSONObject(new String(java.nio.file.Files.readAllBytes(file), "UTF-8"));
		org.json.JSONArray offers = all.getJSONArray("offers"),
			names = all.getJSONArray("names");
		Assert.assertTrue(offers.length() > 8 && names.length() > 3);
		for (int i = 0; i < offers.length(); i++) {
			org.json.JSONObject x = offers.getJSONObject(i);
			float[] natural = floats(x.getJSONArray("natural"));
			boolean[] whole = new boolean[natural.length];
			org.json.JSONArray places = x.optJSONArray("whole");
			for (int j = 0; places != null && j < places.length(); j++) whole[places.getInt(j)] = true;
			float[] seen = new float[natural.length];
			int count = Tip.share(
				natural,
				whole,
				Math.min(natural.length, Shared.Tuning.KEYBOARD_SHOWN),
				(float) x.getDouble("room"),
				(float) x.getDouble("gap"),
				Shared.Tuning.BAR_LEAST_OFFER,
				seen
			);
			Assert.assertArrayEquals(
				x.toString(),
				floats(x.getJSONArray("widths")),
				java.util.Arrays.copyOf(seen, count),
				.001f
			);
		}
		for (int i = 0; i < names.length(); i++) {
			org.json.JSONObject x = names.getJSONObject(i);
			boolean read = Tip.reads((float) x.getDouble("width"), (float) x.getDouble("room"));
			Assert.assertEquals(x.toString(), x.getBoolean("written"), read);
		}
	}

	private static float[] floats(org.json.JSONArray given) throws Exception {
		float[] all = new float[given.length()];
		for (int i = 0; i < all.length; i++) all[i] = (float) given.getDouble(i);
		return all;
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void learned() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("caps", false)
			.commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		write("le Zorblax vert, ");
		write("un zorb");
		Assert.assertEquals("", bar());
		write("i et le Zorblax vert ");
		write("zor");
		Assert.assertTrue(bar(), bar().contains(":Zorblax;"));
		lay();
		shot(fr, "learned");
		v.tips.get(0).run();
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith("vert Zorblax "));
		Assert.assertTrue(bar(), bar().contains(":vert;"));
		// Kept on the phone, and forgotten on demand.
		k.onFinishInputView(true);
		Assert.assertEquals("[Zorblax, vert]", new Learned(k).known().toString());
		// ★ ends the word only when asked to; Backspace gives back what was typed.
		k.f.e.clear();
		write("zor★");
		eq("zorr");
		k.f.e.clear();
		write("zor");
		Assert.assertNull("only a tap writes it", first().taker);
		Store.prefs(k).edit().putString(Learned.TAKE, "star").commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		write("zor");
		offers("★", "Zorblax", 3);
		first().run();
		eq("Zorblax ");
		k.f.e.clear();
		write("zor★");
		eq("Zorblax ");
		k.back();
		eq("Zorblax");
		k.back();
		eq("zor");
		Store.prefs(k).edit().putString(Learned.TAKE, "space").commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		write("zor");
		offers(" ", "Zorblax", 3);
		write(" vert");
		Assert.assertFalse("Space leaves a whole word alone", first() != null && first().bySpace());
		write(" ");
		eq("Zorblax vert ");
		// With the text left alone, Space writes a space and says so; « ★ » is asked for, and still works.
		k.act(KeyboardView.QUIET);
		k.f.e.clear();
		write("zorb");
		Assert.assertFalse(bar(), first() != null && first().bySpace());
		write(" ");
		eq("zorb ");
		Store.prefs(k).edit().putString(Learned.TAKE, "star").commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		write("zorb★");
		// No space is added then.
		eq("Zorblax");
		k.act(KeyboardView.QUIET);
		// Codes, passwords and fields without learning teach nothing.
		k.f.e.clear();
		write("abc123 abc123 abc123 ");
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		write("secretix secretix secretix ");
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		write("discret discret discret ");
		k.onFinishInputView(true);
		Assert.assertEquals(2, new Learned(k).known().size());
		new Learned(k).forget("Zorblax");
		Assert.assertEquals("[vert]", new Learned(k).known().toString());
		Learned.clear(k);
		Assert.assertEquals(0, new Learned(k).known().size());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void barWhileTyping() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString(KeyboardView.TIP_PLACE, "left").putBoolean(KeyboardView.MORE_STAYS, true).commit();
		chars("bjr");
		shot(fr, "bar_typing");
		Assert.assertTrue(((RectF) g("nameBox")).isEmpty());
		RectF first = (RectF) ((java.util.List) g("tipBoxes")).get(0);
		Assert.assertTrue(first.left < ((RectF) g("hideBox")).right + 60 * 3);
		RectF more = (RectF) g("moreBox");
		ev(0, more.centerX(), more.centerY());
		ev(1, more.centerX(), more.centerY());
		shot(fr, "bar_more");
		Assert.assertFalse(((RectF) g("nameBox")).isEmpty());
		Assert.assertFalse(((java.util.List) g("toolBoxes")).isEmpty());
		k.value("★");
		shot(fr, "x");
		eq("bonjour ");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void correction() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).commit();
		ready();
		Assert.assertEquals("la maison ", after("la maisno "));
		Assert.assertEquals("la maison, ", after("la maisno, "));
		Assert.assertEquals("Bonjour ", after("Bonjuor "));
		Assert.assertEquals("l’appeler ", after("l’apeler "));
		// Real words, English ones, names, codes and addresses stay.
		for (String s : new String[] {
			"la maison ",
			"the ",
			"avec Maisno ",
			"x.maisno ",
			"maisno2 ",
			"chein ",
			"bonj ",
			"cœur ",
		})
			Assert.assertEquals(s, after(s));

		Assert.assertEquals("cœur ", after("cœru "));

		// The bar shows what Space will write, then a way to keep what was typed.
		after("la maisno");
		Assert.assertEquals("maison", v.tips.get(0).label);
		Assert.assertTrue(v.tips.get(0).sure);
		Assert.assertEquals("« maisno »", v.tips.get(1).label);
		lay();
		shot(fr, "correction");
		v.tips.get(1).run();
		eq("la maisno ");
		Assert.assertEquals("la maisno ", after("la maisno "));

		// Backspace gives back what was typed, and the word is then left alone.
		after("un bonjuor ");
		eq("un bonjour ");
		k.back();
		eq("un bonjuor ");
		Assert.assertEquals("un bonjuor ", after("un bonjuor "));

		// The words before settle a doubt; without them it is only offered.
		Assert.assertEquals("un chien ", after("un chein "));
		after("chein");
		Assert.assertTrue(bar(), bar().contains(":chien;"));
		Assert.assertFalse(v.tips.get(0).sure);

		p.edit().putString(Clavier.CORRECT, "offer").commit();
		Assert.assertEquals("recevior ", after("recevior "));
		after("recevior");
		Assert.assertTrue(bar(), bar().contains(":recevoir;"));
		p.edit().putString(Clavier.CORRECT, "off").commit();
		after("recevior");
		Assert.assertFalse(bar(), bar().contains(":recevoir;"));
		p.edit().remove(Clavier.CORRECT).commit();

		// A layout for a language without a dictionary, and a field that asks for no correction.
		k.i.inputType |= InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
		k.onStartInput(k.i, false);
		Assert.assertEquals("recevior ", after("recevior "));
	}

	/** A word typed without its accents gets them from Space, in the language of the sentence. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void accents() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		for (String[] g : new String[][] {
			{ "Ma regle ", "Ma règle " },
			{ "il a concu ", "il a conçu " },
			{ "voila ", "voilà " },
			{ "je vais au cafe ", "je vais au café " },
			{ "la meme ", "la même " },
			{ "I went to the cafe ", "I went to the cafe " },
			{ "see you tomorow ", "see you tomorrow " },
			{ "il parle ", "il parle " },
		})
			Assert.assertEquals(g[1], after(g[0]));
		after("Ma regle");
		Assert.assertEquals("règle", v.tips.get(0).label);
		Assert.assertTrue(v.tips.get(0).sure);
		// Learned bare while nothing corrected it: still a word without its accents, until the user takes it back.
		Store.prefs(k).edit().putString(Clavier.CORRECT, "offer").commit();
		for (int i = 0; i < 3; i++) after("Ma regle ");
		Store.prefs(k).edit().remove(Clavier.CORRECT).commit();
		Assert.assertEquals("Ma règle ", after("Ma regle "));
		k.back();
		eq("Ma regle ");
		k.onStartInput(k.i, false);
		Assert.assertEquals("Ma regle ", after("Ma regle "));
	}

	/** The languages of the phone and English, until the user chooses. */
	@Test
	public void languages() throws Exception {
		start(1170);
		Assert.assertTrue(Predictor.uses(k, "fr") && Predictor.uses(k, "en"));
		Store.prefs(k)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "fr", false)
			.commit();
		Assert.assertFalse(Predictor.uses(k, "fr"));
		org.robolectric.RuntimeEnvironment.setQualifiers("+de");
		Assert.assertFalse(Predictor.usual(org.robolectric.RuntimeEnvironment.getApplication(), "fr"));
		Assert.assertTrue(Predictor.usual(org.robolectric.RuntimeEnvironment.getApplication(), "en"));
	}

	/** Coarse words are words like any other, until the user hides them; typed, they stay. */
	@Test
	public void coarseWordsAreHiddenOnRequest() throws Exception {
		start(1170);
		ready();
		Predictor p = (Predictor) f(k, "words");
		Assert.assertTrue(p.suggest("oh puta", 8).toString(), p.suggest("oh puta", 8).contains("putain"));
		Assert.assertEquals("putain", p.correct("oh putian", "il"));
		words(k, "es");
		Store.prefs(k)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		Store.prefs(k).edit().putBoolean(Predictor.MILD, true).commit();
		for (int i = 0; i < 400 && p.suggest("oh puta", 8).contains("putain"); i++) {
			Thread.sleep(50);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertTrue("an everyday word in Spanish", p.suggest("voy co", 8).contains("con"));
		Assert.assertFalse(p.suggest("oh puta", 8).toString(), p.suggest("oh puta", 8).contains("putain"));
		Assert.assertNull("typed as it is, it stays", p.correct("oh putain", " "));
	}

	/** « qu » by itself, on every layout, from the shared hotstrings; its family stays off. */
	@Test
	public void quByItself() throws Exception {
		start(1170);
		chars("qe qi qo ,a");
		eq("que qui quo ,a");
		chars(" que");
		eq("que qui quo ,a que");
		Store.prefs(k).edit().putBoolean("family_distances_reduction.qu", false).commit();
		ShadowLooper.idleMainLooper();
		chars(" qa");
		eq("que qui quo ,a que qa");
	}

	/** The next words follow the sentence, and nothing takes the place of the buttons before the first word. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void nextWords() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		Assert.assertEquals("", bar());
		after("je ne sais ");
		Assert.assertTrue(bar(), bar().contains(":pas;"));
		lay();
		shot(fr, "next_words");
		v.tips.get(0).run();
		eq("je ne sais pas ");
		after("j'ai mal au cœ");
		Assert.assertFalse(bar(), bar().contains(":cours;") || bar().contains(":ce;"));
		Store.prefs(k).edit().putBoolean(Learned.NEXT, false).commit();
		after("je ne sais ");
		Assert.assertEquals("", bar());
	}

	/** Training: a word typed in full recalls its hotstring, not one that a hotstring wrote. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void lessons() throws Exception {
		start(1170);
		ready();
		write("bonjour ");
		Assert.assertFalse("Off until asked for", bar().contains("b★"));
		Store.prefs(k).edit().putBoolean(Lessons.ON, true).putString("mine", "ctd★ = comme tu dis\n").commit();
		settle();
		k.f.e.clear();
		write("Bonjour ");
		Assert.assertTrue(bar(), bar().startsWith(":b★ → bonjour  −5;"));
		lay();
		shot(fr, "lessons");
		write("l");
		Assert.assertFalse(bar(), bar().contains("b★"));
		k.f.e.clear();
		write("bjr★ ");
		eq("bonjour ");
		Assert.assertFalse(bar(), bar().contains("b★"));
		write("comme tu dis,");
		Assert.assertTrue(bar(), bar().startsWith(":ctd★ → comme tu dis  −8;"));
		write(" le chat ");
		Assert.assertFalse(bar(), bar().contains("★"));
	}

	/** The codes that Android offers take the bar, in our colors, and leave it at a touch of the cross. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void codesOfAndroid() throws Exception {
		start(1170);
		android.view.inputmethod.InlineSuggestionsRequest q = k.onCreateInlineSuggestionsRequest(new android.os.Bundle());
		android.widget.inline.InlinePresentationSpec one = q.getInlinePresentationSpecs().get(0);
		Assert.assertTrue(one.getMaxSize().getHeight() <= v.bar);
		android.os.Bundle style = one.getStyle();
		String version = style.getStringArrayList("androidx.autofill.inline.ui.version:key").get(0);
		android.os.Bundle all = style.getBundle(version);
		Assert.assertTrue(all.getBoolean("style_v1"));
		int ink = all.getBundle("title_style").getInt("text_color");
		Assert.assertTrue(Palette.contrast(ink, v.colors.key) >= Palette.TEXT);
		Autofills a = new Autofills(k);
		for (String code : new String[] { "482 913", "Mot de passe" }) {
			TextView t = new TextView(k);
			t.setText(code);
			t.setTextColor(ink);
			t.setGravity(17);
			t.setBackground(k.getDrawable(R.drawable.chip));
			t.getBackground().setTint(v.colors.key);
			a.add(t, fr, v);
		}
		lay();
		shot(fr, "codes");
		Assert.assertNotNull(says(fr, "482 913"));
		named(fr, "Revenir aux suggestions du clavier").performClick();
		Assert.assertNull(says(fr, "482 913"));
		Store.prefs(k).edit().putBoolean(Autofills.ON, false).commit();
		Assert.assertNull(k.onCreateInlineSuggestionsRequest(new android.os.Bundle()));
	}

	/** A long press learns one word that nobody has yet, once the words of the user are read. */
	@Test
	public void whatALongPressMayLearn() throws Exception {
		start(1170);
		ready();
		Assert.assertTrue(learnable("zorblax"));
		Assert.assertFalse("two words", learnable("zorblax plouf"));
		// Those of the applications, read on another thread, would take the place of this one.
		Store.prefs(k).edit().putBoolean(Names.APPS, false).commit();
		Names n = new Names();
		n.add("Zorblax");
		((Names.Reader) f(k, "named")).ended(null, n);
		Assert.assertFalse("a contact", learnable("Zorblax"));
		Object read = f(k, "learnedWords");
		// Only the drawing does not wait for them: a key does.
		org.robolectric.util.ReflectionHelpers.setField(k, "showing", true);
		org.robolectric.util.ReflectionHelpers.setField(
			k,
			"learnedWords",
			new java.util.concurrent.FutureTask<Learned>(() -> null)
		);
		try {
			Assert.assertFalse("not read yet", learnable("plouf"));
		} finally {
			// The keyboard waits for them when it goes.
			org.robolectric.util.ReflectionHelpers.setField(k, "learnedWords", read);
			org.robolectric.util.ReflectionHelpers.setField(k, "showing", false);
		}
	}

	private boolean learnable(String word) {
		return org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			k,
			"learnable",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, word)
		);
	}
}

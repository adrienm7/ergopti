package keyboard;

import android.content.SharedPreferences;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Random;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** The bar over the keys: its buttons at the same distance, and as many words as it can hold. */
public class BarTest extends Bench {

	private static final Object[][] SCREENS = {
		{ "w390dp-h860dp-night-480dpi", 1170, "folded" },
		{ "w840dp-h900dp-notnight-xhdpi", 1680, "unfolded" },
	};

	private float dp;

	private void open(Object[] screen) throws Exception {
		RuntimeEnvironment.setQualifiers("+" + screen[0]);
		Store.prefs(RuntimeEnvironment.getApplication()).edit().clear().commit();
		start((Integer) screen[1]);
		ready();
		dp = v.getResources().getDisplayMetrics().density;
	}

	private RectF box(String name) throws Exception {
		return (RectF) g(name);
	}

	@SuppressWarnings("unchecked")
	private List<RectF> boxes(String name) throws Exception {
		return (List<RectF>) g(name);
	}

	private void settled() throws Exception {
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		lay();
	}

	/** Whatever buttons are there, the same room parts two of them and stands at both ends. */
	@Test
	public void theButtonsAreAtTheSameDistance() throws Exception {
		Random random = new Random(1);
		for (Object[] screen : SCREENS) {
			open(screen);
			k.f.e.clear();
			for (int i = 0; i < 80; i++) {
				SharedPreferences.Editor e = Store.prefs(k).edit();
				StringBuilder said = new StringBuilder((String) screen[2]);
				for (int t = 0; t < KeyboardView.TOOLS.length; t++) {
					boolean on = i == 0 ? KeyboardView.TOOLS_ON.contains(t) : i == 1 || random.nextBoolean();
					e.putBoolean("tool" + t, on);
					if (on) said.append(' ').append(t);
				}
				boolean named = i < 2 || random.nextBoolean(),
					geared = i < 2 || random.nextBoolean();
				e.putBoolean("barName", named).putBoolean("barGear", geared).commit();
				v.signs = i < 2 || random.nextBoolean();
				settled();
				v.tips = new ArrayList<Tip>();
				shot(fr, i < 2 ? "row_" + screen[2] + (i == 0 ? "" : "_all") : "x");
				List<Float> at = new ArrayList<Float>();
				for (RectF r : boxes("toolBoxes")) at.add(r.centerX());
				for (String name : new String[] { "gearBox", "worldBox" })
					if (!box(name).isEmpty()) at.add(box(name).centerX());
				Collections.sort(at);
				if (at.isEmpty()) continue;
				float icon = 23 * dp,
					from = (float) g("restFrom"),
					room = at.get(0) - icon / 2 - from;
				Assert.assertTrue(said + ": wide enough for a finger", at.size() == 1 || at.get(1) - at.get(0) >= 40 * dp - 1);
				for (int j = 1; j < at.size(); j++) Assert.assertEquals(
					said + " " + j,
					room,
					at.get(j) - at.get(j - 1) - icon,
					dp
				);
				Assert.assertEquals(said + ": the end", room, (float) g("restTo") - at.get(at.size() - 1) - icon / 2, dp);
				RectF hide = box("hideBox");
				if (!hide.isEmpty()) Assert.assertEquals((float) g("barFrom"), hide.left, 1);
				if (named) Assert.assertEquals((float) g("barTo"), box("nameBox").right, 1);
			}
		}
	}

	private void margins(String said, float across, float over) throws Exception {
		List<RectF> pills = boxes("pills");
		@SuppressWarnings("unchecked")
		List<Tip> drawn = (List<Tip>) g("drawn");
		Assert.assertTrue(said, pills.size() >= 3);
		android.graphics.Paint pen = new android.graphics.Paint();
		pen.setTypeface((android.graphics.Typeface) g("face"));
		pen.setTextSize(14 * dp);
		android.graphics.Rect ink = new android.graphics.Rect();
		pen.getTextBounds("lÉp", 0, 3, ink);
		for (int i = 0; i < pills.size(); i++) {
			Tip t = drawn.get(i);
			RectF r = pills.get(i);
			Assert.assertEquals(said + ": over and under", ink.height() + 2 * over, r.height(), 1);
			if (i > 0) Assert.assertEquals(said + ": between two", across, r.left - pills.get(i - 1).right, 1);
			if (t.sure || t.left != null || EmojiStyle.is(t.label)) continue;
			Assert.assertEquals(said + " " + t.label, pen.measureText(t.label) + 2 * across, r.width(), 1);
		}
	}

	/** Each word has the space between two keys around it, and follows it; a value of the user's own wins. */
	@Test
	public void theWordsHaveTheMarginsOfTheKeys() throws Exception {
		for (Object[] screen : SCREENS) {
			open(screen);
			after("je v");
			settled();
			shot(fr, "words_" + screen[2]);
			for (String theme : new String[] { "light", "dark" }) {
				set("theme", theme);
				shot(fr, "words_" + screen[2] + "_" + theme);
			}
			margins("usual", Shared.Defaults.SPACE * dp, Shared.Defaults.LINES * dp);
			int before = boxes("pills").size();
			Store.prefs(k).edit().putInt("space", 8).putInt("lines", 6).commit();
			settled();
			shot(fr, "words_" + screen[2] + "_apart");
			margins("keys further apart", 8 * dp, 6 * dp);
			Assert.assertTrue(boxes("pills").size() <= before);
			Store.prefs(k).edit().putBoolean(KeyboardView.TIP_GAP_AS_KEYS, false).putInt(KeyboardView.TIP_GAP, 2).commit();
			settled();
			shot(fr, "words_" + screen[2] + "_own");
			margins("its own", 2 * dp, 2 * dp);
		}
	}

	/**
	 * The usual buttons fit an everyday phone, beside the layout, the globe and the settings; what leaves the text alone
	 * gives way, and so do the modes, which a long press on the key of the signs opens too.
	 */
	@Test
	public void noUsualButtonIsLostOnAPhone() throws Exception {
		for (Object[] screen : new Object[][] {
			{ "w411dp-h914dp-port-420dpi", 1080, true },
			{ "w390dp-h844dp-port-480dpi", 1170, false },
		}) {
			open(screen);
			v.signs = (Boolean) screen[2];
			k.f.e.clear();
			settled();
			shot(fr, "bar_yields_" + screen[1]);
			Assert.assertTrue(box("quietBox").isEmpty());
			@SuppressWarnings("unchecked")
			List<Integer> tools = (List<Integer>) g("tools");
			Assert.assertTrue(tools.toString(), tools.contains(KeyboardView.EDIT_TOOL));
			Assert.assertFalse(tools.toString(), tools.contains(KeyboardView.STAND_TOOL));
			Assert.assertEquals(screen[2], !box("worldBox").isEmpty());
			for (RectF r : boxes("toolBoxes")) Assert.assertTrue(r.width() >= 40 * dp && r.height() >= 38 * dp);
			k.act(KeyboardView.QUIET);
			settled();
			shot(fr, "bar_yields_on_" + screen[1]);
			Assert.assertFalse("once on, it stays to be turned off", box("quietBox").isEmpty());
		}
	}

	/** A finger has the whole height of the bar for a word, and no point between two of them is lost. */
	@Test
	public void aFingerHasTheWholeHeight() throws Exception {
		open(SCREENS[0]);
		after("je v");
		settled();
		shot(fr, "x");
		List<RectF> touch = boxes("tipBoxes");
		for (int i = 0; i < touch.size(); i++) {
			Assert.assertTrue(touch.get(i).height() >= 38 * dp);
			if (i > 0) Assert.assertEquals(touch.get(i - 1).right, touch.get(i).left, 1);
		}
	}

	/** While a word is written the bar is for words and the emojis; its buttons come back after a space, or by a swipe. */
	@Test
	public void theToolsLeaveTheBarToTheWords() throws Exception {
		for (Object[] screen : SCREENS) {
			open(screen);
			after("je v");
			settled();
			shot(fr, "x");
			Assert.assertTrue("no button of the tools", box("moreBox").isEmpty());
			Assert.assertEquals("the emojis, narrow", (23 + 2 * Shared.Defaults.SPACE) * dp, box("emojiBox").width(), 1);
			Assert.assertEquals(
				"words right after the button that hides",
				(float) g("restFrom"),
				boxes("pills").get(0).left,
				1
			);
			Assert.assertEquals(box("hideBox").right + 5 * dp, (float) g("restFrom"), 1);
			String text = k.f.e.toString();
			RectF word = boxes("tipBoxes").get(1);
			ev(0, word.centerX(), word.centerY());
			ev(2, word.centerX() + 40 * dp, word.centerY());
			ev(1, word.centerX() + 40 * dp, word.centerY());
			shot(fr, "swept_" + screen[2]);
			eq(text);
			Assert.assertFalse("the buttons are there", boxes("toolBoxes").isEmpty());
			chars("o");
			settled();
			shot(fr, "x");
			// A second swipe before the bar is drawn again puts them away.
			word = boxes("tipBoxes").get(1);
			for (boolean shows : new boolean[] { true, false }) {
				ev(0, word.centerX(), word.centerY());
				ev(2, word.centerX() + 40 * dp, word.centerY());
				ev(1, word.centerX() + 40 * dp, word.centerY());
				Assert.assertEquals(shows, g("shownTools"));
			}
			settled();
			shot(fr, "x");
			Assert.assertTrue("a key gives the bar back to the words", boxes("toolBoxes").isEmpty());
			after("je veux ");
			settled();
			shot(fr, "words_" + screen[2] + "_space");
			Assert.assertFalse("after a space", box("moreBox").isEmpty());
			Store.prefs(k)
				.edit()
				.putBoolean(KeyboardView.MORE_STAYS, true)
				.putBoolean(KeyboardView.EMOJI_STAYS, false)
				.commit();
			after("je v");
			settled();
			shot(fr, "x");
			Assert.assertFalse("who wants it keeps it", box("moreBox").isEmpty());
			Assert.assertTrue(box("emojiBox").isEmpty());
		}
	}

	/** Who keeps the buttons while typing has them at the end, beside the words. */
	@Test
	public void theButtonsMayStayBesideTheWords() throws Exception {
		for (Object[] screen : SCREENS) {
			open(screen);
			v.signs = true;
			Store.prefs(k).edit().putBoolean("barStay", true).commit();
			for (String look : new String[] { "bare", "outline", "keys" }) {
				Store.prefs(k).edit().putString("look", look).commit();
				after("je v");
				settled();
				shot(fr, "stay_" + screen[2]);
				List<RectF> pills = boxes("pills");
				Assert.assertFalse(pills.isEmpty());
				Assert.assertTrue(pills.get(pills.size() - 1).right <= box("worldBox").left);
				Assert.assertTrue(box("worldBox").right <= box("gearBox").left);
				Assert.assertTrue(box("gearBox").right <= box("nameBox").left);
				Assert.assertTrue(box("hideBox").right <= pills.get(0).left);
			}
		}
	}

	/** « merci » offers one emoji, after the words, that no word pushes out of the bar. */
	@Test
	public void theEmojiOfTheWordComesLast() throws Exception {
		for (Object[] screen : SCREENS) {
			open(screen);
			// The first word that may name one has them read; the bar then answers the same text again.
			after("merci");
			pictured();
			settled();
			shot(fr, "words_" + screen[2] + "_emoji");
			@SuppressWarnings("unchecked")
			List<Tip> drawn = (List<Tip>) g("drawn");
			int emojis = 0;
			for (Tip t : drawn) if (EmojiStyle.is(t.label)) emojis++;
			Assert.assertEquals(1, emojis);
			Tip last = drawn.get(drawn.size() - 1);
			Assert.assertTrue(last.label, EmojiStyle.is(last.label));
			last.run();
			eq("merci " + last.label + " ");
			after("merci ");
			settled();
			shot(fr, "words_" + screen[2] + "_after");
			@SuppressWarnings("unchecked")
			List<Tip> beside = (List<Tip>) g("drawn");
			Assert.assertTrue("the words come first: " + bar(), beside.size() > 1 && !EmojiStyle.is(beside.get(0).label));
			Assert.assertTrue(EmojiStyle.is(beside.get(beside.size() - 1).label));
			Assert.assertTrue(boxes("pills").get(beside.size() - 1).right <= box("emojiBox").left);
			Store.prefs(k).edit().putBoolean(Clavier.EMOJI_TIPS, false).commit();
			after("merci");
			settled();
			shot(fr, "x");
			for (Tip t : v.tips) Assert.assertFalse(t.label, EmojiStyle.is(t.label));
		}
	}
}

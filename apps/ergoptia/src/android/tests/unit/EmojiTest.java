package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The page of emojis. */
public class EmojiTest extends Bench {

	@Test
	public void emojiList() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		int emojis = 0,
			tones = 0;
		for (Emoji.Group g : l.groups)
			for (Emoji e : g.emojis) {
				emojis++;
				tones += Math.max(0, l.tones(e).size() - 1);
			}
		Assert.assertEquals("fully-qualified emojis of Unicode 18.0", 3963, emojis + tones);
		Assert.assertEquals(9, l.groups.size());
		for (String s : EmojiUses.USUAL.split(" ")) Assert.assertNotNull(s, l.get(s));
		Assert.assertEquals("pouce vers le haut, peau foncée", l.get("👍").named("👍🏿"));
		Assert.assertEquals(26, l.tones(l.get("👫")).size());
		Assert.assertTrue(l.tones(l.get("❤️")).isEmpty());
	}

	@Test
	public void emojiSearch() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		for (String s : new String[] {
			"cœur",
			"COEUR",
			" heart",
			"Herz",
			"corazón",
			"corazon",
			"cuore",
			"coração",
			"hart",
		})
			Assert.assertEquals(s, "❤️", first(l, s));
		Assert.assertEquals("🔥", first(l, "feu"));
		Assert.assertEquals("🇫🇷", first(l, "drapeau fra"));
		Assert.assertEquals("🪋", first(l, "météorite"));
		Assert.assertEquals("a synonym", "😂", first(l, "lol"));
		Assert.assertNull(first(l, "heart zzz"));
		Assert.assertNull(first(l, " !"));
		EmojiUses u = new EmojiUses(Store.prefs(k));
		u.use("💙");
		Assert.assertEquals("the one used comes first", "💙", first(l, "cœur"));
		u.use("🫀");
		u.use("🫀");
		Assert.assertEquals("a whole word goes before the start of one", "💙", first(l, "blue heart"));
	}

	@Test
	public void emojiUses() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		EmojiUses u = new EmojiUses(Store.prefs(k));
		Assert.assertEquals("😂", u.most(l, 24).get(0).text);
		Assert.assertEquals(24, u.most(l, 24).size());
		double now = System.currentTimeMillis() / 86400000.0;
		for (int i = 0; i < 3; i++) u.use("🦊", now - 28);
		u.use("🐙", now);
		Assert.assertEquals(.75, u.score("🦊", now), 1e-9);
		u = new EmojiUses(Store.prefs(k));
		List<Emoji> m = u.most(l, 24);
		Assert.assertEquals("three uses of a month ago weigh less than one of today", "🐙", m.get(0).text);
		Assert.assertEquals("🦊", m.get(1).text);
		Assert.assertEquals("😂", m.get(2).text);
		int n = 0;
		for (Emoji e : l.groups.get(1).emojis) if (n++ < 150) u.use(e.text, now);
		Assert.assertEquals(100, Store.prefs(k).getString(EmojiUses.COUNTS, "").split(";").length);
	}

	void picks(String name, int columns) throws Exception {
		Emojis p = picker();
		shot(fr, name);
		Assert.assertEquals("the page covers the keys", v.getHeight(), p.getHeight());
		List<EmojiRows.Cell> c = cells(p);
		Assert.assertEquals("😂", c.get(0).getText().toString());
		int same = 0;
		for (EmojiRows.Cell x : c) {
			if (x.getParent() == c.get(0).getParent()) same++;
			Assert.assertTrue(x.getWidth() >= 44 * k.getResources().getDisplayMetrics().density);
		}
		Assert.assertEquals(columns, same);
		c.get(0).performClick();
		eq("😂");
		named(p, "Effacer dans le texte").performClick();
		eq("");
		View flags = named(p, "Drapeaux");
		flags.performClick();
		settle();
		Assert.assertTrue(flags.isSelected());
		Assert.assertFalse(named(p, "Les plus utilisés").isSelected());
		shot(fr, name + "_flags");
		named(p, "Rechercher un emoji").performClick();
		settle();
		Assert.assertEquals(
			"the keys stay under the search",
			v.getHeight(),
			fr.getHeight() - p.getHeight() + (int) (float) g("bar")
		);
		type("coeur");
		eq("");
		settle();
		Assert.assertEquals("❤️", cells(p).get(0).getText().toString());
		shot(fr, name + "_search");
		reads(p, v.colors.back, name);
		k.enter();
		eq("❤️");
		k.back();
		Assert.assertNotNull(named(p, "Rechercher un emoji : coeu"));
		eq("❤️");
		k.word();
		Assert.assertNotNull(named(p, "Rechercher un emoji"));
		type("zzzz");
		settle();
		Assert.assertTrue(cells(p).isEmpty());
		shot(fr, name + "_none");
		named(p, "Fermer la recherche").performClick();
		settle();
		Assert.assertEquals(v.getHeight(), fr.getHeight());
		named(p, "Retour aux lettres").performClick();
		settle();
		Assert.assertEquals(2, fr.getChildCount());
		k.value("a");
		Assert.assertTrue(k.f.e.toString().endsWith("a"));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void emojiPhone() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		settle();
		picks("emoji_phone", 8);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void emojiUnfolded() throws Exception {
		start(1838);
		picks("emoji_unfolded", 12);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void emojiTones() throws Exception {
		start(1170);
		Emojis p = picker();
		EmojiRows.Cell thumb = null;
		for (EmojiRows.Cell c : cells(p)) if (c.emoji.text.equals("👍")) thumb = c;
		Assert.assertTrue(thumb.performLongClick());
		settle();
		shot(fr, "emoji_tones");
		named(p, "pouce vers le haut, peau mate").performClick();
		eq("👍🏾");
		settle();
		Assert.assertNull(named(p, "Fermer les couleurs de peau"));
		Assert.assertEquals("the choice is kept", "👍🏾", thumb.getText().toString());
		k.close();
		p = picker();
		Assert.assertEquals("and the emoji is now the most used", "👍🏾", cells(p).get(0).getText().toString());
		for (EmojiRows.Cell c : cells(p)) if (c.emoji.text.equals("❤️")) Assert.assertFalse(c.isLongClickable());
	}

	@Test
	public void emojiPrivate() throws Exception {
		start(1170);
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		cells(picker()).get(3).performClick();
		Assert.assertFalse(k.f.e.toString().isEmpty());
		Assert.assertEquals("", Store.prefs(k).getString(EmojiUses.COUNTS, ""));
	}
}

package keyboard;

import java.util.*;
import org.junit.*;
import org.robolectric.shadows.*;

/** Every layout of the catalog, typed key by key with every dead key. */
public class LayoutsTest extends Bench {

	static final int WORST = 30;
	final List<String> wrong = new ArrayList<>();
	int keys, accents;

	void check(String where, String want) {
		String got = k.f.e.toString();
		if (!want.equals(got) && wrong.size() < WORST) wrong.add(where + ": [" + want + "] but [" + got + "]");
		k.f.e.clear();
	}

	/** What a dead key and this sign write together: their accent, else both. */
	static String together(Layout l, String dead, String v) {
		Map<String, String> t = l.dead.get(dead);
		String r = t == null ? null : t.get(v);
		if (r != null) return r;
		String alone = t == null ? null : t.get(" ");
		String sign = alone == null || Layout.isDead(alone) ? "" : alone;
		// ★ repeats the letter before it, the one a dead key leaves as any other.
		if (v.equals(Hotstrings.MAGIC) && Layout.letter(sign)) return sign + sign;
		return sign + (Layout.isDead(v) ? "" : v);
	}

	void type(Layout l) {
		String where = l.id + " ";
		Set<String> signs = new LinkedHashSet<>(Collections.singleton(" "));
		for (Map.Entry<String, String[]> key : l.rows.entrySet())
			for (int level = 0; level < 4; level++) {
				String v = l.at(key.getKey(), level);
				// A signal is only a part of a letter: MorseTest and BrailleTest hold those.
				if (v == null || Way.is(v)) continue;
				keys++;
				if (!Layout.isDead(v) && !Guess.is(v)) signs.add(v);
				k.value(v);
				if (Layout.isDead(v)) {
					Assert.assertEquals(where + key.getKey(), v.substring(1), this.v.dead);
					check(where + key.getKey() + " dead", "");
					k.value(" ");
					String alone = together(l, v.substring(1), " ");
					if (Layout.isDead(alone)) alone = finish(l, alone);
					check(where + key.getKey() + " then a space", alone);
				} else check(
					where + key.getKey() + " level " + level,
					// A key of several letters gives the first one while no word is known.
					Guess.is(v) ? Guess.letters(v).get(0) : v
				);
			}
		for (String dead : l.dead.keySet())
			for (String v : signs) {
				if (v.codePointCount(0, v.length()) > 1) continue;
				accents++;
				k.value("\u0001" + dead);
				k.value(v);
				String want = together(l, dead, v);
				if (Layout.isDead(want)) want = finish(l, want);
				check(where + dead + " + " + v, want);
			}
	}

	/** A dead key that leads to another one: a space ends it. */
	private String finish(Layout l, String chained) {
		String name = chained.substring(1);
		if (!name.equals(v.dead)) return "waits for " + name;
		k.value(" ");
		String end = together(l, name, " ");
		if (!Layout.isDead(end)) return end;
		v.dead = null;
		return "";
	}

	@Test
	public void everyKey() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("point", false)
			.putBoolean(Mails.ON, false)
			.putInt("tips", 0)
			.putString("mine", "")
			.commit();
		for (Store.Family f : Store.FAMILIES)
			Store.prefs(k)
				.edit()
				.putBoolean("family_" + f.id, false)
				.commit();
		ShadowLooper.idleMainLooper();
		k.onStartInput(k.i, false);
		v.shift = 0;
		java.lang.reflect.Field layout = Clavier.class.getDeclaredField("layout");
		layout.setAccessible(true);
		List<Store.Item> all = Store.items(k);
		Assert.assertTrue(all.size() > 800);
		for (int i = 0; i < all.size(); i++) {
			Layout l = Layout.parse(all.get(i).id, Store.asset(k, "layouts/" + all.get(i).id + ".json"));
			layout.set(k, l);
			v.setLayout(l);
			type(l);
		}
		Assert.assertEquals("", String.join("\n", wrong));
		Assert.assertTrue(keys + " keys, " + accents + " accents", keys > 80000 && accents > 300000);
	}

	/** The files leave out the levels that write nothing: every key still has its four. */
	@Test
	public void aKeyHasFourLevelsHoweverFewAreWritten() throws Exception {
		Layout l = Layout.parse(
			"x",
			"{\"name\":\"x\",\"rows\":{\"KeyA\":[\"a\"],\"KeyB\":[null,null,\"b\"],\"KeyC\":[]},\"dead\":{}}"
		);
		Assert.assertArrayEquals(new String[] { "a", null, null, null }, l.rows.get("KeyA"));
		Assert.assertEquals("A", l.at("KeyA", 1));
		Assert.assertArrayEquals(new String[] { null, null, "b", null }, l.rows.get("KeyB"));
		Assert.assertNull(l.at("KeyC", 0));
		for (java.io.File f : new java.io.File("out/assets/layouts").listFiles())
			Assert.assertFalse(
				f.getName() + " writes levels that are empty",
				new String(java.nio.file.Files.readAllBytes(f.toPath()), "UTF-8").contains("null]")
			);
	}
}

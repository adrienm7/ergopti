package keyboard;

import java.io.ByteArrayInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** The layouts are found in their packs, and choosing one opens its own pack alone. */
public class PacksTest extends Bench {

	@Test
	public void everyLayoutIsThere() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		List<Store.Item> all = Store.items(c);
		Assert.assertTrue(all.size() > 800);
		int boards = 0;
		for (Store.Item one : all) {
			Layout l = Packs.layout(c, one.id);
			Assert.assertEquals(one.id, one.name + one.lang, l.name + l.lang);
			// A board of big keys has few of them, and comes with their places.
			if (l.big == null) Assert.assertTrue(one.id, l.rows.size() > 20);
			else boards++;
		}
		Assert.assertTrue("boards of big keys: " + boards, boards > 5);
		Assert.assertTrue(
			"a file for each would weigh twice as much",
			c.getAssets().list("layouts").length < all.size() / 10
		);
	}

	private final Map<String, String> files = new HashMap<String, String>();
	private final List<String> opened = new ArrayList<String>();
	/** How many bytes a read gives at most: Android cuts a compressed file where it likes. */
	private int cut = Integer.MAX_VALUE;
	private final Packs.Files carried = path -> {
		opened.add(path);
		if (!files.containsKey(path)) throw new FileNotFoundException(path);
		return new ByteArrayInputStream(files.get(path).getBytes("UTF-8")) {
			@Override
			public synchronized int read(byte[] b, int from, int most) {
				return super.read(b, from, Math.min(most, cut));
			}

			@Override
			public int read(byte[] b) {
				return read(b, 0, b.length);
			}
		};
	};

	private static String flat(String name) {
		return name + "\u001d\u001d\u001d";
	}

	/** Every value where it was: a key without AltGr, one that is a dead key, a table with several letters and an empty one. */
	@Test
	public void aLayoutIsReadWhole() {
		Layout l = Layout.carried(
			"x",
			"Nom, « é »\u001dfr\u001d" +
				"KeyA\u001fa\u001fA\u001f\u001c\u001f\u001c\u001eKeyB\u001f\u0001acute\u001f\u001c\u001f€\u001f🙂\u001d" +
				"acute\u001fe\u001fé\u001fa\u001fá\u001enone\u001estar\u001fx\u001fy"
		);
		Assert.assertEquals("Nom, « é »", l.name);
		Assert.assertEquals("fr", l.lang);
		Assert.assertEquals(java.util.Arrays.asList("KeyA", "KeyB"), new ArrayList<String>(l.rows.keySet()));
		Assert.assertArrayEquals(new String[] { "a", "A", null, null }, l.rows.get("KeyA"));
		Assert.assertArrayEquals(new String[] { "\u0001acute", null, "€", "🙂" }, l.rows.get("KeyB"));
		Assert.assertTrue(l.altgr);
		Assert.assertEquals("{a=á, e=é}", new java.util.TreeMap<String, String>(l.dead.get("acute")).toString());
		Assert.assertTrue(l.dead.get("none").isEmpty());
		Assert.assertEquals("y", l.dead.get("star").get("x"));
		Layout bare = Layout.carried("y", "Y\u001d\u001dSpace\u001f \u001f\u001c\u001f\u00a0\u001f\u001c\u001d");
		Assert.assertFalse("Space alone makes no AltGr key", bare.altgr);
		Assert.assertTrue(bare.dead.isEmpty());
		Assert.assertFalse(bare.ansi);
		// A last part tells the keyboard it was made for, and is no dead key.
		Layout narrow = Layout.carried("z", "Z\u001d\u001dKeyA\u001fa\u001fA\u001f\u001c\u001f\u001c\u001dnone\u001dansi");
		Assert.assertTrue(narrow.ansi);
		Assert.assertEquals("[none]", narrow.dead.keySet().toString());
	}

	@Test
	public void aNameThatBeginsAnotherIsNotTaken() throws Exception {
		files.put("layouts/a.txt", "a\t" + flat("1") + "\nab\t" + flat("2") + "\nabc\t" + flat("é") + "\n");
		files.put("layouts/d.txt", "d\t" + flat("4") + "\ndd\t" + flat("5") + "\n");
		String[][] known = {
			{ "a", "1" },
			{ "ab", "2" },
			{ "abc", "é" },
			{ "d", "4" },
			{ "dd", "5" },
		};
		for (int size : new int[] { 1, 2, 3, 5, Integer.MAX_VALUE })
			for (String[] one : known) {
				cut = size;
				opened.clear();
				Assert.assertEquals(one[1], Packs.layout(carried, one[0]).name);
				Assert.assertEquals("its own pack alone", 1, opened.size());
			}
		for (String unknown : new String[] { "", "A", "aa", "abcd", "c", "e" })
			try {
				Packs.layout(carried, unknown);
				Assert.fail("found « " + unknown + " »");
			} catch (FileNotFoundException expected) {
				Assert.assertTrue(expected.getMessage().contains(unknown));
			}
	}
}

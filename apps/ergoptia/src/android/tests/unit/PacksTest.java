package keyboard;

import java.io.ByteArrayInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** The layouts are found in the application, then in the file of the others. */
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
	}

	/** Until the file of the others is there, the usual ones are: ours, those of the systems, and the boards of big keys. */
	@Test
	public void theUsualOnesNeedNoFile() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		int every = Store.items(c).size();
		java.io.File others = Packs.others(c);
		Layout before = Packs.layout(c, "gallium");
		Assert.assertTrue(others.delete());
		List<String> usual = new ArrayList<String>();
		for (Store.Item one : Store.items(c)) {
			Assert.assertEquals(one.name, Packs.layout(c, one.id).name);
			usual.add(one.id);
		}
		Assert.assertTrue(usual.size() + " of " + every, usual.size() > 40 && usual.size() < every / 5);
		for (String id : new String[] {
			"ergopti",
			"bepo",
			"azerty",
			"qwerty",
			"qwertz_ch",
			"dvorak",
			"colemak",
			"optimot",
		})
			Assert.assertTrue(id, usual.contains(id));
		// One that is not there yet: ours writes in its place, under its name, and the choice stays.
		Assert.assertThrows(FileNotFoundException.class, () -> Packs.layout(c, "gallium"));
		Store.choose(c, "gallium");
		Layout meanwhile = Store.layout(c);
		Assert.assertEquals("gallium", meanwhile.id);
		Assert.assertArrayEquals(Packs.layout(c, Shared.Defaults.LAYOUT).rows.get("KeyQ"), meanwhile.rows.get("KeyQ"));
		words(c);
		Assert.assertEquals(before.name, Store.layout(c).name);
		Assert.assertArrayEquals(before.rows.get("KeyQ"), Store.layout(c).rows.get("KeyQ"));
	}

	/** A layout of the file is kept apart once found, whatever becomes of the file, and leaves with it. */
	@Test
	public void theOneInUseIsKeptApart() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Layout first = Packs.layout(c, "gallium");
		java.io.File apart = null;
		for (java.io.File f : c.getCodeCacheDir().listFiles()) if (f.getName().endsWith(".gallium")) apart = f;
		Assert.assertNotNull(apart);
		String text = Store.text(apart);
		Store.write(apart, text.replace(first.name, "Read apart"));
		Assert.assertEquals("Read apart", Packs.layout(c, "gallium").name);
		Packs.clean(c);
		Assert.assertTrue("its file is still there", apart.isFile());
		Assert.assertThrows(FileNotFoundException.class, () -> Packs.layout(c, "a/b"));
		Assert.assertTrue(Packs.others(c).delete());
		Packs.clean(c);
		Assert.assertFalse(apart.isFile());
		for (String wrong : new String[] { "", "..", "a/b", "no such layout" })
			Assert.assertThrows(FileNotFoundException.class, () -> Packs.layout(c, wrong));
	}

	/** A phone without room keeps nothing apart, and writes with the layout all the same. */
	@Test
	public void aFullPhoneReadsTheFileEachTime() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		java.io.File taken = new java.io.File(
			c.getCodeCacheDir(),
			"layout." + Packs.others(c).getName() + ".gallium/taken"
		);
		Assert.assertTrue(taken.mkdirs());
		String name = Packs.layout(c, "gallium").name;
		Assert.assertEquals(name, Packs.layout(c, "gallium").name);
		for (java.io.File f : c.getCodeCacheDir().listFiles())
			Assert.assertFalse(f.getName(), f.getName().endsWith(".part"));
		// What cannot be deleted is tried again the next time.
		Assert.assertTrue(Packs.others(c).delete());
		Packs.clean(c);
		Assert.assertTrue(taken.isDirectory());
		Assert.assertTrue(taken.delete());
		Packs.clean(c);
		Assert.assertFalse(taken.getParentFile().exists());
		Assert.assertThrows(IOException.class, () -> Packs.parsed("board", "{"));
	}

	/** The measures come with the layouts: those of the application first, then those of the file, read once each. */
	@Test
	public void theMeasuresFollowTheFile() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Scores every = Scores.of(c);
		Assert.assertSame(every, Scores.of(c));
		float known = every.value("ergopti", "fr", 0);
		Assert.assertFalse(Float.isNaN(every.value("gallium", "fr", 0)));
		Assert.assertTrue(Packs.others(c).delete());
		Scores usual = Scores.of(c);
		Assert.assertNotSame(every, usual);
		Assert.assertSame(usual, Scores.of(c));
		Assert.assertEquals(known, usual.value("ergopti", "fr", 0), 0);
		Assert.assertTrue(Float.isNaN(usual.value("gallium", "fr", 0)));
		words(c);
		Assert.assertEquals(known, Scores.of(c).value("ergopti", "fr", 0), 0);
		Assert.assertFalse(Float.isNaN(Scores.of(c).value("gallium", "fr", 0)));
	}

	/** How many bytes a read gives at most: Android cuts a compressed file where it likes. */
	private int cut = Integer.MAX_VALUE;

	private java.io.InputStream opened(String all) throws IOException {
		return new ByteArrayInputStream(all.getBytes("UTF-8")) {
			@Override
			public synchronized int read(byte[] b, int from, int most) {
				return super.read(b, from, Math.min(most, cut));
			}

			@Override
			public int read(byte[] b) {
				return read(b, 0, b.length);
			}
		};
	}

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
		StringBuilder all = new StringBuilder();
		String[][] known = {
			{ "a", "1" },
			{ "ab", "2" },
			{ "abc", "é" },
			{ "d", "4" },
			{ "dd", "5" },
		};
		for (String[] one : known) all.append(one[0]).append('\t').append(flat(one[1])).append('\n');
		for (int size : new int[] { 1, 2, 3, 5, Integer.MAX_VALUE }) {
			cut = size;
			for (String[] one : known) Assert.assertEquals(flat(one[1]), Packs.line(opened(all.toString()), one[0]));
			for (String unknown : new String[] { "A", "aa", "abcd", "c", "e" })
				Assert.assertNull(unknown, Packs.line(opened(all.toString()), unknown));
		}
	}
}

package keyboard;

import java.io.IOException;
import java.nio.file.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.Config;

/** The packed names of the emojis answer every search as reading them one by one does. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class EmojiNamesTest extends Bench {

	/** One word in so many is asked: all of them, each cut at every letter, would take minutes. */
	private static final int STEP = 101;
	private static final int KEYWORD = 4;

	/** The names of an emoji, each as its words, then its keywords as a last one. */
	private static List<String[][]> lines() throws IOException {
		List<String[][]> r = new ArrayList<String[][]>();
		Path file = Paths.get(
			System.getProperty("ergopti.packages"),
			"features/touch-keyboard/catalog/common/emoji/words.txt"
		);
		for (String line : Files.readAllLines(file)) {
			List<String[]> all = new ArrayList<String[]>();
			for (String name : line.split("[;|]", -1)) all.add(name.split(" "));
			r.add(all.toArray(new String[0][]));
		}
		return r;
	}

	private static boolean has(String[] name, String word, boolean whole) {
		for (String w : name) if (whole ? w.equals(word) : w.startsWith(word)) return true;
		return false;
	}

	/** What a line holds of the words asked: 0, or the words of its shortest name with them all, negative without any. */
	private static int read(String[][] line, String[] asked, boolean whole) {
		for (String w : asked) {
			boolean there = false;
			for (String[] name : line) there |= has(name, w, whole);
			if (!there) return 0;
		}
		int least = -1;
		for (int i = 0; i < line.length - 1; i++) {
			boolean all = true;
			for (String w : asked) all &= has(line[i], w, whole);
			if (all && (least < 0 || line[i].length < least)) least = line[i].length;
		}
		return least;
	}

	/** The order a search gives when nothing was ever used, written the long way. */
	private static List<String> expected(List<Emoji> all, List<String[][]> lines, String... asked) {
		List<int[]> found = new ArrayList<int[]>();
		for (int i = 0; i < lines.size(); i++) {
			int whole = read(lines.get(i), asked, true),
				length = whole != 0 ? whole : read(lines.get(i), asked, false);
			if (length == 0) continue;
			int usual = EmojiUses.usual(all.get(i).text);
			found.add(new int[] { whole != 0 ? 0 : 1, usual, length < 0 ? Integer.MAX_VALUE : length, i });
		}
		found.sort((a, b) -> {
			for (int i = 0; i < a.length; i++) if (a[i] != b[i]) return Integer.compare(a[i], b[i]);
			return 0;
		});
		List<String> r = new ArrayList<String>();
		for (int[] f : found) r.add(all.get(f[3]).text);
		return r;
	}

	private static List<String> texts(List<Emoji> emojis) {
		List<String> r = new ArrayList<String>();
		for (Emoji e : emojis) r.add(e.text);
		return r;
	}

	@Test
	public void everySearch() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		EmojiUses none = new EmojiUses(Store.prefs(k));
		List<String[][]> lines = lines();
		List<Emoji> all = new ArrayList<Emoji>();
		for (Emoji.Group g : l.groups) all.addAll(g.emojis);
		Assert.assertEquals(lines.size(), all.size());
		TreeSet<String> words = new TreeSet<String>();
		for (String[][] line : lines) for (String[] name : line) words.addAll(Arrays.asList(name));
		words.remove("");
		int turn = 0;
		String before = "coeur";
		for (String w : words) {
			if (turn++ % STEP != 0) continue;
			Assert.assertEquals(w, expected(all, lines, w), texts(l.find(w, none)));
			String start = w.substring(0, w.offsetByCodePoints(0, (w.codePointCount(0, w.length()) + 1) / 2));
			Assert.assertEquals(start, expected(all, lines, start), texts(l.find(start, none)));
			Assert.assertEquals(w + before, expected(all, lines, before, start), texts(l.find(before + " " + start, none)));
			before = w;
			Assert.assertEquals("named " + w, alone(all, lines, w), texts(l.named(w, none, Integer.MAX_VALUE)));
		}
		Assert.assertTrue("" + turn, turn > 20000);
		for (String w : new String[] { "zzzz", "\u4e2d", "coeurs" })
			Assert.assertEquals(w, expected(all, lines, w), texts(l.find(w, none)));
	}

	/** What a word names by itself: a name of one word, or a keyword of four letters. */
	private static List<String> alone(List<Emoji> all, List<String[][]> lines, String w) {
		List<String> r = new ArrayList<String>();
		if (w.length() < Emoji.SHORTEST || Emoji.VAGUE.contains(" " + w + " ")) return r;
		Map<String, String[][]> lineOf = new HashMap<String, String[][]>();
		for (int i = 0; i < lines.size(); i++) lineOf.put(all.get(i).text, lines.get(i));
		for (String e : expected(all, lines, w)) {
			String[][] line = lineOf.get(e);
			boolean own = w.length() >= KEYWORD && has(line[line.length - 1], w, true);
			for (int i = 0; i < line.length - 1; i++) own |= line[i].length == 1 && line[i][0].equals(w);
			if (own) r.add(e);
		}
		return r;
	}

	/** The names of another list are refused. */
	@Test
	public void ofAnotherList() throws Exception {
		start(1170);
		byte[] file = LanguageFile.part(LanguageSite.made("emoji-names", "all"), 1);
		Assert.assertThrows(IllegalArgumentException.class, () -> new EmojiNames(file, 12));
	}

	/** Without its names yet, the list names nothing. */
	@Test
	public void beforeTheNames() throws Exception {
		start(1170);
		Emoji.Catalog l = new Emoji.Catalog(Store.asset(k, "emoji-list.txt"), e -> true);
		Assert.assertTrue(l.named("coeur", new EmojiUses(Store.prefs(k)), 1).isEmpty());
	}
}

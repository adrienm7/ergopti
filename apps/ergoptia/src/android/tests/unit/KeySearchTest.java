package keyboard;

import static org.junit.Assert.*;

import ergopti.dictionary.*;
import java.util.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;

/** The words found from keys of several letters, against a plain look at every word. */
public class KeySearchTest extends Bench {

	private static final String[] GROUPS = { "abc", "de", "fghij", "klm", "nop", "qrs", "t", "uvwx", "yz" };
	private static final int ALL = 100000;
	private final android.content.Context app = RuntimeEnvironment.getApplication();
	private Letters letters;
	private Rules rules;
	private Vocabulary french;

	@Before
	public void read() throws Exception {
		letters = Store.letters(app);
		rules = new Rules(Store.asset(app, "words/context.toml"));
		byte[][] f = Languages.read(published("fr"));
		french = new Vocabulary(f[0], f[1], letters);
	}

	private KeySearch search(UserWords user) {
		return new KeySearch(letters, rules, Collections.singletonList(french), user);
	}

	private String group(char c) {
		for (String g : GROUPS) if (g.indexOf(c) >= 0) return g;
		throw new AssertionError("no key for " + c);
	}

	private void touch(KeySearch s, String word) {
		for (char c : word.toCharArray()) s.add(group(c));
	}

	private static List<String> whole(List<KeySearch.Found> found) {
		List<String> l = new ArrayList<String>();
		for (KeySearch.Found f : found) if (f.whole) l.add(f.text);
		return l;
	}

	private static Context before(String... words) {
		return new Context(
			words.length > 1 ? words[0] : "",
			words.length == 0 ? Context.START : words[words.length - 1],
			""
		);
	}

	/** Every word of the same keys is found, and nothing else but what an elision makes. */
	@Test
	public void theSameWordsAsAPlainLook() {
		final Map<String, Set<String>> plain = new HashMap<String, Set<String>>();
		french.each(
			new Vocabulary.Visitor() {
				public void word(String text, int score) {
					// Those the dictionary only lists have no score, and are not looked for.
					if (score == 0) return;
					String keys = keys(letters.fold(text));
					if (keys == null) return;
					Set<String> same = plain.get(keys);
					if (same == null) plain.put(keys, (same = new HashSet<String>()));
					same.add(text);
				}
			}
		);
		KeySearch s = search(new UserWords(letters, rules));
		int seen = 0;
		for (String word : new String[] { "bon", "maison", "ete", "cote", "aujourdhui", "garcon", "mangees", "zzz" }) {
			s.clear();
			touch(s, word);
			Set<String> found = new HashSet<String>();
			for (String w : whole(s.words(before(), ALL)))
				if (
					letters.fold(letters.toLower(w)).length() == word.length() &&
					(!w.contains("’") || french.knows(letters.toLower(w)))
				) found.add(letters.toLower(w));
			Set<String> want = plain.get(keys(word));
			assertEquals(word, want == null ? Collections.<String>emptySet() : want, found);
			seen += found.size();
		}
		assertTrue("words were compared: " + seen, seen > 10);
	}

	private String keys(String fold) {
		StringBuilder b = new StringBuilder();
		for (char c : fold.toCharArray()) {
			if (c < 'a' || c > 'z') return null;
			b.append(group(c)).append(' ');
		}
		return b.toString();
	}

	@Test
	public void aKeyTakenBackLeavesNoTrace() {
		KeySearch s = search(new UserWords(letters, rules)),
			fresh = search(new UserWords(letters, rules));
		touch(s, "lamouzz");
		for (int i = 0; i < 2; i++) s.remove();
		s.add(group('u'));
		s.add(group('r'));
		touch(fresh, "lamouur");
		assertEquals(whole(fresh.words(before(), ALL)), whole(s.words(before(), ALL)));
		while (s.size() > 0) s.remove();
		s.remove();
		assertEquals(0, s.size());
		assertTrue(s.words(before(), ALL).isEmpty());
		touch(s, "bon");
		assertEquals("a new word after all the keys went", "bon", s.words(before(), 1).get(0).text);
	}

	@Test
	public void theWordsBeforeChooseAmongThem() {
		KeySearch s = search(new UserWords(letters, rules));
		touch(s, "lamour");
		assertEquals("l’amour", s.words(before(), 1).get(0).text);
		s.clear();
		touch(s, "ami");
		String alone = s.words(before(), 1).get(0).text;
		assertEquals("ami", s.words(before("mon"), 1).get(0).text);
		assertNotNull(alone);
	}

	/** An accent told by a slide is certain; a plain letter forgives the one left out. */
	@Test
	public void anAccentIsCertain() {
		KeySearch s = search(new UserWords(letters, rules));
		s.add("é");
		s.add("t");
		s.add("é");
		assertEquals("été", s.words(before(), 1).get(0).text);
		for (String w : whole(s.words(before(), ALL))) assertTrue(w, w.startsWith("é") && w.endsWith("é"));
		s.clear();
		for (String c : new String[] { "e", "t", "e" }) s.add(c);
		assertTrue(whole(s.words(before(), ALL)).contains("été"));
	}

	@Test
	public void theUsersOwnWordsAreFound() {
		UserWords user = new UserWords(letters, rules);
		for (int i = 0; i < 3; i++) user.learn(before(), "zorglub");
		KeySearch s = search(user);
		touch(s, "zorglub");
		assertEquals("zorglub", s.words(before(), 1).get(0).text);
		s.remove();
		assertFalse("it is not whole yet", s.words(before(), 1).get(0).whole);
	}

	@Test(expected = IllegalArgumentException.class)
	public void aKeyHasALetter() {
		search(new UserWords(letters, rules)).add("");
	}
}

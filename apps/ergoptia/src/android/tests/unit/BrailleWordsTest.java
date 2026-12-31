package keyboard;

import static org.junit.Assert.*;

import java.nio.file.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;

/** Contracted braille: the phone reads what braille-words.cjs reads, with the words of the phone and without. */
public class BrailleWordsTest extends Bench {

	private static List<String[]> lines(String file) throws Exception {
		List<String[]> l = new ArrayList<String[]>();
		for (String line : new String(Files.readAllBytes(Paths.get("out/" + file)), "UTF-8").split("\n"))
			l.add(line.split("\t", -1));
		return l;
	}

	private static BrailleWords reader(String id, final Map<String, Integer> likely, final boolean ready) {
		return new BrailleWords(
			BrailleCode.of(RuntimeEnvironment.getApplication(), id),
			new Way.Known() {
				public boolean ready() {
					return ready;
				}

				public int likely(String word) {
					Integer n = likely.get(word);
					return n == null ? 0 : n;
				}
			}
		);
	}

	@Test
	public void bothReadersAgree() throws Exception {
		Map<String, BrailleWords[]> readers = new HashMap<String, BrailleWords[]>();
		for (String id : new String[] { "fr_contracted", "en_contracted" }) {
			Map<String, Integer> likely = new HashMap<String, Integer>();
			for (String[] f : lines("braille-likely.tsv")) if (f[0].equals(id)) likely.put(f[1], Integer.valueOf(f[2]));
			assertFalse(likely.isEmpty());
			readers.put(id, new BrailleWords[] { reader(id, likely, true), reader(id, likely, false) });
		}
		List<String[]> all = lines("braille.tsv");
		assertTrue(all.size() > 100);
		for (String[] f : all)
			for (int i = 0; i < 2; i++) {
				String text = readers.get(f[0])[i].read(Arrays.asList(f[1].split(" ")));
				assertEquals(f[0] + " " + f[1] + " " + i, f[2 + i], text == null ? "" : text);
			}
	}

	@Test
	public void aCodeThatIsNotThereIsNamed() {
		try {
			BrailleCode.of(RuntimeEnvironment.getApplication(), "xx");
			fail();
		} catch (IllegalStateException e) {
			assertEquals("braille/xx.json", e.getMessage());
		}
	}
}

package keyboard;

import static org.junit.Assert.*;

import java.nio.file.*;
import java.util.*;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** Contracted braille no hand would write: thousands of mixed cells, that the phone reads as braille-words.cjs does. */
public class BrailleMixedTest extends Bench {

	private static BrailleWords reader(String id, final boolean ready) {
		return new BrailleWords(
			BrailleCode.of(RuntimeEnvironment.getApplication(), id),
			new Way.Known() {
				public boolean ready() {
					return ready;
				}

				/** Words by chance, the same for both readers: each doubt of a cell is met with and without a known word. */
				public int likely(String word) {
					int sum = 0;
					for (char c : word.toCharArray()) sum += c;
					return sum % 4;
				}
			}
		);
	}

	@Test
	public void bothReadersAgree() throws Exception {
		Map<String, BrailleWords[]> readers = new HashMap<>();
		List<String> wrong = new ArrayList<>();
		int read = 0;
		for (String line : new String(Files.readAllBytes(Paths.get("out/braille-mixed.tsv")), "UTF-8").split("\n")) {
			String[] f = line.split("\t", -1);
			if (!readers.containsKey(f[0])) readers.put(f[0], new BrailleWords[] { reader(f[0], true), reader(f[0], false) });
			for (int i = 0; i < 2; i++) {
				String text = readers.get(f[0])[i].read(Arrays.asList(f[1].split(" ")));
				if (!f[2 + i].equals(text == null ? "" : text)) wrong.add(
					f[0] + " " + f[1] + " " + i + ": " + f[2 + i] + " / " + text
				);
				if (text != null) read++;
			}
		}
		assertEquals(2, readers.size());
		assertTrue("" + read, read > 5000);
		assertTrue(wrong.size() + "\n" + String.join("\n", wrong.subList(0, Math.min(40, wrong.size()))), wrong.isEmpty());
	}
}

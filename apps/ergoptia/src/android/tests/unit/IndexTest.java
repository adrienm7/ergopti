package keyboard;

import ergopti.dictionary.Letters;
import ergopti.dictionary.Vocabulary;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** The shortcuts to the words answer what reading them all would: each word is found, and each beginning where it stands. */
public class IndexTest extends Bench {

	private static final int LETTERS = 26;

	private static Method method(String name, Class<?>... of) throws Exception {
		Method m = Vocabulary.class.getDeclaredMethod(name, of);
		m.setAccessible(true);
		return m;
	}

	private static Vocabulary words(String code) throws Exception {
		Letters letters = new Letters(Store.asset(RuntimeEnvironment.getApplication(), "words/charset.txt"));
		byte[][] from = Languages.read(published(code));
		return new Vocabulary(from[0], from[1], letters);
	}

	@Test
	public void everyWordIsKnown() throws Exception {
		for (String code : new String[] { "fr", "en" }) {
			Vocabulary v = words(code);
			List<String> lost = new ArrayList<String>(),
				made = new ArrayList<String>();
			int[] seen = { 0 };
			v.each((text, score) -> {
				seen[0]++;
				if (!v.knows(text)) lost.add(text);
				if (v.knows(text + "qzx")) made.add(text);
			});
			Assert.assertTrue(code + " " + seen[0], seen[0] > 50000);
			Assert.assertEquals(code, new ArrayList<String>(), lost);
			Assert.assertEquals(code, new ArrayList<String>(), made);
		}
	}

	/** The first place from which no word is before these letters, for two letters, three, and signs that are no letter. */
	@Test
	public void everyBeginningIsFound() throws Exception {
		Vocabulary v = words("fr");
		Method first = method("firstFold", byte[].class),
			before = method("isBefore", int.class, byte[].class, int.class, int.class),
			size = method("foldCount");
		int count = (int) size.invoke(v);
		List<String> asked = new ArrayList<String>();
		for (char a = 'a'; a < 'a' + LETTERS; a++) for (char b = 'a'; b < 'a' + LETTERS; b++) {
			asked.add("" + a + b);
			asked.add("" + a + b + (char) ('a' + ((a * b) % LETTERS)));
			asked.add("" + a + b + "zzz");
		}
		for (String s : new String[] { "", "a", "z", "zz", "a-", "-a", "é", "{", "a{" }) asked.add(s);
		for (String s : asked) {
			byte[] p = s.getBytes("UTF-8");
			int at = (int) first.invoke(v, p);
			Assert.assertTrue(s, at == 0 || (boolean) before.invoke(v, at - 1, p, p.length, 0));
			Assert.assertTrue(s, at == count || !((boolean) before.invoke(v, at, p, p.length, 0)));
		}
	}
}

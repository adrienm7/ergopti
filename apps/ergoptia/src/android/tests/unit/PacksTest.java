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
		for (Store.Item one : all)
			Assert.assertEquals(one.id, one.name, new org.json.JSONObject(Packs.layout(c, one.id)).getString("name"));
		Assert.assertTrue(
			"a file for each would weigh twice as much",
			c.getAssets().list("layouts").length < all.size() / 10
		);
	}

	private final Map<String, String> files = new HashMap<String, String>();
	private final List<String> opened = new ArrayList<String>();
	private final Packs.Files carried = path -> {
		opened.add(path);
		return new ByteArrayInputStream(files.get(path).getBytes("UTF-8"));
	};

	@Test
	public void aNameThatBeginsAnotherIsNotTaken() throws Exception {
		files.put("layouts/packs.txt", "a\nd\n");
		files.put("layouts/0.txt", "a\t1\nab\t2\nabc\té\n");
		files.put("layouts/1.txt", "d\t4\ndd\t5\n");
		String[][] known = {
			{ "a", "1" },
			{ "ab", "2" },
			{ "abc", "é" },
			{ "d", "4" },
			{ "dd", "5" },
		};
		for (String[] one : known) {
			opened.clear();
			Assert.assertEquals(one[1], Packs.layout(carried, one[0]));
			Assert.assertEquals("the list of the packs, then one pack", 2, opened.size());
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

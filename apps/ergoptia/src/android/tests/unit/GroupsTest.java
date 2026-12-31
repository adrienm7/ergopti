package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The titled groups of the lists of layouts, by the cases both phones replay (layout_groups_vectors.json). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class GroupsTest {

	private static Store.Item item(String line) {
		String[] f = line.split(" ", -1);
		Store.Item t = new Store.Item();
		t.id = t.name = f[0];
		t.lang = f[1];
		t.source = "";
		return t;
	}

	/** The title of a group, as the shared cases name it. */
	private static String kind(String title, JSONArray groups, int i) throws Exception {
		if (title.equals(Shared.Texts.LAYOUTS_RECENT)) return "recent";
		if (title.equals(Shared.Texts.OWN_LAYOUTS_MINE)) return "mine";
		if (title.equals(Shared.Texts.LAYOUTS_OTHERS)) return "others";
		String code = groups.getString(i).split(" ")[0];
		return title.equals(Rows.language(code)) ? code : title;
	}

	private static List<String> texts(JSONArray a) throws Exception {
		List<String> r = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) r.add(a.getString(i));
		return r;
	}

	@Test
	public void eachLayoutStandsOnceUnderItsTitle() throws Exception {
		JSONArray cases = ExtrasTest.shared("layout_groups_vectors.json", "cases");
		Assert.assertTrue(cases.length() >= 9);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			List<Store.Item> items = new ArrayList<Store.Item>();
			for (String line : texts(x.getJSONArray("layouts"))) items.add(item(line));
			List<Groups.Group> all = Groups.of(
				items,
				x.getString("current"),
				texts(x.getJSONArray("recent")),
				x.getString("language")
			);
			JSONArray wanted = x.getJSONArray("groups");
			Assert.assertEquals(x.getString("why"), wanted.length(), all.size());
			for (int g = 0; g < all.size(); g++) {
				StringBuilder said = new StringBuilder(kind(all.get(g).title, wanted, g));
				for (Store.Item t : all.get(g).items) said.append(' ').append(t.id);
				Assert.assertEquals(x.getString("why"), wanted.getString(g), said.toString());
			}
		}
	}

	@Test
	public void resultsAreOneListWithoutTitle() {
		Assert.assertTrue(Groups.whole(new ArrayList<Store.Item>()).isEmpty());
		List<Groups.Group> all = Groups.whole(Arrays.asList(item("azerty fr"), item("bepo fr")));
		Assert.assertEquals(1, all.size());
		Assert.assertEquals("", all.get(0).title);
		Assert.assertEquals(2, all.get(0).items.size());
	}
}

package keyboard;

import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.annotation.*;

/**
 * The pages as they are drawn follow the manifest both phones share, those that only code draws too: iOS draws the same
 * names in the same order from it, so a section moved or renamed here alone would part the two phones.
 */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SamePagesTest extends Options {

	private static final Path PAGES = Paths.get(
		"../../../../packages/features/touch-keyboard/catalog/common/settings/pages.json"
	);

	/** Every line of every page, as the search reads them. */
	private Finder drawn() throws Exception {
		open(1170);
		java.lang.reflect.Method m = Reglages.class.getDeclaredMethod("searched");
		m.setAccessible(true);
		SearchBox.Host host = (SearchBox.Host) m.invoke(a);
		Finder f = new Finder();
		for (int i = 0; host.read(f, i); i++);
		return f;
	}

	/** The place of each name in a list; one that is not there is told. */
	private static void inOrder(String where, List<String> names, List<String> all) {
		int last = -1;
		for (String name : names) {
			int at = all.subList(last + 1, all.size()).indexOf(name);
			Assert.assertTrue(where + " draws « " + name + " », which is not there in the shared pages: " + all, at >= 0);
			last += at + 1;
		}
	}

	@Test
	public void theDrawnPagesAreTheSharedOnes() throws Exception {
		JSONObject shared = new JSONObject(new String(Files.readAllBytes(PAGES), "UTF-8")).getJSONObject("pages");
		Finder found = drawn();
		for (int i = 0; i < Reglages.PAGES.length; i++) {
			String page = Shared.Menu.PAGES_ID[i];
			List<String> titles = new ArrayList<String>(),
				seen = new ArrayList<String>();
			JSONArray sections = shared.getJSONArray(page);
			for (int k = 0; k < sections.length(); k++) titles.add(sections.getJSONObject(k).getString("title"));
			for (Finder.Line l : found.all) {
				if (l.page != i || l.isPage || !l.behind.isEmpty() || l.section.isEmpty()) continue;
				if (seen.isEmpty() || !seen.get(seen.size() - 1).equals(l.section)) seen.add(l.section);
			}
			inOrder(Reglages.PAGES[i], seen, titles);
			for (int k = 0; k < sections.length(); k++) rows(found, i, sections.getJSONObject(k));
		}
	}

	/** The rows of one section that the shared pages name one by one come in their order; a slot may draw more of them. */
	private static void rows(Finder found, int page, JSONObject section) throws JSONException {
		List<String> named = new ArrayList<String>(),
			seen = new ArrayList<String>();
		JSONArray rows = section.getJSONArray("rows");
		// A link has the name of what it leads to: the search is told of that alone.
		for (int k = 0; k < rows.length(); k++) if (rows.getJSONObject(k).has("label")) named.add(
			rows.getJSONObject(k).getString("label")
		);
		for (Finder.Line l : found.all)
			if (
				l.page == page &&
				!l.isPage &&
				l.behind.isEmpty() &&
				l.section.equals(section.getString("title")) &&
				named.contains(l.name)
			) seen.add(l.name);
		inOrder(Reglages.PAGES[page] + " › " + section.getString("title"), seen, named);
	}
}

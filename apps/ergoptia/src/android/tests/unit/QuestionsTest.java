package keyboard;

import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** What people ask of the settings, in their words: the page that answers has the name they would look for (shared cases). */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class QuestionsTest extends Options {

	/** How many results stand before one has to slide. */
	private static final int SEEN = 8;

	@Test
	public void theWordsOfTheQuestionsFindTheirSetting() throws Exception {
		open(1170);
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("found");
		f.setAccessible(true);
		SearchBox.Host host = (SearchBox.Host) f.get(a);
		Finder all = new Finder();
		for (int page = 0; host.read(all, page); page++);
		List<String> lost = new ArrayList<String>();
		JSONArray asked = ExtrasTest.shared("settings_questions.json", "fr");
		for (int i = 0; i < asked.length(); i++) {
			JSONObject q = asked.getJSONObject(i);
			JSONArray expected = q.getJSONArray("expect");
			JSONArray typed = q.getJSONArray("typed");
			for (int t = 0; t < typed.length(); t++) {
				String word = typed.getString(t);
				List<Finder.Line> l = all.find(word);
				boolean found = false;
				for (int n = 0; n < Math.min(SEEN, l.size()); n++) for (int e = 0; e < expected.length(); e++) {
					String id = expected.getString(e);
					found |=
						(l.get(n).key != null && l.get(n).key.startsWith(id)) ||
						(id.startsWith("page:") && l.get(n).page == Reglages.of(id.substring(5)));
				}
				if (!found) lost.add(q.getString("query") + " / " + word + " : " + names(l));
			}
		}
		for (String s : lost) System.out.println("LOST " + s);
		Assert.assertEquals(new ArrayList<String>(), lost);
	}

	private static List<String> names(List<Finder.Line> l) {
		List<String> r = new ArrayList<String>();
		for (Finder.Line x : l) if (r.size() < SEEN) r.add(x.name);
		return r;
	}
}

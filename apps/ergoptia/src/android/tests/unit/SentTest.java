package keyboard;

import android.content.SharedPreferences;
import android.net.Uri;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import org.junit.Assert;
import org.junit.Test;

/** What a search of GIFs sends is what the page « Vie privée » says, and nothing more. */
public class SentTest extends Bench {

	private static final String WORDS = "chat content",
		MINE = "ma-clé";

	private Uri sent(Web.Source s) throws Exception {
		SharedPreferences p = Store.prefs(org.robolectric.RuntimeEnvironment.getApplication());
		if (s.key != null) p.edit()
			.putString(Web.KEY + s.key, MINE)
			.commit();
		return Uri.parse(Web.address(s, p, WORDS));
	}

	private static void only(Uri u, String... names) {
		Set<String> said = new HashSet<String>(Arrays.asList(names));
		Assert.assertEquals(u.toString(), said, u.getQueryParameterNames());
	}

	@Test
	public void eachSiteGetsWhatThePageSays() throws Exception {
		Locale before = Locale.getDefault();
		try {
			Locale.setDefault(new Locale("fr", "BE"));
			Uri giphy = sent(Web.Source.GIPHY);
			only(giphy, "q", "lang", "api_key", "limit", "rating");
			Assert.assertEquals(WORDS, giphy.getQueryParameter("q"));
			Assert.assertEquals("fr", giphy.getQueryParameter("lang"));
			Assert.assertEquals(MINE, giphy.getQueryParameter("api_key"));
			for (Web.Source s : new Web.Source[] { Web.Source.KLIPY_GIF, Web.Source.KLIPY_MEME }) {
				Uri klipy = sent(s);
				only(klipy, "q", "per_page", "locale", "content_filter");
				Assert.assertEquals(WORDS, klipy.getQueryParameter("q"));
				Assert.assertEquals("fr_BE", klipy.getQueryParameter("locale"));
				Assert.assertTrue(klipy.getPathSegments().contains(MINE));
			}
			Assert.assertEquals(Collections.singleton("type"), sent(Web.Source.IMGFLIP).getQueryParameterNames());
		} finally {
			Locale.setDefault(before);
		}
	}

	@Test
	public void thePageNamesAllOfIt() {
		android.content.Intent i = new android.content.Intent().putExtra(Reglages.PAGE, Reglages.PRIVACY);
		Reglages a = org.robolectric.Robolectric.buildActivity(Reglages.class, i).setup().get();
		String page = texts(a.getWindow().getDecorView());
		for (String what : new String[] {
			"les mots cherchés",
			"votre clé",
			"votre langue",
			"Klipy reçoit aussi votre pays",
		})
			Assert.assertTrue(what, page.contains(what));
	}

	private static String texts(android.view.View w) {
		StringBuilder b = new StringBuilder();
		if (w instanceof android.widget.TextView) b.append(((android.widget.TextView) w).getText()).append('\n');
		if (w instanceof android.view.ViewGroup) for (
			int i = 0;
			i < ((android.view.ViewGroup) w).getChildCount();
			i++
		) b.append(texts(((android.view.ViewGroup) w).getChildAt(i)));
		return b.toString();
	}
}

package keyboard;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * The rules between the application and a page of the computers it shows (WebPage), without anything of Android: they are
 * those of the touch-keyboard package (app_pages.json, app_pages_vectors.json), which AppPage.swift follows too.
 */
final class AppPage {

	private static final String START = "index.html";
	/** A name a page gives to what it says. */
	private static final String NAME = "[a-z][a-z_]*";
	/** The part of an address after the name of the page; it cannot go up. */
	private static final String PATH = "([A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)*\\.[a-z0-9]+";

	private AppPage() {}

	static String address(String page, String language) {
		return Shared.AppPages.ORIGIN + page + "/" + START + "?lang=" + language(language);
	}

	/** The language of the texts, for that of the phone. */
	static String language(String phone) {
		for (String l : Shared.AppPages.LANGUAGES) if (l.equals(phone)) return l;
		return Shared.AppPages.LANGUAGES[0];
	}

	/** The file of a page an address asks for, or null: nothing else is given, and nothing is asked to a network. */
	static String file(String page, String address) {
		int end = address.length();
		for (char mark : new char[] { '?', '#' }) {
			int at = address.indexOf(mark);
			if (at >= 0) end = Math.min(end, at);
		}
		String from = Shared.AppPages.ORIGIN + page + "/",
			whole = address.substring(0, end);
		if (!whole.startsWith(from)) return null;
		String path = whole.substring(from.length());
		return path.matches(PATH) && mime(path) != null ? path : null;
	}

	/** What a file is, or null for a kind no page is made of. */
	static String mime(String file) {
		String ending = file.substring(file.lastIndexOf('.') + 1);
		for (int i = 0; i < Shared.AppPages.FILES_ENDING.length; i++) if (
			Shared.AppPages.FILES_ENDING[i].equals(ending)
		) return Shared.AppPages.FILES_MIME[i];
		return null;
	}

	/** What a page says, or null when it is not a message of this version. */
	static JSONObject message(String text) {
		if (text == null || text.length() > Shared.AppPages.LARGEST) return null;
		try {
			JSONObject o = Store.json(text);
			Object version = o.get("v"),
				name = o.get("do");
			boolean sound =
				Integer.valueOf(Shared.AppPages.VERSION).equals(version) &&
				name instanceof String &&
				((String) name).matches(NAME);
			return sound ? o : null;
		} catch (JSONException e) {
			return null;
		}
	}

	/** What the application says. */
	static String say(String name, JSONObject data) {
		try {
			return data.put("v", Shared.AppPages.VERSION).put("do", name).toString();
		} catch (JSONException e) {
			throw new IllegalStateException(name, e);
		}
	}
}

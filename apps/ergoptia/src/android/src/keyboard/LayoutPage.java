package keyboard;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Base64;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The Lab in the application: a page that reads a layout of any format and changes one. It runs in a process of its own;
 * what it keeps goes to that of the keyboard (Asked), which alone holds the settings.
 */
public final class LayoutPage extends WebPage {

	private static final String OPENS = "opens",
		/** A file given with the page, in the cache of the application, and its name. */
		FILE = "file",
		NAME = "name";

	@Override
	String page() {
		return "layout";
	}

	// ----- Opened from the process of the keyboard -----

	/** What every opening tells the page. */
	private static JSONObject about(Context c, String view) throws JSONException {
		Set<String> codes = new LinkedHashSet<String>();
		for (String[] l : Languages.ALL) codes.add(l[0]);
		for (Store.Item t : Store.items(c)) if (!t.lang.isEmpty()) codes.add(t.lang);
		List<String[]> languages = new ArrayList<String[]>();
		for (String code : codes)
			languages.add(new String[] { code, Languages.has(code) ? Languages.named(code) : Rows.language(code) });
		final java.text.Collator order = java.text.Collator.getInstance(java.util.Locale.FRENCH);
		Collections.sort(
			languages,
			new Comparator<String[]>() {
				public int compare(String[] a, String[] b) {
					return order.compare(a[1], b[1]);
				}
			}
		);
		JSONArray listed = new JSONArray();
		for (String[] l : languages) listed.put(new JSONArray().put(l[0]).put(l[1]));
		JSONObject names = new JSONObject();
		for (Map.Entry<String, String> n : OwnLayouts.names(c).entrySet()) names.put(n.getKey(), n.getValue());
		List<String> spoken = InUse.all(c).of(InUse.now(Store.prefs(c))).languages;
		return new JSONObject()
			.put("view", view)
			.put("language", spoken.isEmpty() ? Shared.Defaults.DICTATION_LANGUAGE.split("-")[0] : spoken.get(0))
			.put("languages", listed)
			.put("names", names)
			.put("least", Shared.AppPages.LEAST_KEYS);
	}

	private static Intent asks(Context c, JSONObject opens) {
		return new Intent(c, LayoutPage.class).putExtra(OPENS, opens.toString());
	}

	/** To bring a layout. */
	static Intent brings(Context c) {
		return brings(c, (String) null);
	}

	/** To bring the layout of a text another application shared; without one (null), nothing is put in its place. */
	static Intent brings(Context c, String text) {
		try {
			return asks(c, about(c, "import").put("text", text));
		} catch (JSONException e) {
			throw new IllegalStateException("import", e);
		}
	}

	/** To bring the layout of a file, already in the cache. */
	static Intent brings(Context c, File file, String name) {
		return brings(c).putExtra(FILE, file.getName()).putExtra(NAME, name);
	}

	/**
	 * To change a layout: one of the user's in place, one of the library as a new one.
	 *
	 * @param export Whether the page opens on the formats of a file to save.
	 */
	static Intent changes(Context c, String id, boolean export) {
		try {
			Layout l = Store.layout(c, id);
			boolean makes = !OwnLayouts.is(id) && !export;
			JSONObject layout = l.json();
			if (makes) layout.put("name", Personal.name(l.name, OwnLayouts.names(c).keySet()));
			Intent asks = asks(
				c,
				about(c, "edit")
					.put("layout", layout)
					.put("held", OwnLayouts.held(c, id))
					.put("id", OwnLayouts.is(id) ? id : JSONObject.NULL)
					.put("export", export)
			);
			return makes ? asks.putExtra(Personal.FROM, id) : asks;
		} catch (JSONException e) {
			throw new IllegalStateException("layout " + id, e);
		}
	}

	// ----- The page -----

	private File given() {
		String name = getIntent().getStringExtra(FILE);
		return name == null ? null : new File(getCacheDir(), new File(name).getName());
	}

	@Override
	JSONObject opens() throws JSONException {
		JSONObject o = new JSONObject(getIntent().getStringExtra(OPENS));
		File f = given();
		if (f != null) try {
			o.put(
				"file",
				new JSONObject()
					.put("name", getIntent().getStringExtra(NAME))
					.put("base64", Base64.encodeToString(Given.whole(new FileInputStream(f)), Base64.NO_WRAP))
			);
		} catch (IOException e) {
			// Android may have emptied the cache: the page then opens on what brings another one.
			android.util.Log.w("Clavier", "the file of a layout", e);
		}
		return o;
	}

	@Override
	protected void onDestroy() {
		super.onDestroy();
		File f = given();
		if (isFinishing() && f != null && !f.delete()) f.deleteOnExit();
	}

	@Override
	void takes(final String what, JSONObject data) throws JSONException {
		if (!Asked.answers(what)) throw new JSONException(what);
		// What a layout was made from stays with it: the page knows the keys alone.
		String from = getIntent().getStringExtra(Personal.FROM);
		if (from != null && what.equals(Asked.ADD)) data.getJSONObject("layout").put(Personal.FROM, from);
		try {
			sendOrderedBroadcast(
				Asked.of(this, what, data.toString()),
				null,
				new BroadcastReceiver() {
					@Override
					public void onReceive(Context c, Intent i) {
						answered(what, getResultCode() == RESULT_OK, String.valueOf(getResultData()));
					}
				},
				null,
				RESULT_CANCELED,
				Shared.Texts.APP_PAGES_FORGOTTEN,
				null
			);
		} catch (IOException e) {
			answered(what, false, String.valueOf(e.getMessage()));
		}
	}

	/** @param said Why it was refused, or what the keyboard answers. */
	private void answered(String what, boolean done, String said) {
		try {
			if (!done) send("refused", new JSONObject().put("why", Shared.Texts.APP_PAGES_FAILED.replace("{why}", said)));
			else if (what.equals(Asked.TRY)) send("trying", new JSONObject().put("ours", said.equals(Asked.OURS)));
			else if (what.equals(Asked.ADD)) {
				new Ui(this).say(said);
				setResult(Activity.RESULT_OK);
				finish();
			}
		} catch (JSONException e) {
			throw new IllegalStateException(what, e);
		}
	}
}

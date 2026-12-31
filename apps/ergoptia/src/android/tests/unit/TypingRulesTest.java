package keyboard;

import android.text.InputType;
import android.text.Selection;
import android.view.inputmethod.EditorInfo;
import java.io.File;
import java.lang.reflect.Field;
import java.nio.file.Files;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;
import java.util.concurrent.FutureTask;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** What the keys write, key after key, on every phone alike (typing_rules.cases.json, which says how a case reads). */
public class TypingRulesTest extends Bench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT;
	private static final Map<String, Integer> FIELDS = new HashMap<String, Integer>();

	static {
		FIELDS.put("text", TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		FIELDS.put("search", TEXT);
		FIELDS.put("address", TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		FIELDS.put("code", TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
	}

	/** Moves the cursor and tells the keyboard, as an application does. */
	private void cursor(int at) {
		Selection.setSelection(k.f.e, at);
		k.onUpdateSelection(0, 0, at, at, -1, -1);
	}

	private String shown() {
		String s = k.f.e.toString();
		int at = Selection.getSelectionEnd(k.f.e);
		return s.substring(0, at) + "‸" + s.substring(at);
	}

	private void press(String key) {
		int at = Selection.getSelectionEnd(k.f.e);
		if (key.equals("space")) k.value(" ");
		else if (key.equals("enter")) k.enter();
		else if (key.equals("backspace")) k.back();
		else if (key.equals("left")) cursor(at - 1);
		else if (key.equals("right")) cursor(at + 1);
		else k.value(key);
	}

	private static Hotstrings hotstrings(JSONArray mappings) throws JSONException {
		Hotstrings all = new Hotstrings();
		for (int i = 0; i < mappings.length(); i++) {
			JSONObject m = mappings.getJSONObject(i);
			int flags =
				(m.optBoolean("is_word") ? Hotstrings.WORD : 0) |
				(m.optBoolean("auto_expand") ? Hotstrings.AUTO : 0) |
				(m.optBoolean("is_case_sensitive") ? Hotstrings.STRICT : 0) |
				(m.optBoolean("final_result") ? Hotstrings.FINAL : 0);
			all.add(m.getString("trigger"), m.getString("replacement"), flags, m.optInt("priority"));
		}
		return all;
	}

	private void settings(JSONObject settings) throws JSONException {
		android.content.SharedPreferences.Editor e = Store.prefs(k).edit().clear().putBoolean("caps", false);
		for (Iterator<String> i = settings.keys(); i.hasNext(); ) {
			String id = i.next();
			Object value = settings.get(id);
			if (value instanceof Boolean) e.putBoolean(id, (Boolean) value);
			else if (value instanceof Integer) e.putInt(id, (Integer) value);
			else e.putString(id, (String) value);
		}
		e.commit();
	}

	/** What a case leaves that is not what it says, or null. */
	private String wrong(JSONObject one) throws Exception {
		// A word typed often enough is no slip any more: each case starts with none learned.
		k.onDestroy();
		Learned.clear(k);
		start(1170);
		ready();
		settings(one.getJSONObject("settings"));
		String field = one.getString("field"),
			before = one.getString("before");
		k.i.imeOptions = field.equals("search") ? EditorInfo.IME_ACTION_SEARCH : EditorInfo.IME_ACTION_NONE;
		field(FIELDS.get(field));
		Field hotstrings = Clavier.class.getDeclaredField("hotstrings");
		hotstrings.setAccessible(true);
		FutureTask<Hotstrings> ready = new FutureTask<>(() -> hotstrings(one.getJSONArray("mappings")));
		ready.run();
		hotstrings.set(k, ready);
		k.f.e.append(before + one.getString("after"));
		cursor(before.length());
		String typed = one.optString("typed");
		for (int i = 0; i < typed.length(); i = typed.offsetByCodePoints(i, 1)) {
			k.value(new String(Character.toChars(typed.codePointAt(i))));
		}
		if (!shown().equals(one.optString("screen", shown()))) return one.getString("screen") + " but " + shown();
		JSONArray steps = one.optJSONArray("steps");
		for (int i = 0; steps != null && i < steps.length(); i++) {
			JSONArray step = steps.getJSONArray(i);
			press(step.getString(0));
			if (!step.getString(1).equals(shown())) return step.getString(0) + ": " + step.getString(1) + " but " + shown();
		}
		return null;
	}

	@Test
	public void everyCase() throws Exception {
		File cases = new File(System.getProperty("ergopti.touch"), "typing_rules.cases.json");
		JSONObject all = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8")),
			usual = all.getJSONObject("defaults");
		JSONArray list = all.getJSONArray("cases");
		Assert.assertTrue(list.length() > 40);
		start(1170);
		StringBuilder wrong = new StringBuilder();
		for (int i = 0; i < list.length(); i++) {
			JSONObject one = list.getJSONObject(i);
			for (Iterator<String> n = usual.keys(); n.hasNext(); ) {
				String name = n.next();
				if (!one.has(name)) one.put(name, usual.get(name));
			}
			String why = wrong(one);
			if (why != null) wrong
				.append(" ⏎ « ")
				.append(one.getString("name"))
				.append(" »: ")
				.append(why.replace("\n", "\\n"));
		}
		Assert.assertEquals("", wrong.toString());
	}

	/** The same hotstrings leave the same text as on the computers. */
	@Test
	public void everySequence() throws Exception {
		File cases = new File(System.getProperty("ergopti.typing"), "sequence.cases.json");
		JSONArray list = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8")).getJSONArray("vectors");
		start(1170);
		StringBuilder wrong = new StringBuilder();
		for (int i = 0; i < list.length(); i++) {
			JSONObject one = list.getJSONObject(i);
			one.put("field", "text").put("before", "").put("after", "").put("name", one.getString("id"));
			one.put(
				"settings",
				new JSONObject()
					.put(Clavier.CORRECT, Clavier.CORRECTS[2])
					.put(Clavier.STAR_SPACE, false)
					// These sequences are those of one hotstring at a time; cascade.cases.json has the chains.
					.put(Hotstrings.LINKS, 1)
			);
			one.put("screen", one.getJSONObject("expected").getString("screen") + "‸");
			String why = wrong(one);
			if (why != null) wrong
				.append(" ⏎ « ")
				.append(one.getString("name"))
				.append(" »: ")
				.append(why.replace("\n", "\\n"));
		}
		Assert.assertTrue(list.length() >= 10);
		Assert.assertEquals("", wrong.toString());
	}
}

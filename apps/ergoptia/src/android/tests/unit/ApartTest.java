package keyboard;

import android.text.InputType;
import android.text.Selection;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashMap;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The space written by itself after a hotstring of ★ or a suggestion, on the cases every system replays. */
public class ApartTest extends Bench {

	private static final Map<String, Integer> FIELDS = new HashMap<String, Integer>();

	static {
		int text = InputType.TYPE_CLASS_TEXT;
		FIELDS.put("text", text | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		FIELDS.put("address", text | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		FIELDS.put("site", text | InputType.TYPE_TEXT_VARIATION_URI);
		FIELDS.put("code", text | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		FIELDS.put("terminal", InputType.TYPE_NULL);
	}

	/** A field that tells the keyboard where its cursor goes, as an application does. */
	private void cursor(int at) {
		Selection.setSelection(k.f.e, at);
		k.onUpdateSelection(0, 0, at, at, -1, -1);
	}

	private String shown() {
		String s = k.f.e.toString();
		int at = Selection.getSelectionEnd(k.f.e);
		return s.substring(0, at) + "‸" + s.substring(at);
	}

	private Object call(String name, Class<?>[] of, Object... with) throws Exception {
		java.lang.reflect.Method m = Clavier.class.getDeclaredMethod(name, of);
		m.setAccessible(true);
		return m.invoke(k, with);
	}

	private void press(String key, String typed, String written) throws Exception {
		int at = Selection.getSelectionEnd(k.f.e);
		if (key.equals("suggestion")) call("take", new Class<?>[] { int.class, String.class }, typed.length(), written);
		else if (key.equals("space")) k.value(" ");
		else if (key.equals("enter")) k.enter();
		else if (key.equals("backspace")) k.back();
		else if (key.equals("left")) cursor(at - 1);
		else if (key.equals("right")) cursor(at + 1);
		else k.value(key);
	}

	@Test
	public void everyCase() throws Exception {
		JSONObject file = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.typing"), "automatic_space.cases.json")),
				"UTF-8"
			)
		);
		JSONObject usual = file.getJSONObject("defaults");
		JSONArray cases = file.getJSONArray("vectors");
		StringBuilder wrong = new StringBuilder();
		start(1170);
		ready();
		for (int i = 0; i < cases.length(); i++) {
			JSONObject c = cases.getJSONObject(i);
			for (java.util.Iterator<String> n = usual.keys(); n.hasNext(); ) {
				String name = n.next();
				if (!c.has(name)) c.put(name, usual.get(name));
			}
			boolean star = c.getString("source").equals("star");
			Store.prefs(k)
				.edit()
				.putBoolean("caps", false)
				.putString(Clavier.CORRECT, Clavier.CORRECTS[2])
				.putBoolean(Predictor.LANGUAGE + "fr", !c.getString("language").equals("en"))
				.putString(Region.FRENCH, c.getString("language").equals("fr-CA") ? Region.CANADA : "")
				.putBoolean(Clavier.STAR_SPACE, !star || c.getBoolean("enabled"))
				.putBoolean(Clavier.TIP_SPACE, star || c.getBoolean("enabled"))
				.commit();
			String typed = c.getString("typed"),
				written = c.isNull("written") ? null : c.getString("written"),
				before = c.getString("before") + typed;
			if (star && written != null) ((Hotstrings) call("hot", new Class<?>[0])).add(
				typed + Hotstrings.MAGIC,
				written,
				Hotstrings.WORD | Hotstrings.AUTO,
				1000 + i
			);
			field(FIELDS.get(c.getString("field")));
			k.f.e.append(before + c.getString("after"));
			cursor(before.length());
			JSONArray steps = c.getJSONArray("steps");
			for (int s = 0; s < steps.length(); s++) {
				JSONArray step = steps.getJSONArray(s);
				press(step.getString(0), typed, written);
				if (step.getString(1).equals(shown())) continue;
				wrong
					.append("\n« ")
					.append(c.getString("name"))
					.append(" », ")
					.append(step.getString(0))
					.append(": ")
					.append(step.getString(1))
					.append(" but ")
					.append(shown());
				break;
			}
		}
		Assert.assertTrue("" + cases.length(), cases.length() > 80);
		Assert.assertEquals("", wrong.toString().replace("\n", " ⏎ "));
	}

	/** An application that writes there itself makes the space its own. */
	@Test
	public void aTextChangedElsewhereKeepsItsSpace() throws Exception {
		start(1170);
		ready();
		field(FIELDS.get("text"));
		k.f.e.append("bjr");
		cursor(3);
		k.value("★");
		eq("bonjour ");
		k.f.e.clear();
		k.f.e.append("autre ");
		cursor(6);
		k.value(",");
		eq("autre ,");
	}
}

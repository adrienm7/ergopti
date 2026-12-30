package keyboard;

import android.text.InputType;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Test;

/** The small rules one asks for: what each does once it is on, and that nothing happens before. */
public class ExtrasTest extends Bench {

	private static final int SENTENCES =
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void open() throws Exception {
		start(1170);
		ready();
		field(SENTENCES);
	}

	private void set(String option, boolean on) {
		Store.prefs(k).edit().putBoolean(option, on).commit();
	}

	private void typed(String keys, String expected) throws Exception {
		field(SENTENCES);
		write(keys);
		Assert.assertEquals(keys, expected, k.f.e.toString());
	}

	private int shiftAfter(String text) throws Exception {
		field(SENTENCES);
		k.f.e.append(text);
		Selection.setSelection(k.f.e, text.length());
		k.onUpdateSelection(0, 0, text.length(), text.length(), -1, -1);
		return v.shift;
	}

	@Test
	public void aNewItemFollowsTheOneBefore() throws Exception {
		open();
		String[][] cases = {
			{ "- Pain\n- ", "1" },
			{ "- pain\n- ", "0" },
			{ "1. Pain\n2. ", "1" },
			{ "1. pain\n2. ", "0" },
			{ "• pain\n• ", "0" },
		};
		for (String[] c : cases) {
			Assert.assertEquals(c[0], c[1].equals("1") ? Boolean.TRUE : Boolean.FALSE, Extras.item(c[0]));
			set(Extras.LISTS, true);
			Assert.assertEquals(c[0], Integer.parseInt(c[1]), shiftAfter(c[0]));
			set(Extras.LISTS, false);
		}
		int alone = shiftAfter("- Pain\n- ");
		Assert.assertEquals("off, Android decides", 0, alone);
		for (String none : new String[] { "- ", "pain\n- ", "- pain\n• ", "- 3 pains\n- ", "- pain\n- a", "- pain\n", "" })
			Assert.assertNull(none, Extras.item(none));
	}

	/** The cases both phones replay. */
	static org.json.JSONArray shared(String file, String list) throws Exception {
		return new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(System.getProperty("ergopti.touch"), file)),
				"UTF-8"
			)
		).getJSONArray(list);
	}

	@Test
	public void everyNoBreakSpaceOfTheSharedCases() throws Exception {
		org.json.JSONArray units = shared("no_break_vectors.json", "units");
		Assert.assertTrue(units.length() > 15);
		for (int i = 0; i < units.length(); i++) {
			org.json.JSONObject x = units.getJSONObject(i);
			String before = x.getString("before"),
				key = x.getString("key"),
				text = Extras.unit(before, key);
			String made = text == null ? null : before.substring(0, before.length() - text.length() + key.length()) + text;
			Assert.assertEquals(x.toString(), x.isNull("after") ? null : x.getString("after"), made);
		}
		org.json.JSONArray signs = shared("no_break_vectors.json", "signs");
		Assert.assertTrue(signs.length() > 12);
		for (int i = 0; i < signs.length(); i++) {
			org.json.JSONObject x = signs.getJSONObject(i);
			String before = x.getString("before"),
				key = x.getString("key");
			char tie = Extras.tie(before, key, Apart.FRENCH);
			String made =
				tie == 0 ? null : key.equals(" ") ? before + tie : before.substring(0, before.length() - 1) + tie + key;
			Assert.assertEquals(x.toString(), x.isNull("after") ? null : x.getString("after"), made);
		}
	}

	@Test
	public void everyItemOfTheSharedCases() throws Exception {
		org.json.JSONArray cases = shared("list_vectors.json", "cases");
		Assert.assertTrue(cases.length() > 15);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			Object expected = x.isNull("capital") ? null : x.getBoolean("capital");
			Assert.assertEquals(x.toString(), expected, Extras.item(x.getString("before")));
		}
	}

	@Test
	public void aUnitStaysWithItsNumber() throws Exception {
		open();
		typed("5 km ", "5 km ");
		set(Extras.UNITS, true);
		typed("5 km ", "5\u00a0km ");
		typed("20 %", "20\u00a0%");
		typed("10 €", "10\u00a0€");
		typed("à 90 km/h.", "à 90\u00a0km/h.");
		typed("5 maisons ", "5 maisons ");
		typed("un km ", "un km ");
	}

	@Test
	public void aFrenchSignStaysWithItsWord() throws Exception {
		open();
		typed("oui !", "oui !");
		set(Extras.FRENCH, true);
		typed("oui !", "oui\u202f!");
		typed("oui ?", "oui\u202f?");
		typed("oui :", "oui\u00a0:");
		typed("« oui »", "«\u00a0oui\u00a0»");
		typed("oui!", "oui!");
		// The sign still ends its sentence for the correction.
		typed("j’ai manger !", "j’ai mangé\u202f!");
		// The sentence tells its language where two are written.
		typed("I think they know !", "I think they know !");
		typed("je crois qu’ils savent !", "je crois qu’ils savent\u202f!");
		typed("super !", "super\u202f!");
		set(Predictor.LANGUAGE + "fr", false);
		typed("yes !", "yes !");
	}

	@Test
	public void whatWasCopiedIsLetGo() throws Exception {
		open();
		k.f.e.append("un mot");
		Selection.setSelection(k.f.e, 3, 6);
		k.tool(2);
		Assert.assertEquals(3, Selection.getSelectionStart(k.f.e));
		set(Extras.COPY, true);
		k.tool(2);
		Assert.assertEquals(6, Selection.getSelectionStart(k.f.e));
		Assert.assertEquals(6, Selection.getSelectionEnd(k.f.e));
		// Nothing selected, or a field that does not tell: the cursor stays.
		Selection.setSelection(k.f.e, 2);
		k.tool(2);
		Assert.assertEquals(2, Selection.getSelectionEnd(k.f.e));
		Selection.setSelection(k.f.e, 3, 6);
		k.f.mute = true;
		k.tool(2);
		Assert.assertEquals(3, Selection.getSelectionStart(k.f.e));
	}

	@Test
	public void hotstringsLeaveCodeWhenAsked() throws Exception {
		open();
		int code = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
		field(code);
		write("etat;");
		eq("état;");
		set(Extras.HOT_CODE, false);
		field(code);
		write("etat;");
		eq("etat;");
		write(" bjr★");
		eq("etat; bonjour");
	}

	/** How many hotstrings follow one another is a setting, and Backspace gives back what was typed before them all. */
	@Test
	public void hotstringsInAChainStopWhereTheSettingSays() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
			.edit()
			.putString("mine", "zq = zqa\nzqa = zqb\nzqb = zqc\n")
			.putBoolean("caps", false)
			.commit();
		open();
		typed("zq ", "zqc ");
		k.back();
		eq("zq ");
		Store.prefs(k).edit().putInt(Hotstrings.LINKS, 1).commit();
		typed("zq ", "zqa ");
		Store.prefs(k).edit().putInt(Hotstrings.LINKS, 2).commit();
		typed("zq ", "zqb ");
	}

	@Test
	public void aWordSpelledSlowlyIsMeant() throws Exception {
		open();
		for (boolean on : new boolean[] { false, true }) {
			set(Extras.SLOW, on);
			field(SENTENCES);
			for (String c : "maisno".split("")) {
				android.os.SystemClock.setCurrentTimeMillis(android.os.SystemClock.uptimeMillis() + 1000);
				k.touched(c, 0, 0);
			}
			k.value(" ");
			eq(on ? "maisno " : "maison ");
			field(SENTENCES);
			for (String c : "fiare,".split("")) {
				android.os.SystemClock.setCurrentTimeMillis(android.os.SystemClock.uptimeMillis() + 1000);
				k.touched(c, 0, 0);
			}
			eq(on ? "fiare," : "faire,");
		}
		// At the usual pace the word is corrected, even then.
		field(SENTENCES);
		for (String c : "maisno".split("")) k.touched(c, 0, 0);
		k.value(" ");
		eq("maison ");
	}
}

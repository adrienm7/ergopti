package keyboard;

import android.text.Selection;
import android.text.Spanned;
import android.text.style.StyleSpan;
import android.view.View;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** A sign typed over a selection goes around it. */
public class WrapTest extends Bench {

	private static final char MARK = '¦';

	private static List<String> usual() {
		List<String> l = new ArrayList<>();
		for (int i = 0; i < Shared.WrapSymbols.GROUPS_ID.length; i++) if (Shared.WrapSymbols.GROUPS_USUAL[i]) l.add(
			Shared.WrapSymbols.GROUPS_ID[i]
		);
		return l;
	}

	private static Fake selected(String marked) {
		Fake f = new Fake(new View(org.robolectric.RuntimeEnvironment.getApplication()));
		int from = marked.indexOf(MARK),
			to = marked.lastIndexOf(MARK) - 1;
		f.e.append(marked.replace("" + MARK, ""));
		Selection.setSelection(f.e, from, to);
		return f;
	}

	private static String marked(Fake f) {
		return new StringBuilder(f.e)
			.insert(Selection.getSelectionEnd(f.e), MARK)
			.insert(Selection.getSelectionStart(f.e), MARK)
			.toString();
	}

	@Test
	public void everyCaseOfThePhones() throws Exception {
		JSONArray cases = new JSONObject(
			new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), "wrap_vectors.json")), "UTF-8")
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 30);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			List<String> on = usual();
			if (x.has("on")) {
				on.clear();
				for (int j = 0; j < x.getJSONArray("on").length(); j++) on.add(x.getJSONArray("on").getString(j));
			}
			Fake f = selected(x.getString("from"));
			Wrap w = Wrap.of(x.getString("typed"), on);
			boolean done = w != null && w.around(f);
			Assert.assertEquals(x.toString(), !x.isNull("to"), done);
			Assert.assertEquals(x.toString(), done ? x.getString("to") : x.getString("from"), marked(f));
		}
	}

	/** Selected from its end to its beginning, a text is the same text. */
	@Test
	public void aSelectionDrawnBackwards() {
		Fake f = selected("le ¦mot¦ ici");
		Selection.setSelection(f.e, 6, 3);
		Assert.assertTrue(Wrap.of("(", usual()).around(f));
		Assert.assertEquals("le (¦mot¦) ici", marked(f));
	}

	@Test
	public void theTextKeepsItsBold() {
		Fake f = selected("le ¦mot¦ ici");
		Object bold = new StyleSpan(android.graphics.Typeface.BOLD);
		f.e.setSpan(bold, 3, 6, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
		Assert.assertTrue(Wrap.of("(", usual()).around(f));
		Assert.assertEquals(4, f.e.getSpanStart(bold));
		Assert.assertEquals(7, f.e.getSpanEnd(bold));
	}

	/** Some fields do not tell where their selection is: it is written again, signs and spaces in their place. */
	@Test
	public void aFieldThatDoesNotTellItsPlaces() {
		Fake f = selected("le¦ mot¦ ici");
		f.mute = true;
		Assert.assertTrue(Wrap.of("»", usual()).around(f));
		Assert.assertEquals("le «\u00a0mot\u00a0» ici", f.e.toString());
	}

	private void open(String text, int from, int to) throws Exception {
		start(1170);
		ready();
		pick(text, from, to);
	}

	private void pick(String text, int from, int to) {
		k.f.e.clear();
		k.f.e.append(text);
		Selection.setSelection(k.f.e, from, to);
		k.onUpdateSelection(0, 0, from, to, -1, -1);
	}

	/** From the keys: each sign goes around, one step at a time for « Annuler », and Backspace still erases. */
	@Test
	public void theKeysWrapAndUndoGivesBack() throws Exception {
		open("le mot ici", 3, 6);
		k.value("(");
		Assert.assertEquals("le (¦mot¦) ici", marked(k.f));
		k.value("*");
		Assert.assertEquals("le (*¦mot¦*) ici", marked(k.f));
		k.act("undo");
		eq("le (mot) ici");
		k.act("undo");
		Assert.assertEquals("le ¦mot¦ ici", marked(k.f));
		k.value("a");
		eq("le a ici");
	}

	/** A French layout writes its quote and its space with one key. */
	@Test
	public void aKeyOfTwoSignsIsOne() throws Exception {
		open("mot", 0, 3);
		k.value("«\u00a0");
		Assert.assertEquals("«\u00a0¦mot¦\u00a0»", marked(k.f));
	}

	@Test
	public void theUserChooses() throws Exception {
		open("mot", 0, 3);
		Store.prefs(k).edit().putBoolean("wrap_dashes", true).putBoolean("wrap_delimiters", false).commit();
		k.value("-");
		eq("-mot-");
		pick("mot", 0, 3);
		k.value("(");
		eq("(");
		Store.prefs(k).edit().putBoolean(Wrap.ON, false).commit();
		pick("mot", 0, 3);
		k.value("-");
		eq("-");
	}

	/** Where a sign is a part of an address or of code, it is written as it is. */
	@Test
	public void notInAnAddressNorAPassword() throws Exception {
		start(1170);
		int text = android.text.InputType.TYPE_CLASS_TEXT;
		for (int type : new int[] {
			text | android.text.InputType.TYPE_TEXT_VARIATION_URI,
			text | android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
			text | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD,
			text | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,
		}) {
			field(type);
			pick("mot", 0, 3);
			k.value("_");
			eq("_");
		}
	}

	/** A sign goes around a selection only in a sentence, and never while the user types in the keyboard itself. */
	@Test
	public void onlyInASentence() throws Exception {
		open("mot", 0, 3);
		for (Object[] c : new Object[][] {
			{ "chosen", false },
			{ "spaces", false },
			{ "secret", true },
			{ "numbers", true },
			{ "typing", new PageInput(v, null) },
		}) {
			Object was = org.robolectric.util.ReflectionHelpers.getField(k, (String) c[0]);
			org.robolectric.util.ReflectionHelpers.setField(k, (String) c[0], c[1]);
			Assert.assertFalse((String) c[0], wraps("("));
			org.robolectric.util.ReflectionHelpers.setField(k, (String) c[0], was);
			eq("mot");
		}
		Assert.assertTrue(wraps("("));
		eq("(mot)");
	}

	private boolean wraps(String sign) {
		return org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			Clavier.class,
			k,
			"wraps",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, sign)
		);
	}
}

package keyboard;

import static org.junit.Assert.*;

import android.text.InputType;
import android.view.MotionEvent;
import java.util.*;
import org.json.JSONObject;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Contracted braille from one field to the next: a password takes each cell as its letter, the other fields take words. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class BrailleFieldsTest extends BigBench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT,
		PASSWORD = TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
		CODE = TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,
		ADDRESS = TEXT | InputType.TYPE_TEXT_VARIATION_URI;
	/** The fields as braille_fields_vectors.json names them. */
	private static final Map<String, Integer> FIELDS = Map.of(
		"text",
		TEXT,
		"password",
		PASSWORD,
		"plain",
		CODE,
		"address",
		ADDRESS
	);

	private void cell(String dots) throws Exception {
		List<float[]> down = new ArrayList<float[]>();
		for (char d : dots.toCharArray())
			for (Board.Key q : keys())
				if (
					q.kind == Board.CHAR &&
					layout()
						.at(q.code, 0)
						.equals(Way.value(String.valueOf(d)))
				) {
					float[] p = middle(q);
					int i = down.size();
					down.add(new float[] { p[0], p[1], i });
					fingers(i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_POINTER_DOWN | (i << 8), down);
				}
		while (down.size() > 1) {
			int i = down.size() - 1;
			fingers(MotionEvent.ACTION_POINTER_UP | (i << 8), down);
			down.remove(i);
		}
		fingers(MotionEvent.ACTION_UP, down);
	}

	/** The cell of « b », which contracted French reads « bien ». */
	private String written(int type) throws Exception {
		field(type);
		v.shift = 0;
		cell("12");
		return k.f.e.toString();
	}

	private void open() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString(BrailleCode.CHOICE, "fr_contracted").commit();
		board("board-braille", NARROW);
		ready();
	}

	@Test
	public void theWordsComeBackAfterAPassword() throws Exception {
		open();
		assertEquals("b", written(PASSWORD));
		assertEquals("b", written(CODE));
		assertEquals("bien", written(TEXT));
	}

	@Test
	public void aPasswordAfterATextHasNoWord() throws Exception {
		open();
		assertEquals("bien", written(TEXT));
		assertEquals("b", written(PASSWORD));
		assertEquals("bien", written(TEXT));
		assertEquals("b", written(CODE));
	}

	/** From field to field as on the other phone. */
	@Test
	public void eachFieldTakesWhatItAsksFor() throws Exception {
		java.nio.file.Path file = java.nio.file.Paths.get(
			System.getProperty("ergopti.touch"),
			"braille_fields_vectors.json"
		);
		org.json.JSONArray all = new JSONObject(new String(java.nio.file.Files.readAllBytes(file), "UTF-8")).getJSONArray(
			"cases"
		);
		assertTrue(all.length() > 3);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Store.prefs(RuntimeEnvironment.getApplication())
				.edit()
				.putString(BrailleCode.CHOICE, x.getString("code"))
				.commit();
			board("board-braille", NARROW);
			ready();
			org.json.JSONArray fields = x.getJSONArray("fields");
			for (int j = 0; j < fields.length(); j++) {
				String name = fields.getJSONArray(j).getString(0);
				field(FIELDS.get(name));
				v.shift = 0;
				cell(x.getString("cells"));
				assertEquals(x + " " + j, fields.getJSONArray(j).getString(1), k.f.e.toString());
			}
		}
	}

	/** A cell that adds nothing yet leaves the text as it is, and so does a word whose dots are not all down. */
	@Test
	public void aCellThatAddsNothing() throws Exception {
		open();
		field(TEXT);
		v.shift = 0;
		cell("234");
		String se = k.f.e.toString();
		cell("15");
		assertEquals(se, k.f.e.toString());
		assertEquals("se", se);
		k.back();
		assertEquals("the last cell alone went", "se", k.f.e.toString());
		k.back();
		assertEquals("", k.f.e.toString());
	}

	/** Backspace after the text changed under the cells erases one letter of the new one. */
	@Test
	public void backspaceAfterAnotherText() throws Exception {
		open();
		field(TEXT);
		v.shift = 0;
		cell("12");
		assertEquals("bien", k.f.e.toString());
		k.f.e.append("x");
		k.back();
		assertEquals("bien", k.f.e.toString());
	}

	private static BrailleWords reader(JSONObject base) throws Exception {
		java.lang.reflect.Constructor<BrailleCode> c = BrailleCode.class.getDeclaredConstructor(
			JSONObject.class,
			JSONObject.class
		);
		c.setAccessible(true);
		return new BrailleWords(
			c.newInstance(base, table("en_contracted")),
			new Way.Known() {
				public boolean ready() {
					return false;
				}

				public int likely(String word) {
					return 0;
				}
			}
		);
	}

	private static JSONObject table(String id) throws Exception {
		return new JSONObject(Store.asset(RuntimeEnvironment.getApplication(), "braille/" + id + ".json"));
	}

	private static String read(BrailleWords words, String cells) {
		return words.read(Arrays.asList(cells.split(" ")));
	}

	/** The table alone says what a cell is: the sign of the capitals may be a letter, and two cells may make one. */
	@Test
	public void theTableDecides() throws Exception {
		JSONObject base = table("en");
		BrailleWords english = reader(base);
		assertEquals("A", read(english, "56 6 1"));
		assertEquals("couldn't", read(english, "14 145 1345 3 2345"));
		assertEquals("not that « n »: each cell is read alone", "cds't", read(english, "14 145 234 3 2345"));
		base = table("en");
		base.getJSONArray("letters").put(new JSONObject().put("text", "ñ").put("dots", base.getString("capital")));
		base.getJSONArray("pairs").put(new JSONObject().put("text", "œ").put("dots", "45 1345"));
		BrailleWords other = reader(base);
		assertEquals("ña", read(other, "56 6 1"));
		assertEquals("a letter of two cells goes on as one", "œab", read(other, "45 1345 1 12"));
	}
}

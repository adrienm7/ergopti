package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Braille of six dots: the cells, the signs before them, the words of contracted braille, and the fingers that make them. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class BrailleTest extends BigBench {

	private static final String ID = "board-braille";

	private float[] dot(char dot) throws Exception {
		for (Board.Key q : keys())
			if (
				q.kind == Board.CHAR &&
				layout()
					.at(q.code, 0)
					.equals(Way.value(String.valueOf(dot)))
			) return middle(q);
		throw new AssertionError(dot);
	}

	private void event(int action, List<float[]> where) {
		int n = where.size();
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] at = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = (int) where.get(i)[2];
			at[i] = new MotionEvent.PointerCoords();
			at[i].x = where.get(i)[0];
			at[i].y = where.get(i)[1];
		}
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, n, who, at, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	/** Presses these dots together, the last finger down being the first one up. */
	private void cell(String dots) throws Exception {
		List<float[]> down = new ArrayList<float[]>();
		for (char d : dots.toCharArray()) {
			float[] p = dot(d);
			int i = down.size();
			down.add(new float[] { p[0], p[1], i });
			event(i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_POINTER_DOWN | (i << 8), down);
		}
		while (down.size() > 1) {
			int i = down.size() - 1;
			event(MotionEvent.ACTION_POINTER_UP | (i << 8), down);
			down.remove(i);
		}
		event(MotionEvent.ACTION_UP, down);
	}

	private void cells(String... all) throws Exception {
		for (String c : all) cell(c);
	}

	/** Opens the board in a code. */
	private void open(String code) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString(BrailleCode.CHOICE, code).commit();
		board(ID, NARROW);
		after("");
	}

	private String text() {
		return k.f.e.toString();
	}

	private void space() throws Exception {
		tap(Board.SPACE, null);
	}

	private void writesEveryCell(String id) throws Exception {
		open(id);
		Store.prefs(k).edit().putString("corrects", "never").commit();
		BrailleCode code = BrailleCode.chosen(k);
		for (Map.Entry<String, String> e : code.letters.entrySet()) {
			after("a");
			v.shift = 0;
			cells("1", e.getKey());
			assertEquals(id + " " + e.getKey(), "aa" + e.getValue(), text());
		}
		for (Map.Entry<String, String> e : code.pairs.entrySet()) {
			after("");
			v.shift = 0;
			cells(e.getKey().split(" "));
			assertEquals(id + " " + e.getKey(), e.getValue(), text());
		}
	}

	@Test
	public void everyFrenchCellIsWritten() throws Exception {
		writesEveryCell("fr");
		shot(fr, "braille");
	}

	@Test
	public void everyEnglishCellIsWritten() throws Exception {
		writesEveryCell("en");
	}

	/** The English sign that opens a quotation asks a question after a word. */
	@Test
	public void theSamePointsOpenAndAsk() throws Exception {
		open("en");
		cells("236", "6", "1", "236");
		assertEquals("\"A?", text());
		space();
		cells("3456", "12", "1", "56", "1");
		space();
		cells("56", "12", "6", "36");
		assertEquals("\"A? 21a b—", text());
	}

	/** The word is in the text from its first cell, so a message sent without a space loses nothing. */
	@Test
	public void aContractedWordIsReadAsItComes() throws Exception {
		open("fr_contracted");
		cell("12");
		assertEquals("bien", text());
		cell("256");
		assertEquals("bien.", text());
		tap(Board.BACK, null);
		assertEquals("Backspace took the last cell back", "bien", text());
		tap(Board.BACK, null);
		assertEquals("", text());
		cells("36", "235", "26", "1456", "15");
		assertEquals("comprendre", text());
		space();
		cells("24");
		space();
		assertEquals("comprendre il ", text());
		tap(Board.BACK, null);
		tap(Board.BACK, null);
		assertEquals("a word that ended is erased letter by letter", "comprendre i", text());
	}

	@Test
	public void englishIsContractedToo() throws Exception {
		open("en_contracted");
		cells("6", "2346");
		space();
		cells("5", "1345");
		assertEquals("The name", text());
		space();
		cells("1346", "3", "234", "256");
		assertEquals("The name it's.", text());
	}

	/** Cells without a meaning yet leave the text alone, and the bar shows them. */
	@Test
	public void theBarShowsTheCellsThatMeanNothing() throws Exception {
		open("fr_contracted");
		cells("1", "46");
		assertEquals("aeur", text());
		after("");
		cells("45");
		assertEquals("", text());
		assertEquals("4 5", v.tips.get(0).label);
		cell("15");
		assertEquals("€", text());
		after("");
		cell("45");
		space();
		assertEquals("cells without a meaning are let go", " ", text());
	}

	/** Shift stands for the sign of the capital: once for the first letter, twice for them all. */
	@Test
	public void shiftHoldsForTheWord() throws Exception {
		open("fr_contracted");
		v.shift = 1;
		cells("235", "26", "1456", "15");
		assertEquals("Prendre", text());
		after("");
		v.shift = 2;
		cells("235", "26", "1456", "15");
		assertEquals("PRENDRE", text());
	}

	/** Another text before the cursor than the one of the cells: they were those of another word. */
	@Test
	public void aTextThatChangedBeginsAnotherWord() throws Exception {
		open("fr_contracted");
		cell("12");
		after("oui ");
		cell("24");
		assertEquals("oui il", text());
		after("non");
		tap(Board.BACK, null);
		assertEquals("no", text());
	}

	/** A password is written letter by letter: no word is looked for there. */
	@Test
	public void aPasswordHasNoContraction() throws Exception {
		open("fr_contracted");
		Line secret = new Line();
		Braille b = new Braille(Store.prefs(k), BrailleCode.chosen(k), null, secret);
		b.takes("12");
		b.takes("24");
		assertEquals("bi", secret.text);
	}

	private static final class Line implements Way.Host {

		String text = "";

		public void wrote(String s) {
			text += s;
		}

		public void waits() {}

		public void refused() {}
	}

	/** « bonjour » as it stands in any primer of braille. */
	@Test
	public void aWordIsWritten() throws Exception {
		board(ID, NARROW);
		after("");
		cells("46", "12", "135", "1345", "245", "135", "136", "1235");
		tap(Board.SPACE, null);
		assertEquals("Bonjour ", k.f.e.toString());
	}

	@Test
	public void capitalsLastUntilTheSpace() throws Exception {
		board(ID, NARROW);
		after("");
		cells("46", "46", "1", "12");
		tap(Board.SPACE, null);
		cell("1");
		assertEquals("AB a", k.f.e.toString());
	}

	@Test
	public void numbersLastUntilALetter() throws Exception {
		board(ID, NARROW);
		after("");
		cells("6", "16", "2", "156", "56", "1");
		assertEquals("1,5a", k.f.e.toString());
		after("");
		cells("6", "126");
		tap(Board.SPACE, null);
		cell("126");
		assertEquals("2 ê", k.f.e.toString());
	}

	@Test
	public void theBarTellsWhatIsAnnounced() throws Exception {
		board(ID, NARROW);
		after("");
		cell("6");
		assertEquals("Chiffres", v.tips.get(0).label);
		tap(Board.BACK, null);
		cell("126");
		assertEquals("Backspace took the sign of the numbers back", "ê", k.f.e.toString());
		cell("46");
		assertEquals("Majuscule", v.tips.get(0).label);
		cell("46");
		assertEquals("Capitales", v.tips.get(0).label);
		tap(Board.BACK, null);
		cell("5");
		assertTrue(v.tips.get(0).label.startsWith("Signe"));
		cell("1");
		assertEquals("no sign has these two cells", "ê", k.f.e.toString());
		cell("456");
		assertEquals("ê", k.f.e.toString());
	}

	/** With one finger: the dots come one after the other. */
	@Test
	public void theDotsMayComeOneByOne() throws Exception {
		board(ID, NARROW);
		Store.prefs(k).edit().putInt(Braille.PAUSE, 600).commit();
		after("");
		cells("4", "1");
		assertEquals("1 4   c", v.tips.get(0).label);
		tap(Board.BACK, null);
		cells("1", "2");
		ShadowLooper.idleMainLooper(601, TimeUnit.MILLISECONDS);
		assertEquals("b", k.f.e.toString());
		cell("1");
		k.onFinishInputView(true);
		ShadowLooper.idleMainLooper(601, TimeUnit.MILLISECONDS);
		assertEquals("b", k.f.e.toString());
	}

	/** On an open screen each hand has its side. */
	@Test
	public void theHandsStandApart() throws Exception {
		board(ID, OPEN);
		shot(fr, "braille-open");
		assertTrue(dot('4')[0] - dot('1')[0] > OPEN / 2);
		after("");
		cell("145");
		assertEquals("d", k.f.e.toString());
	}

	@Test
	public void theTrainingNamesTheDots() throws Exception {
		Store.choose(RuntimeEnvironment.getApplication(), ID);
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		java.lang.reflect.Field told = Practice.class.getDeclaredField("told");
		told.setAccessible(true);
		android.widget.TextView t = (android.widget.TextView) told.get(p);
		assertEquals("« e » : points 1 5", t.getText().toString());
		p.value(Way.value("15"));
		assertEquals("« s » : points 2 3 4", t.getText().toString());
	}
}

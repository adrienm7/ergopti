package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** French braille of six dots: the cells, the signs before them, and the fingers that make them. */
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

	@Test
	public void everyCellIsWritten() throws Exception {
		board(ID, NARROW);
		Store.prefs(k).edit().putString("corrects", "never").commit();
		shot(fr, "braille");
		for (int i = 0; i < Shared.Braille.LETTERS_TEXT.length; i++) {
			after("");
			v.shift = 0;
			cell(Shared.Braille.LETTERS_DOTS[i]);
			assertEquals(Shared.Braille.LETTERS_DOTS[i], Shared.Braille.LETTERS_TEXT[i], k.f.e.toString());
		}
		for (int i = 0; i < Shared.Braille.PAIRS_TEXT.length; i++) {
			after("");
			cells(Shared.Braille.PAIRS_DOTS[i].split(" "));
			assertEquals(Shared.Braille.PAIRS_TEXT[i], k.f.e.toString());
		}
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

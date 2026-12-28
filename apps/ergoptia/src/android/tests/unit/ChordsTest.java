package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;

/** Eight fingers on an open screen. */
@Config(sdk = 34, qualifiers = "w700dp-h780dp-xhdpi")
public class ChordsTest extends BigBench {

	private static final String ID = "board-chords";

	private void chord(String fingers) throws Exception {
		List<float[]> at = new ArrayList<float[]>();
		for (char f : fingers.toCharArray())
			for (Board.Key q : keys())
				if (
					q.kind == Board.CHAR &&
					layout()
						.at(q.code, 0)
						.equals(Way.value(String.valueOf(f)))
				) at.add(middle(q));
		for (int n = 1; n <= at.size(); n++) send(
			n == 1 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_POINTER_DOWN | ((n - 1) << 8),
			at.subList(0, n)
		);
		for (int n = at.size(); n > 0; n--) send(
			n == 1 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_POINTER_UP | ((n - 1) << 8),
			at.subList(0, n)
		);
	}

	private void send(int action, List<float[]> at) {
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[at.size()];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[at.size()];
		for (int i = 0; i < who.length; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = i;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = at.get(i)[0];
			where[i].y = at.get(i)[1];
		}
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, who.length, who, where, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	@Test
	public void everyChordIsItsLetter() throws Exception {
		board(ID, OPEN);
		Store.prefs(k).edit().putString("corrects", "never").commit();
		shot(fr, "chords");
		for (int i = 0; i < Shared.Chords.SIGNS_TEXT.length; i++) {
			after("");
			v.shift = 0;
			chord(Shared.Chords.SIGNS_FINGERS[i]);
			assertEquals(Shared.Chords.SIGNS_FINGERS[i], Shared.Chords.SIGNS_TEXT[i], k.f.e.toString());
		}
		after("");
		chord("12345678");
		assertEquals("no letter takes all the fingers", "", k.f.e.toString());
		after("ab");
		tap(Board.BACK, null);
		tap(Board.SPACE, null);
		assertEquals("a ", k.f.e.toString());
	}

	@Test
	public void theFingersAreNamed() throws Exception {
		Store.choose(RuntimeEnvironment.getApplication(), ID);
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		java.lang.reflect.Field told = Practice.class.getDeclaredField("told");
		told.setAccessible(true);
		assertEquals("« e » : index gauche", ((android.widget.TextView) told.get(p)).getText().toString());
		board(ID, OPEN);
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		assertEquals("auriculaire gauche", ((Spoken.Part) ((List<?>) m.invoke(v)).get(0)).name);
	}
}

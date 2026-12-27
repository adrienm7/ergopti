package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;

/** Letters written by loops around a circle: what each writes, one line for a word, and what is let go. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class LoopsTest extends BigBench {

	private static final String ID = "board-loops";
	private static final double SIDE = Math.PI / 3;
	private float x, y, rest;

	private void open(String text) throws Exception {
		board(ID, NARROW);
		Store.prefs(k).edit().putString("corrects", "never").putInt("tips", 0).commit();
		settle();
		after(text);
		Board.Key area = area();
		float[] at = middle(area);
		x = at[0];
		y = at[1];
		float half = Math.min(area.w * (float) g("unit"), area.h * (float) g("rowH")) / 2;
		rest = half * .3f;
	}

	private Board.Key area() throws Exception {
		for (Board.Key q : keys()) if (q.kind == Board.CHAR) return q;
		throw new AssertionError();
	}

	private void to(int action, double angle, float far) {
		ev(action, x + far * rest * (float) Math.sin(angle), y - far * rest * (float) Math.cos(angle));
	}

	private void down() {
		to(MotionEvent.ACTION_DOWN, 0, 0);
	}

	private void up() {
		to(MotionEvent.ACTION_UP, 0, 0);
	}

	/** Out by a side, around, and back, with this many points for each side turned. */
	private void loop(double side, double turn, int points) {
		int n = (int) Math.max(1, Math.ceil(Math.abs(turn) * points));
		for (int i = 0; i <= n; i++) to(MotionEvent.ACTION_MOVE, (side + (turn * i) / n) * SIDE, 1.7f);
		to(MotionEvent.ACTION_MOVE, 0, 0);
	}

	private void loop(int i) {
		loop(i / 7, (i % 7) - 3, 4);
	}

	private static int of(char c) {
		return Arrays.asList(Shared.Loops.LETTERS).indexOf(String.valueOf(c));
	}

	private void word(String w) {
		down();
		for (char c : w.toCharArray()) loop(of(c));
		up();
	}

	private String text() {
		return k.f.e.toString();
	}

	@Test
	public void everyLoopIsItsLetter() throws Exception {
		open("");
		shot(fr, "loops");
		assertEquals(42, Shared.Loops.LETTERS.length);
		for (int i = 0; i < Shared.Loops.LETTERS.length; i++) {
			after("");
			v.shift = 0;
			down();
			loop(i);
			assertEquals("the letter comes before the finger lifts", Shared.Loops.LETTERS[i], text());
			up();
			assertEquals(Shared.Loops.LETTERS[i], text());
		}
	}

	@Test
	public void aWordIsOneLine() throws Exception {
		open("");
		word("bonjour");
		tap(Board.SPACE, null);
		word("été");
		assertEquals("bonjour été", text());
		tap(Board.BACK, null);
		assertEquals("bonjour ét", text());
	}

	/** Fast, the phone sees few points: the line between two of them counts as the finger does. */
	@Test
	public void aFastFingerIsFollowed() throws Exception {
		open("");
		down();
		for (char c : "test".toCharArray()) loop(of(c) / 7, (of(c) % 7) - 3, 1);
		up();
		assertEquals("test", text());
		after("");
		down();
		to(MotionEvent.ACTION_MOVE, 0, 1.7f);
		// Through the circle in one step: a loop ends, another begins.
		to(MotionEvent.ACTION_MOVE, Math.PI, 1.7f);
		to(MotionEvent.ACTION_MOVE, 0, 0);
		up();
		assertEquals(Shared.Loops.LETTERS[3] + Shared.Loops.LETTERS[24], text());
	}

	/** Neither a side cut near its middle nor a finger that trembles on the circle changes a letter. */
	@Test
	public void aLooseLoopIsRead() throws Exception {
		open("");
		for (double off : new double[] { -.4, .4 }) {
			after("");
			down();
			loop(of('a') / 7 + off, 0, 4);
			loop(2 + off, 1, 4);
			up();
			assertEquals("" + off, "a" + Shared.Loops.LETTERS[18], text());
		}
		after("");
		down();
		for (float far : new float[] { 1.05f, .95f, 1.05f, .9f, 1.7f }) to(MotionEvent.ACTION_MOVE, 0, far);
		to(MotionEvent.ACTION_MOVE, 0, 0);
		up();
		assertEquals("one letter", Shared.Loops.LETTERS[3], text());
	}

	@Test
	public void whatIsNoLoopWritesNothing() throws Exception {
		open("");
		down();
		up();
		assertEquals("a touch", "", text());
		down();
		loop(0, 5, 4);
		up();
		assertEquals("too far around", "", text());
		down();
		to(MotionEvent.ACTION_MOVE, 0, 1.7f);
		to(MotionEvent.ACTION_UP, 0, 1.7f);
		assertEquals("lifted before it came back", "", text());
		down();
		loop(of('a'));
		k.onFinishInputView(true);
		assertTrue(((Map<?, ?>) g("fingers")).isEmpty());
	}

	/** Off until asked for: a finger lifted to think would else cut the word. */
	@Test
	public void liftingMayWriteASpace() throws Exception {
		open("");
		word("on");
		assertEquals("on", text());
		Store.prefs(k).edit().putBoolean(Loops.SPACES, true).commit();
		word("a");
		assertEquals("ona ", text());
		down();
		up();
		assertEquals("a touch is no word", "ona ", text());
	}

	@Test
	public void capitalsDigitsAndSigns() throws Exception {
		open("");
		tap(Board.SHIFT, null);
		word("bon");
		assertEquals("Bon", text());
		after("");
		tap(Board.ALT, null);
		shot(fr, "loops-signs");
		// The key of the signs is for one: the letter after it is a letter, on the same line.
		down();
		loop(3);
		loop(of('a'));
		up();
		assertEquals("1a", text());
		after("");
		tap(Board.ALT, null);
		tap(Board.ALT, null);
		for (int i = 0; i < Shared.Loops.SIGNS.length; i++) {
			after("");
			down();
			loop(i);
			up();
			assertEquals(Shared.Loops.SIGNS[i], text());
		}
	}

	/** What is drawn while the finger goes around: its line and the letter it would write. */
	@Test
	public void theLetterIsSeenBefore() throws Exception {
		open("");
		down();
		to(MotionEvent.ACTION_MOVE, 0, 1.7f);
		to(MotionEvent.ACTION_MOVE, SIDE / 2, 1.8f);
		to(MotionEvent.ACTION_MOVE, SIDE, 1.7f);
		shot(fr, "loops-drawn");
		Object f = ((Map<?, ?>) g("fingers")).values().iterator().next();
		java.lang.reflect.Field loop = f.getClass().getDeclaredField("loop");
		loop.setAccessible(true);
		assertEquals(4, ((Loop) loop.get(f)).now());
		assertTrue(((Loop) loop.get(f)).isOut());
		to(MotionEvent.ACTION_MOVE, 0, 0);
		up();
		assertEquals(Shared.Loops.LETTERS[4], text());
	}

	@Test
	public void theCircleHasTheSizeAskedFor() throws Exception {
		open("");
		Store.prefs(k).edit().putInt(Loop.REST, 45).commit();
		down();
		to(MotionEvent.ACTION_MOVE, 0, 1.4f);
		to(MotionEvent.ACTION_MOVE, 0, 0);
		up();
		assertEquals("still inside", "", text());
	}

	@Test
	public void theLeftHandHasTheSameLoops() throws Exception {
		open("");
		float right = x;
		Store.prefs(k).edit().putInt("handFold", 1).commit();
		settle();
		x = middle(area())[0];
		assertTrue("the area moved", x > right);
		word("les");
		assertEquals("les", text());
	}

	@Test
	public void theTrainingDrawsTheLoop() throws Exception {
		Store.choose(RuntimeEnvironment.getApplication(), ID);
		Practice p = Robolectric.buildActivity(Practice.class).setup().visible().get();
		java.lang.reflect.Field told = Practice.class.getDeclaredField("told");
		told.setAccessible(true);
		android.widget.TextView t = (android.widget.TextView) told.get(p);
		java.lang.reflect.Field title = Practice.class.getDeclaredField("title");
		title.setAccessible(true);
		assertEquals("Boucles autour d’un cercle", ((android.widget.TextView) title.get(p)).getText().toString());
		assertEquals("« e » : sortir en haut à droite, revenir", t.getText().toString());
		shot(p.getWindow().getDecorView(), "loops-practice");
		p.value(Loops.ended(Way.value("@"), of('e')));
		assertTrue(t.getText().toString().startsWith("« s » : "));
		p.value(Loops.ended(Way.value("@"), Loop.NONE));
		assertTrue(t.getText().toString().startsWith("Aucune lettre. "));
		Store.prefs(p).edit().putBoolean(Loops.SPACES, true).commit();
		p.value(Loops.lifted(Way.value("@")));
		assertTrue("no word asks for a space", t.getText().toString().startsWith("Aucune lettre. "));
		assertEquals(
			"sortir en haut, tourner d’un secteur dans l’autre sens, revenir",
			new Loops(Store.prefs(p), null).how("d")
		);
	}

	@Test
	public void aScreenReaderNamesTheArea() throws Exception {
		open("");
		assertEquals("Cercle d’où une boucle écrit une lettre", Way.said(layout().at(area().code, 0)));
		assertEquals("Cercle d’où une boucle écrit un chiffre ou un signe", Way.said(layout().at(area().code, 2)));
		k.value(Way.value("@"));
		assertEquals("", text());
	}
}

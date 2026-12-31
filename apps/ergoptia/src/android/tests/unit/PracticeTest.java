package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** The training on big keys: what it asks for, and what it keeps. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class PracticeTest extends Bench {

	private Practice open(String board) {
		Store.choose(RuntimeEnvironment.getApplication(), board);
		return Robolectric.buildActivity(Practice.class).setup().get();
	}

	private static List<String> texts(View v) {
		List<String> l = new ArrayList<String>();
		if (v instanceof TextView) l.add(((TextView) v).getText().toString());
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) l.addAll(
			texts(((ViewGroup) v).getChildAt(i))
		);
		return l;
	}

	private static String all(Practice p) {
		return String.join("|", texts(p.findViewById(android.R.id.content)));
	}

	private static Object read(Practice p, String name) throws Exception {
		java.lang.reflect.Field f = Practice.class.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(p);
	}

	private static View button(View v, String name) {
		if (
			v instanceof TextView && v.hasOnClickListeners() && ((TextView) v).getText().toString().startsWith(name)
		) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View found = button(((ViewGroup) v).getChildAt(i), name);
			if (found != null) return found;
		}
		return null;
	}

	/** Writes every word of the stage as the keys would. */
	@SuppressWarnings("unchecked")
	private static void finish(Practice p) throws Exception {
		for (String w : new ArrayList<String>((List<String>) read(p, "words")))
			for (char c : w.toCharArray()) {
				android.os.SystemClock.setCurrentTimeMillis(android.os.SystemClock.uptimeMillis() + 250);
				p.touched(String.valueOf(c), 0, 0);
			}
	}

	@Test
	public void theStagesFollowEachOtherAndAreKept() throws Exception {
		Practice p = open("board-thumb-fr");
		assertTrue(all(p), all(p).startsWith("Les appuis|"));
		assertTrue(all(p), all(p).contains("« e » : un appui"));
		shot(p.findViewById(android.R.id.content), "practice-touch");
		p.touched("x", 0, 0);
		assertTrue(all(p), all(p).contains("Lu « x ». « e »"));
		finish(p);
		assertTrue(all(p), all(p).contains("Bravo") && all(p).contains("lettres par minute, 1 erreur"));
		assertEquals(1, Store.prefs(p).getInt(Practice.DONE + "board-thumb-fr", 0));
		assertTrue(Store.prefs(p).getInt(Practice.BEST + "board-thumb-fr", 0) > 0);
		button(p.findViewById(android.R.id.content), "Suite").performClick();
		assertTrue(all(p), all(p).startsWith("Les glissés|"));
		finish(p);
		button(p.findViewById(android.R.id.content), "Suite").performClick();
		assertTrue(all(p), all(p).startsWith("Les majuscules|") && all(p).contains("« P » : un cercle sur sa touche"));
		finish(p);
		assertTrue(all(p), all(p).contains("sans erreur"));
		assertNotNull(button(p.findViewById(android.R.id.content), "Recommencer"));
		assertFalse("it stays on this phone", Backup.write(p).contains("practice"));
	}

	@Test
	public void aSlideShowsItsWay() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putInt(Practice.DONE + "board-thumb-fr", 1)
			.commit();
		Practice p = open("board-thumb-fr");
		String w = ((List<?>) read(p, "words")).get(0).toString();
		KeyboardView keys = (KeyboardView) read(p, "keys");
		for (int i = 0; i < w.length() && !all(p).contains("glissé vers le"); i++) p.touched(w.substring(i, i + 1), 0, 0);
		assertTrue(all(p), all(p).contains("un glissé vers"));
		shot(p.findViewById(android.R.id.content), "practice-slide");
		button(p.findViewById(android.R.id.content), "Passer à la main gauche").performClick();
		ShadowLooper.idleMainLooper();
		assertNotNull(button(p.findViewById(android.R.id.content), "Passer à la main droite"));
		assertEquals(1, Store.prefs(p).getInt("handFold", 0));
		assertTrue(keys.placed().get(0).x > 0);
	}

	/** The words tell the letters of a group: a touch on it is all there is to learn. */
	@Test
	public void groupsAreTouched() throws Exception {
		Practice p = open("board-nine");
		assertTrue(all(p), all(p).contains(" : un appui"));
		p.touched("\u0002yz", 0, 0);
		assertTrue(all(p), all(p).contains("Une autre touche"));
		finish(p);
		assertNotNull(button(p.findViewById(android.R.id.content), "Recommencer"));
	}

	@Test
	public void everyBoardHasWords() throws Exception {
		for (Store.Item t : Store.items(RuntimeEnvironment.getApplication())) {
			if (!t.id.startsWith(Big.NAMED)) continue;
			// One button has nothing to learn.
			if (!Store.layout(RuntimeEnvironment.getApplication(), t.id).big.teaches()) continue;
			for (int stage = 0; stage < 3; stage++) {
				Store.prefs(RuntimeEnvironment.getApplication())
					.edit()
					.putInt(Practice.DONE + t.id, stage)
					.commit();
				Practice p = open(t.id);
				finish(p);
				assertTrue(t.id, all(p).contains("Bravo"));
				p.finish();
			}
		}
	}

	@Test
	public void aUsualLayoutHasTheWordsOfTheDay() throws Exception {
		Practice p = open(Shared.Defaults.LAYOUT);
		assertFalse(p.isFinishing());
		java.lang.reflect.Field f = Practice.class.getDeclaredField("words");
		f.setAccessible(true);
		List<?> asked = (List<?>) f.get(p);
		// The very words the widget of the exercise shows that day, all of them.
		Layout l = Store.layout(p);
		assertEquals(Practice.today(l, Figures.of(p, System.currentTimeMillis()).today), asked);
		for (int day = 0; day < Shared.Practice.WORDS.length; day++) for (String word : Practice.today(l, day))
			assertFalse("no key writes the hyphen of " + word, word.contains("-"));
		assertEquals(Shared.Widgets.LIMITS_EXERCISE_WORDS, asked.size());
	}

	@Test
	public void anotherAlphabetIsAskedItsOwnLetters() {
		Practice p = open("jcuken");
		assertFalse(p.isFinishing());
		assertTrue(Practice.today(Store.layout(p), 0).isEmpty());
	}

	/** The bar offers it once, when the text is empty. */
	@Test
	public void theBarOffersItOnce() throws Exception {
		start(780);
		Store.choose(k, "board-thumb-fr");
		settle();
		after("");
		assertTrue(bar(), bar().contains("Apprendre les gestes"));
		v.tips.get(0).run();
		assertEquals(
			Practice.class.getName(),
			Shadows.shadowOf(RuntimeEnvironment.getApplication()).getNextStartedActivity().getComponent().getClassName()
		);
		after("");
		assertFalse(bar(), bar().contains("Apprendre"));
	}

	/** Its keys are the real ones: a finger that slides there is read as anywhere. */
	@Test
	public void aFingerWritesThere() throws Exception {
		Practice p = open("board-thumb-fr");
		KeyboardView keys = (KeyboardView) read(p, "keys");
		int before = (Integer) read(p, "missed");
		long t = android.os.SystemClock.uptimeMillis();
		for (int a : new int[] { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP })
			keys.dispatchTouchEvent(MotionEvent.obtain(t, t, a, keys.getWidth() / 8f, keys.getHeight() / 8f, 0));
		assertEquals("« o » is not « e »", before + 1, read(p, "missed"));
	}
}

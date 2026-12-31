package keyboard;

import static org.junit.Assert.*;

import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;

/** The training where a key has nothing to write, and what it says of mistakes and records. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class PracticeLimitsTest extends Bench {

	private static String all(View v) {
		if (v instanceof TextView) return ((TextView) v).getText() + "|";
		StringBuilder b = new StringBuilder();
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) b.append(
			all(((ViewGroup) v).getChildAt(i))
		);
		return b.toString();
	}

	private static String all(Practice p) {
		return all(p.findViewById(android.R.id.content));
	}

	private static Practice open() {
		Store.choose(RuntimeEnvironment.getApplication(), "board-thumb-fr");
		return Robolectric.buildActivity(Practice.class).setup().get();
	}

	@SuppressWarnings("unchecked")
	private void finish(Practice p, String wrong) throws Exception {
		for (String s : wrong.split("")) p.value(s);
		for (String w : new ArrayList<String>((List<String>) read(p)))
			for (char c : w.toCharArray()) {
				ShadowClock.pass(250);
				p.value("" + c);
			}
	}

	private static Object read(Practice p) throws Exception {
		java.lang.reflect.Field f = Practice.class.getDeclaredField("words");
		f.setAccessible(true);
		return f.get(p);
	}

	/** The clock of a test, which stands still by itself. */
	private static final class ShadowClock {

		static void pass(int ms) {
			org.robolectric.shadows.ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(ms));
		}
	}

	/** The keys that write nothing neither count as mistakes nor move to the next letter; the one that closes, closes. */
	@Test
	public void theOtherKeysDoNothing() {
		Practice p = open();
		String was = all(p);
		KeyboardView.Host h = p;
		h.enter();
		h.back();
		h.move(1);
		h.tab();
		h.nextKeyboard();
		assertNull(h.above(3));
		assertTrue(h.others().isEmpty());
		h.changes(null);
		h.keyboards();
		h.word();
		h.emojis();
		h.list();
		h.settings();
		h.tool(1);
		h.voice();
		h.speak();
		h.clips();
		h.paste("texte");
		h.act("undo");
		h.edit("KeyF");
		assertEquals(was, all(p));
		assertFalse(p.isFinishing());
		h.hide();
		assertTrue(p.isFinishing());
	}

	/** No mistake, one, several; then a better time than before, or not. */
	@Test
	public void howAStageWent() throws Exception {
		String[] wrong = { "", "~", "~~" },
			said = { "sans erreur", "1 erreur", "2 erreurs" };
		for (int i = 0; i < wrong.length; i++) {
			Practice p = open();
			if (wrong[i].isEmpty()) {
				for (String w : new ArrayList<String>(words(p)))
					for (char c : w.toCharArray()) {
						ShadowClock.pass(250);
						p.value("" + c);
					}
			} else finish(p, wrong[i]);
			assertTrue(all(p), all(p).contains(said[i]));
			assertTrue(all(p), all(p).contains(i == 0 ? "sans erreur|" : ". Meilleur résultat"));
			p.finish();
		}
		// Slower than ever.
		Practice p = open();
		for (String w : new ArrayList<String>(words(p)))
			for (char c : w.toCharArray()) {
				ShadowClock.pass(5000);
				p.touched("" + c, 0, 0);
			}
		assertTrue(all(p), all(p).contains(". Meilleur résultat : "));
	}

	@SuppressWarnings("unchecked")
	private List<String> words(Practice p) throws Exception {
		return (List<String>) read(p);
	}

	/** What the training keeps is told apart from the settings of the user. */
	@Test
	public void whatItKeeps() {
		for (String k : new String[] { Practice.DONE + "x", Practice.BEST + "x", Practice.OFFERED })
			assertTrue(Practice.local(k));
		assertFalse(Practice.local("layout"));
	}
}

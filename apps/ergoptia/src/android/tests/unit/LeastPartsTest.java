package keyboard;

import static org.junit.Assert.*;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The small parts at their limits: a movement of one point, a list with nothing in it, a place already taken. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class LeastPartsTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	/** The texts a way of writing gave. */
	private static final class Told implements Way.Host {

		final StringBuilder all = new StringBuilder();

		public void wrote(String text) {
			all.append(text);
		}

		public void waits() {}

		public void refused() {
			all.append('?');
		}
	}

	// ----- Ways of writing -----

	/** What each key of these ways shows and says. */
	@Test
	public void theKeysOfTheWays() {
		String[][] all = {
			{ Way.value("~"), Shared.Texts.PEN_ZONE.replace("{what}", Shared.Texts.SIGNS_LETTER) },
			{ Way.value("#"), Shared.Texts.PEN_ZONE.replace("{what}", Shared.Texts.SIGNS_DIGIT) },
			{ Way.value("_"), "·  –" },
			{ Way.value("."), "·" },
			{ Way.value("-"), "–" },
		};
		for (String[] one : all) assertEquals(one[1], Way.show(one[0]));
		assertEquals("Point 4", Way.said(Way.value("4")));
		assertEquals("Trait", Way.said(Way.value("-")));
		assertEquals("Point, ou trait si l’appui dure", Way.said(Way.value("_")));
		List<Integer> loops = new ArrayList<>();
		for (char x = 33; x < 127; x++) if (Loops.draws(Way.value("" + x))) {
			loops.add((int) x);
			assertEquals("↻", Way.show(Way.value("" + x)));
			assertTrue(Way.said(Way.value("" + x)).startsWith("Cercle"));
		}
		assertEquals("letters, then signs", 2, loops.size());
	}

	/** A finger that stays where it landed adds nothing to the letter; Backspace twice forgets the letter only once. */
	@Test
	public void aPenThatStays() {
		String[] read = new String[2];
		for (int i = 0; i < 2; i++) {
			Told told = new Told();
			Pen pen = new Pen(prefs(), c.getAssets(), new HashMap<Character, Float>(), told);
			String at = i == 0 ? "" : "" + (char) 40 + (char) 40 + (char) 40 + (char) 40;
			pen.takes("~");
			pen.takes("~" + (char) 40 + (char) 40 + at + (char) 40 + (char) 200);
			read[i] = pen.offers().toString();
			pen.end();
			assertEquals(1, told.all.length());
			assertFalse("the letter is written: the field erases it", pen.back());
			assertFalse(pen.back());
		}
		assertEquals(read[0], read[1]);
	}

	/** The circle writes capitals as the keys do, and shows the line of each loop, the straight one too. */
	@Test
	public void theCircleOfLoops() {
		LoopFace face = new LoopFace(100, 100, 100, 30);
		StringBuilder[] said = { new StringBuilder(), new StringBuilder() };
		String v = null;
		for (char x = 33; v == null; x++) if (
			Loops.draws(Way.value("" + x)) && Loops.text(Way.value("" + x), 0).matches("\\p{L}")
		) v = Way.value("" + x);
		Canvas canvas = new Canvas(Bitmap.createBitmap(200, 200, Bitmap.Config.ARGB_8888));
		for (int i = 0; i < 2; i++) {
			final StringBuilder to = said[i];
			face.letters(v, i == 1, 1, 0xff000000, 0xff808080, (text, x, y, size, color, bold) -> to.append(text));
			face.chosen(canvas, new Paint(), v, 0, i == 1, 0xff000000, 0xffffffff, 2, (text, x, y, size, color, bold) ->
				to.append(text)
			);
		}
		assertNotEquals(said[0].toString(), said[1].toString());
		assertEquals(Hotstrings.upper(said[0].toString()), said[1].toString());
		android.graphics.RectF straight = new android.graphics.RectF(),
			round = new android.graphics.RectF();
		face.way(Loop.MOST).computeBounds(straight, true);
		face.way(Loop.MOST + 2).computeBounds(round, true);
		assertTrue("a turn takes more room", round.width() > straight.width());
	}

	// ----- Words -----

	/** « œ » before u or i, in French alone, and only for a word that exists. */
	@Test
	public void theOrderOfALigature() throws Exception {
		start(1170);
		ready();
		for (String[] one : new String[][] {
			{ "cœru ", "cœur " },
			{ "zœqu ", "zœqu " },
			{ "cœur ", "cœur " },
		}) {
			k.f.e.clear();
			field(k.i.inputType);
			write("le " + one[0]);
			assertEquals("le " + one[1], k.f.e.toString());
		}
	}

	/** Nothing is expected after a text while no word is there. */
	@Test
	public void nothingIsExpected() {
		Predictor p = new Predictor(c);
		assertTrue(p.expected("bonjour ", 3).isEmpty());
	}

	/** Words sent away leave every list. */
	@Test
	public void wordsSentAway() {
		Learned l = new Learned(c);
		for (int i = 0; i < 5; i++) for (String x : new String[] { "le Zorglub", "le Zorglub vert" }) l.typed(x);
		l.ban("vert");
		assertFalse(l.owns("vert"));
		assertTrue(l.owns("Zorglub"));
		assertFalse(l.known().contains("vert"));
		for (ergopti.dictionary.LearnedCore.Entry e : l.all()) assertNotEquals("vert", e.word);
		assertEquals("[]", l.next("le Zorglub ! ", 3).toString());
		assertEquals("[]", l.next("... ", 3).toString());
	}

	/** What is dictated keeps its distance from a word that follows, and from nothing else. */
	@Test
	public void theWordsBesideTheSpeech() {
		Speech s = new Speech(c);
		s.begins("", 0);
		assertEquals("bonjour ", s.ends("bonjour", "monde"));
		assertEquals("bonjour", s.ends("bonjour", " monde"));
		assertEquals("bonjour", s.ends("bonjour", ""));
		assertEquals("bonjour", s.ends("bonjour", ", monde"));
		assertEquals("", s.ends("", "monde"));
		Dictated f = new Dictated("fr-FR");
		for (String x : new String[] { "'", "a'", "1'", "l’", " ’" }) assertNotNull(f.signed(x + " point", true));
	}

	// ----- Lists and places -----

	/** Rows that light in turn: with no row, nothing turns and nothing is pressed. */
	@Test
	public void nothingToLight() {
		int[] seen = new int[2];
		List<List<Integer>> rows = new ArrayList<>();
		Scan s = new Scan(
			prefs(),
			new Scan.Host() {
				public List<List<Integer>> rows() {
					return rows;
				}

				public void press(int what) {
					seen[0]++;
				}

				public void lit() {
					seen[1]++;
				}
			}
		);
		s.start();
		ShadowLooper.idleMainLooper(20, java.util.concurrent.TimeUnit.SECONDS);
		assertEquals(0, seen[0]);
		int lit = seen[1];
		rows.add(Arrays.asList(1, 2));
		rows.add(Arrays.asList(3));
		s.start();
		ShadowLooper.idleMainLooper(20, java.util.concurrent.TimeUnit.SECONDS);
		assertTrue("the same rows light once there are some", seen[1] > lit);
		s.stop();
	}

	/** The width of the keyboard by its place. */
	@Test
	public void theWidthOfAPlace() {
		Stand s = new Stand(prefs(), Posture.UPRIGHT);
		float[] all = new float[Shared.Modes.MODES_ID.length];
		for (int i = 0; i < all.length; i++) {
			s.use(Shared.Modes.MODES_ID[i]);
			s.set(Stand.SIDE_WIDTH, 280);
			s.set(Stand.FLOAT_WIDTH, 310);
			all[i] = s.width(1000, 2);
		}
		assertArrayEquals(new float[] { 1000, 560, 560, 1000, 620 }, all, 0);
		assertEquals(300, s.width(300, 2), 0);
	}

	/** The card of the places: its sliders write in the unit of their setting, and its button forgets all of them. */
	@Test
	public void theCardOfThePlaces() {
		Stand s = new Stand(prefs(), Posture.UPRIGHT);
		s.use(Stand.FLOAT);
		Activity a = Robolectric.buildActivity(Reglages.class).setup().get();
		LinearLayout l = new LinearLayout(a);
		Ui ui = new Ui(a);
		int[] again = new int[1];
		ui.begin(l);
		Stands.settings(
			ui,
			Posture.UPRIGHT,
			true,
			new Act() {
				void run() {
					again[0]++;
				}
			}
		);
		List<SeekBar> bars = new ArrayList<>();
		List<TextView> texts = new ArrayList<>();
		walk(l, bars, texts);
		assertEquals(4, bars.size());
		for (SeekBar b : bars) {
			SeekBar.OnSeekBarChangeListener on = Shadows.shadowOf(b).getOnSeekBarChangeListener();
			int was = prefs().getAll().hashCode();
			on.onProgressChanged(b, 1, false);
			assertEquals("the page itself chooses nothing", was, prefs().getAll().hashCode());
			on.onProgressChanged(b, 10, true);
		}
		assertEquals(Stand.LEAST + 40, s.floatWidth());
		assertEquals(100, s.floatX());
		assertEquals(100, s.floatY());
		for (TextView t : texts)
			if ("Remettre d’origine".contentEquals(t.getText())) {
				View w = t;
				while (!w.performClick()) w = (View) w.getParent();
			}
		assertEquals(1, again[0]);
		assertFalse(s.chosen());
	}

	/** On a screen too small for two halves, the card says why the mode for the thumbs does nothing. */
	@Test
	public void noRoomForTheThumbs() {
		Activity a = Robolectric.buildActivity(Reglages.class).setup().get();
		for (boolean parts : new boolean[] { true, false }) {
			LinearLayout l = new LinearLayout(a);
			Ui ui = new Ui(a);
			ui.begin(l);
			Stands.settings(
				ui,
				Posture.UPRIGHT,
				parts,
				new Act() {
					void run() {}
				}
			);
			List<TextView> texts = new ArrayList<>();
			walk(l, new ArrayList<>(), texts);
			boolean says = false;
			for (TextView t : texts) says |= Shared.Modes.TEXTS_NO_THUMBS.contentEquals(t.getText());
			assertEquals(!parts, says);
		}
	}

	private static void walk(View w, List<SeekBar> bars, List<TextView> texts) {
		if (w instanceof SeekBar) bars.add((SeekBar) w);
		else if (w instanceof TextView) texts.add((TextView) w);
		else if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) walk(
			((ViewGroup) w).getChildAt(i),
			bars,
			texts
		);
	}

	/** Over the keys, the button under the places leads to the settings. */
	@Test
	public void fromThePlacesToTheSettings() {
		int[] seen = new int[1];
		Stands.Host none = new Stands.Host() {
			public void chosen(String mode) {}

			public Act resizes() {
				return null;
			}
		};
		Stands.Over o = new Stands.Over(c, Palette.of(c), new Stand(prefs(), Posture.UPRIGHT), true, none, () -> seen[0]++);
		List<TextView> texts = new ArrayList<>();
		walk(o, new ArrayList<>(), texts);
		for (TextView t : texts) if (Shared.Modes.TEXTS_SIZES.contentEquals(t.getText())) t.performClick();
		assertEquals(1, seen[0]);
	}

	/** Only the last changes can be taken back, the last one first. */
	@Test
	public void manyChangesTakenBack() {
		Activity a = Robolectric.buildActivity(Reglages.class).setup().get();
		UndoBar bar = new UndoBar(new Ui(a));
		StringBuilder back = new StringBuilder();
		int all = 60;
		for (int i = 0; i < all; i++) {
			int at = i;
			bar.offer(
				"n° " + i,
				new Act() {
					void run() {
						back.append(at).append(' ');
					}
				}
			);
		}
		List<TextView> texts = new ArrayList<>();
		walk(bar, new ArrayList<>(), texts);
		assertEquals("n° 59", "" + texts.get(0).getText());
		TextView undo = null;
		for (TextView t : texts) if ("Annuler".contentEquals(t.getText())) undo = t;
		for (int i = 0; i < all; i++) if (bar.getVisibility() == View.VISIBLE) undo.performClick();
		assertTrue(back.toString(), back.toString().startsWith("59 58 57 "));
		assertFalse("the oldest are forgotten", back.toString().endsWith(" 0 "));
	}

	/** A panel opens above what it is about, or under it at the top of the page. */
	@Test
	public void thePlaceOfAPanel() {
		for (boolean top : new boolean[] { false, true }) {
			FrameLayout page = new FrameLayout(c),
				body = new FrameLayout(c);
			View near = new View(c),
				content = new View(c);
			body.addView(near, new FrameLayout.LayoutParams(100, 100, top ? 48 : 80));
			page.addView(body, new FrameLayout.LayoutParams(-1, -1));
			page.measure(View.MeasureSpec.makeMeasureSpec(1000, 1 << 30), View.MeasureSpec.makeMeasureSpec(2000, 1 << 30));
			page.layout(0, 0, 1000, 2000);
			content.setMinimumHeight(200);
			content.setMinimumWidth(300);
			Floating f = new Floating(c, Palette.of(c), near, "Fermer");
			f.hold(content);
			f.over(page, body);
			page.measure(View.MeasureSpec.makeMeasureSpec(1000, 1 << 30), View.MeasureSpec.makeMeasureSpec(2000, 1 << 30));
			page.layout(0, 0, 1000, 2000);
			View panel = f.getChildAt(0);
			if (top) assertTrue("" + panel.getTop(), panel.getTop() >= near.getBottom());
			else assertTrue("" + panel.getBottom(), panel.getBottom() <= near.getTop());
		}
	}

	/** A device without a motor says that it does not vibrate; one that has it says nothing. */
	@Test
	public void aDeviceThatDoesNotVibrate() {
		Activity a = Robolectric.buildActivity(Reglages.class).setup().get();
		for (boolean motor : new boolean[] { true, false }) {
			android.os.Vibrator all = (
				(android.os.VibratorManager) c.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)
			).getDefaultVibrator();
			Shadows.shadowOf(all).setHasVibrator(motor);
			LinearLayout l = new LinearLayout(a);
			Ui ui = new Ui(a);
			ui.begin(l);
			FeelRows.tries(ui, new Feel(l));
			List<TextView> texts = new ArrayList<>();
			walk(l, new ArrayList<>(), texts);
			boolean said = false;
			for (TextView t : texts) said |= "Cet appareil ne vibre pas.".contentEquals(t.getText());
			assertEquals(!motor, said);
		}
	}
}

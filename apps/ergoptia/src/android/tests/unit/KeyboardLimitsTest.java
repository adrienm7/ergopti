package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.text.InputType;
import android.view.View;
import android.view.inputmethod.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.Test;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** The keyboard where an application answers little, or where a field changes between two keys. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeyboardLimitsTest extends Bench {

	private void open() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean("caps", false).commit();
		start(1170);
		ready();
	}

	private void fresh() {
		k.f.e.clear();
		again();
	}

	private void again() {
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
	}

	private Board.Key key(int kind, String letter) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == kind && (letter == null || letter.equals(((Layout) g("layout")).at(q.code, 0)))) return q;
		throw new AssertionError(kind + " " + letter);
	}

	private void letters(String all) throws Exception {
		for (char c : all.toCharArray()) tap(Board.CHAR, key(Board.CHAR, String.valueOf(c)).code);
	}

	/** Enter, pressed at its edge the nearest to a letter. */
	private void edge(String letter) throws Exception {
		Board.Key enter = key(Board.ENTER, null);
		float unit = (float) g("unit"),
			row = (float) g("rowH"),
			left = (float) g("side") + enter.x * unit,
			top = (float) g("keysTop") + enter.y * row;
		float[] to = at(Board.CHAR, key(Board.CHAR, letter).code);
		float x = Math.max(left + unit * .05f, Math.min(to[0], left + (enter.w - .05f) * unit)),
			y = Math.max(top + row * .05f, Math.min(to[1], top + (enter.h - .05f) * row));
		ev(0, x, y);
		ev(1, x, y);
		lay();
	}

	/** « par », a line break at the edge of its key, then « ing »: the finger meant « parking ». */
	private void cut() throws Exception {
		letters("par");
		edge("k");
	}

	private void ends() throws Exception {
		letters("ing");
		k.value(" ");
	}

	/** A field that does with a line break what it wants. */
	private final class Lines extends Fake {

		/** What stands instead of the break; the break itself for null. */
		String instead;
		boolean silent;

		Lines() {
			super(new View(k));
		}

		@Override
		public boolean commitText(CharSequence s, int at) {
			return super.commitText(instead != null && s.toString().equals("\n") ? instead : s, at);
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			return silent && e.toString().endsWith("\n") ? null : super.getTextBeforeCursor(n, flags);
		}
	}

	/** The word is put back together only where the break still stands after what the keys wrote. */
	@Test
	public void aBreakThatTheFieldDoesNotKeep() throws Exception {
		open();
		Lines f = new Lines();
		k.f = f;
		fresh();
		cut();
		ends();
		eq("parking ");
		fresh();
		f.instead = " / ";
		cut();
		ends();
		eq("par / ing ");
		fresh();
		f.instead = "";
		cut();
		assertEquals("par", f.e.toString());
		f.instead = null;
		fresh();
		f.silent = true;
		cut();
		f.silent = false;
		ends();
		eq("par\ning ");
		// The application rewrites the word as the line ends.
		fresh();
		f.instead = "4\n";
		cut();
		ends();
		eq("par4\ning ");
	}

	/** After the break, the same text in a field that wants no words, or under a layout of another language. */
	@Test
	public void aBreakBeforeAnotherField() throws Exception {
		open();
		fresh();
		cut();
		int was = k.i.inputType;
		k.i.inputType |= InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
		again();
		ends();
		eq("par\ning ");
		k.i.inputType = was;
		// A word sent away is offered no more.
		fresh();
		k.learned().ban("parking");
		cut();
		ends();
		eq("par\ning ");
		k.learned().allow("parking");
		fresh();
		cut();
		ends();
		eq("parking ");
		fresh();
		cut();
		set("layout", "qwertz");
		again();
		letters("ing");
		k.value(" ");
		eq("par\ning ");
	}

	/** In a field of one line, Enter at its edge sends, and no word is looked for around it. */
	@Test
	public void aFieldOfOneLine() throws Exception {
		open();
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		fresh();
		cut();
		assertNull(f(k, "broken"));
		k.i.inputType |= InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		fresh();
		letters("par");
		Fake f = k.f;
		k.f = null;
		edge("k");
		assertNull("no field any more", f(k, "broken"));
		k.f = f;
	}

	/** A word of the user's own is left as it is, even when it tells what the word before it was. */
	@Test
	public void anOwnWordTellsTheOneBefore() throws Exception {
		open();
		for (int i = 0; i < 5; i++) {
			fresh();
			write("chez zorblax ");
		}
		assertTrue(k.learned().owns("zorblax"));
		fresh();
		write("tu a ");
		eq("tu a ");
		write("zorblax ");
		eq("tu as zorblax ");
	}

	/** What was chosen for a field never lands in the next one. */
	@Test
	public void copiesReadyTooLate() throws Exception {
		open();
		Clips clips = (Clips) f(k, "clips");
		clips.add("un");
		Clips.Clip picture = new Clips.Clip();
		picture.picture = "none.png";
		picture.mime = "image/png";
		k.i.contentMimeTypes = new String[] { "image/jpeg" };
		for (boolean left : new boolean[] { true, false }) {
			fresh();
			k.give(Arrays.asList(clips.all.get(0), picture), "\n");
			for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("picture")) t.join();
			if (left) again();
			ShadowLooper.idleMainLooper();
			eq(left ? "" : "un");
		}
	}

	/** A field that refuses the question of Android 13 is asked the older one, as every field was before. */
	@Test
	@Config(sdk = { 26, 34 })
	public void aFieldThatKnowsTheOldQuestionAlone() throws Exception {
		k = Robolectric.buildService(K.class).create().get();
		List<Integer> asked = new ArrayList<Integer>();
		k.f = new Fake(new View(k)) {
			@Override
			public boolean requestCursorUpdates(int mode, int filter) {
				return false;
			}

			@Override
			public boolean requestCursorUpdates(int mode) {
				asked.add(mode);
				return true;
			}
		};
		k.onStartInput(k.i, false);
		k.onShowInputRequested(0, true);
		ShadowLooper.idleMainLooper(1, TimeUnit.SECONDS);
		assertEquals(Arrays.asList(InputConnection.CURSOR_UPDATE_IMMEDIATE), asked);
	}

	/** Before Android 13 no field tells its edges: what it says keeps the keys. */
	@Test
	@Config(sdk = 26)
	public void aFieldWithoutEdges() throws Exception {
		k = Robolectric.buildService(K.class).create().get();
		k.onUpdateCursorAnchorInfo(new CursorAnchorInfo.Builder().build());
		assertEquals(false, f(k, "outside"));
		List<ShadowLog.LogItem> all = ShadowLog.getLogsForTag("Clavier");
		assertTrue(all.get(all.size() - 1).msg.endsWith("is on the screen"));
	}

	/** A physical keyboard may write before the keys of the screen were ever asked for. */
	@Test
	public void aPhysicalKeyboardAlone() throws Exception {
		k = Robolectric.buildService(K.class).create().get();
		k.shown = false;
		k.f = new Fake(new View(k));
		k.onStartInput(k.i, false);
		StringBuilder wrote = new StringBuilder();
		for (int[] key : new int[][] {
			{ android.view.KeyEvent.KEYCODE_A, 30 },
			{ android.view.KeyEvent.KEYCODE_DEL, 14 },
			{ android.view.KeyEvent.KEYCODE_A, 30 },
			{ android.view.KeyEvent.KEYCODE_SPACE, 57 },
			{ android.view.KeyEvent.KEYCODE_ENTER, 28 },
		})
			for (int edge = 0; edge < 2; edge++) {
				android.view.KeyEvent e = new android.view.KeyEvent(0, 0, edge, key[0], 0, 0, -1, key[1]);
				boolean ours = edge == 0 ? k.onKeyDown(key[0], e) : k.onKeyUp(key[0], e);
				if (edge == 0 && ours) wrote.append(key[0]).append(" ");
			}
		assertEquals("Backspace and Enter are left to the application", "29 29 62 ", wrote.toString());
		eq("aa ");
	}

	/** The band above the keys is the application's, unless the keyboard already said which touches it takes. */
	@Test
	public void theBandAbove() throws Exception {
		open();
		k.setInputView(fr);
		Stage stage = (Stage) f(k, "stage");
		((View) stage.getParent()).setVisibility(View.VISIBLE);
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			stage.measure(
				View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(2580, View.MeasureSpec.AT_MOST)
			);
			stage.layout(0, 0, stage.getMeasuredWidth(), stage.getMeasuredHeight());
		}
		int band = stage.getHeight() - fr.getHeight();
		assertTrue("" + band, band > 0);
		android.inputmethodservice.InputMethodService.Insets o = new android.inputmethodservice.InputMethodService.Insets();
		o.touchableInsets = android.inputmethodservice.InputMethodService.Insets.TOUCHABLE_INSETS_CONTENT;
		stage.insets(o);
		assertEquals(band, o.contentTopInsets);
		assertEquals(android.inputmethodservice.InputMethodService.Insets.TOUCHABLE_INSETS_CONTENT, o.touchableInsets);
		assertTrue(o.touchableRegion.isEmpty());
	}
}

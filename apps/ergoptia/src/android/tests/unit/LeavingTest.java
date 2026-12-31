package keyboard;

import android.text.InputType;
import android.text.Selection;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** The « Send » button of an application: the last word is corrected when the finger touches it, and only lent until then. */
public class LeavingTest extends Bench {

	private static final int LINE = InputType.TYPE_CLASS_TEXT,
		LINES = LINE | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void message(String text) throws Exception {
		if (k == null) {
			start(1170);
			ready();
		}
		k.i.imeOptions = EditorInfo.IME_ACTION_NONE;
		k.f.e.clear();
		field(LINES);
		write(text);
	}

	/** A finger falls on the application, as Android tells it to the window of the keyboard. */
	private void touch() {
		View decor = k.getWindow().getWindow().getDecorView();
		MotionEvent e = MotionEvent.obtain(0, 0, MotionEvent.ACTION_OUTSIDE, 0, 0, 0);
		Assert.assertTrue("the touch goes no further", decor.dispatchTouchEvent(e));
		e.recycle();
	}

	private static void later() {
		ShadowLooper.idleMainLooper(Leaving.MS, TimeUnit.MILLISECONDS);
	}

	/** What a finger that sends finds in the field, then what it leaves there. */
	private void sent(String typed, String goes) throws Exception {
		message(typed);
		touch();
		eq(goes);
		k.f.e.clear();
		later();
		eq("");
		type("o");
		eq("o");
	}

	/** What a finger that sends nothing finds a moment later. */
	private void kept(String typed) throws Exception {
		message(typed);
		touch();
		later();
		eq(typed);
	}

	@Test
	public void theWindowAsksForTheTouchesOfTheApplication() throws Exception {
		message("");
		int flags = k.getWindow().getWindow().getAttributes().flags;
		Assert.assertTrue((flags & WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH) != 0);
	}

	@Test
	public void theLastWordIsCorrectedBeforeItIsSent() throws Exception {
		sent("il faut fiare", "il faut faire");
		sent("j’ai manger ", "j’ai mangé ");
		sent("il faut faire", "il faut faire");
	}

	@Test
	public void aFingerThatSendsNothingChangesNothing() throws Exception {
		kept("il faut fiare");
		message("il faut fiare");
		touch();
		type(" ");
		eq("il faut faire ");
		k.back();
		eq("il faut fiare ");
	}

	/** The finger set the cursor elsewhere: it stays there. */
	@Test
	public void theCursorStaysWhereTheFingerPutIt() throws Exception {
		message("il faut fiare");
		touch();
		Selection.setSelection(k.f.e, 2);
		later();
		eq("il faut fiare");
		Assert.assertEquals(2, Selection.getSelectionStart(k.f.e));
	}

	@Test
	public void aFieldThatChangedIsLeftAlone() throws Exception {
		message("il faut fiare");
		touch();
		k.f.e.replace(0, k.f.e.length(), "autre");
		later();
		eq("autre");
	}

	@Test
	public void nothingIsLentWhereNothingIsCorrected() throws Exception {
		message("il faut fiare");
		Store.prefs(k).edit().putBoolean(Clavier.CORRECT_SENT, false).commit();
		touch();
		eq("il faut fiare");
		Store.prefs(k).edit().putBoolean(Clavier.CORRECT_SENT, true).commit();
		Selection.setSelection(k.f.e, 7);
		touch();
		eq("il faut fiare");
		message("il faut fiare");
		k.f.mute = true;
		touch();
		eq("il faut fiare");
		k.f.mute = false;
		for (int type : new int[] {
			LINE,
			LINE | InputType.TYPE_TEXT_VARIATION_PASSWORD,
			LINES | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,
		}) {
			k.f.e.clear();
			field(type);
			write("il faut fiare");
			touch();
			eq("il faut fiare");
		}
	}

	/** An address, a number and a mail are what they are, whatever the length of their field. */
	@Test
	public void nothingIsLentToWhatIsNoSentence() throws Exception {
		message("");
		for (int type : new int[] {
			LINES | InputType.TYPE_TEXT_VARIATION_PASSWORD,
			LINES | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
			LINES | InputType.TYPE_TEXT_VARIATION_URI,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_TEXT_FLAG_MULTI_LINE,
		}) {
			k.f.e.clear();
			field(type);
			k.f.e.append("il faut fiare");
			touch();
			eq("il faut fiare");
		}
		kept("il faut fiare@");
	}

	/** Two fingers of one gesture lend once, and what goes on the keyboard itself lends nothing. */
	@Test
	public void oneTouchLendsOnce() throws Exception {
		message("il faut fiare");
		View decor = k.getWindow().getWindow().getDecorView();
		MotionEvent e = MotionEvent.obtain(0, 0, MotionEvent.ACTION_CANCEL, 0, 0, 0);
		decor.dispatchTouchEvent(e);
		e.recycle();
		eq("il faut fiare");
		touch();
		touch();
		eq("il faut faire");
		later();
		eq("il faut fiare");
	}

	/** The application empties its field: the correction is over at once, and the next message is its own. */
	@Test
	public void theEmptyFieldEndsIt() throws Exception {
		message("il faut fiare");
		touch();
		k.onUpdateSelection(13, 13, 2, 2, -1, -1);
		eq("il faut faire");
		k.f.e.clear();
		k.onUpdateSelection(2, 2, 0, 0, -1, -1);
		type("fiare");
		later();
		eq("fiare");
	}

	/** The keyboard closes before the moment is over: what was not sent is as it was typed. */
	@Test
	public void theFieldIsLeftAsItWas() throws Exception {
		message("il faut fiare");
		touch();
		k.onFinishInputView(true);
		eq("il faut fiare");
	}

	/** An application that answers what it wants of its field, and counts what is written there. */
	private static final class Told extends BaseInputConnection {

		private ExtractedText said;
		private int writes;

		Told(View v) {
			super(v, true);
		}

		Told says(String text, int from, int to) {
			said = new ExtractedText();
			said.text = text;
			said.selectionStart = from;
			said.selectionEnd = to;
			return this;
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest asked, int flags) {
			return said;
		}

		@Override
		public boolean commitText(CharSequence text, int at) {
			writes++;
			return true;
		}
	}

	/** A field that is gone, tells nothing or tells another text than the one read is never written in. */
	@Test
	public void aFieldThatTellsAnotherTextIsNotWritten() throws Exception {
		message("");
		Told c = new Told(k.getWindow().getWindow().getDecorView());
		Assert.assertNull(Leaving.lend(null, "fiare", "faire"));
		Assert.assertNull("it tells nothing", Leaving.lend(c, "fiare", "faire"));
		Assert.assertNull("no text", Leaving.lend(c.says(null, 0, 0), "fiare", "faire"));
		Assert.assertNull("a selection", Leaving.lend(c.says("fiare", 0, 5), "fiare", "faire"));
		Assert.assertNull("the cursor is not at the end", Leaving.lend(c.says("fiare", 2, 2), "fiare", "faire"));
		Assert.assertNull("too short", Leaving.lend(c.says("are", 3, 3), "fiare", "faire"));
		Assert.assertNull("another word", Leaving.lend(c.says("autre", 5, 5), "fiare", "faire"));
		Assert.assertFalse(Leaving.isSent(null));
		Assert.assertEquals(0, c.writes);
		Leaving lent = Leaving.lend(c.says("fiare", 5, 5), "fiare", "faire");
		Assert.assertEquals(1, c.writes);
		lent.takeBack(null);
		lent.takeBack(c.says("fai", 3, 3));
		lent.takeBack(c.says("autre", 5, 5));
		c.says("faire", 5, 5).said.startOffset = 3;
		lent.takeBack(c);
		Assert.assertEquals("nothing to take back there", 1, c.writes);
		lent.takeBack(c.says("faire", 5, 5));
		Assert.assertEquals(2, c.writes);
	}

	/** The application is touched when nothing may be lent: the text stays as it was typed. */
	private void lendsNothing(String why) {
		org.robolectric.util.ReflectionHelpers.callInstanceMethod(Clavier.class, k, "touched");
		Assert.assertEquals(why, "il faut fiare", k.f.e.toString());
	}

	/** While text is selected or the user types elsewhere, speaks or guesses, a finger on the application lends nothing. */
	@Test
	public void nothingIsLentWhileSomethingElseGoesOn() throws Exception {
		message("il faut fiare");
		Selection.setSelection(k.f.e, 3, 7);
		k.onUpdateSelection(13, 13, 3, 7, -1, -1);
		lendsNothing("a selection");
		message("il faut fiare");
		k.shown = false;
		lendsNothing("the keyboard is away");
		k.shown = true;
		EditorInfo was = k.i;
		k.i = null;
		lendsNothing("no field");
		k.i = was;
		for (Object[] c : new Object[][] {
			{ "view", null },
			{ "typing", new PageInput(v, null) },
			{ "hearing", true },
			{ "numbers", true },
		}) {
			Object before = org.robolectric.util.ReflectionHelpers.getField(k, (String) c[0]);
			org.robolectric.util.ReflectionHelpers.setField(k, (String) c[0], c[1]);
			lendsNothing((String) c[0]);
			org.robolectric.util.ReflectionHelpers.setField(k, (String) c[0], before);
		}
		touch();
		eq("il faut faire");
		later();
		eq("il faut fiare");
	}

	/** Nine keys that guess the word have no last word to correct yet. */
	@Test
	public void nothingIsLentWhereAWordIsGuessed() throws Exception {
		message("");
		Store.choose(k, "board-nine");
		ready();
		message("");
		k.f.e.append("il faut fiare");
		lendsNothing("a word is guessed");
	}
}

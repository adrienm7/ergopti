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
import org.robolectric.util.ReflectionHelpers;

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

	/** A field that tells what an application chose to tell of it. */
	private static final class Telling extends BaseInputConnection {

		ExtractedText told;
		int writes;

		Telling(View v) {
			super(v, true);
		}

		Telling tells(String text, int from, int start, int end) {
			told = new ExtractedText();
			told.text = text;
			told.startOffset = from;
			told.selectionStart = start;
			told.selectionEnd = end;
			return this;
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
			return told;
		}

		@Override
		public boolean commitText(CharSequence t, int at) {
			writes++;
			return true;
		}
	}

	/** Nothing is lent, or taken back, unless the field says that the text is there, whole, before its cursor. */
	@Test
	public void aFieldThatTellsLittleIsLeftAlone() throws Exception {
		message("");
		Telling c = new Telling(new View(k));
		Assert.assertNull(Leaving.lend(null, "ab", "ba"));
		Assert.assertNull(Leaving.lend(c, "ab", "ba"));
		Assert.assertFalse(Leaving.isSent(c));
		Assert.assertNull("no text", Leaving.lend(c.tells(null, 0, 0, 0), "ab", "ba"));
		Assert.assertNull("a selection", Leaving.lend(c.tells("ab", 0, 0, 2), "ab", "ba"));
		Assert.assertNull("more after", Leaving.lend(c.tells("abc", 0, 2, 2), "ab", "ba"));
		Assert.assertNull("too short", Leaving.lend(c.tells("b", 0, 1, 1), "ab", "ba"));
		Assert.assertNull("another text", Leaving.lend(c.tells("xy", 0, 2, 2), "ab", "ba"));
		Assert.assertEquals(0, c.writes);
		Leaving lent = Leaving.lend(c.tells("ab", 4, 2, 2), "ab", "ba");
		Assert.assertEquals(1, c.writes);
		Assert.assertTrue(Leaving.isSent(c.tells("", 0, 0, 0)));
		c.told = null;
		lent.takeBack(c);
		lent.takeBack(c.tells("a", 9, 1, 1));
		lent.takeBack(c.tells("b", 4, 1, 1));
		lent.takeBack(c.tells("xy", 4, 2, 2));
		Assert.assertEquals("the text went elsewhere", 1, c.writes);
		lent.takeBack(c.tells("ba", 4, 2, 2));
		Assert.assertEquals(2, c.writes);
	}

	/** Nothing is lent while the keys write elsewhere or while the text is being made: hidden keys, a search, a voice. */
	@Test
	public void nothingIsLentWhileTheKeysWriteElsewhere() throws Exception {
		message("il faut fiare");
		k.shown = false;
		touched();
		k.shown = true;
		EditorInfo usual = k.i;
		k.i = null;
		touched();
		k.i = usual;
		for (String name : new String[] { "typing", "hearing", "view", "chosen", "numbers", "secret", "mailField" }) {
			Object was = ReflectionHelpers.getField(k, name);
			ReflectionHelpers.setField(
				k,
				name,
				name.equals("view") ? null : name.equals("typing") ? new PageInput(v, () -> {}) : (Object) true
			);
			touched();
			ReflectionHelpers.setField(k, name, was);
		}
		eq("il faut fiare");
		// Keys of several letters: the word is not chosen yet.
		Layout large = ReflectionHelpers.getField(k, "layout");
		Layout guesses = new Layout();
		guesses.big = new Big(new org.json.JSONObject("{'columns':1,'rows':1,'row':50,'most':50,'guess':true,'keys':[]}"));
		ReflectionHelpers.setField(k, "layout", guesses);
		touched();
		ReflectionHelpers.setField(k, "layout", large);
		eq("il faut fiare");
		touched();
		eq("il faut faire");
	}

	private void touched() {
		ReflectionHelpers.callInstanceMethod(k, "touched");
	}
}

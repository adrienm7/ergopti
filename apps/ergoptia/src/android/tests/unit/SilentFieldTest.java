package keyboard;

import static org.junit.Assert.*;

import android.text.InputType;
import android.view.View;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import org.junit.*;
import org.robolectric.*;

/** An application that answers nothing, as one that hangs or that left, and a keyboard whose keys were never shown. */
public class SilentFieldTest extends Bench {

	/** A field that takes what is written, and from some moment on tells nothing of its text. */
	private static final class Silent extends Fake {

		boolean silent;

		Silent(View v) {
			super(v);
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			return silent ? null : super.getTextBeforeCursor(n, flags);
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			return silent ? null : super.getTextAfterCursor(n, flags);
		}

		@Override
		public CharSequence getSelectedText(int flags) {
			return silent ? null : super.getSelectedText(flags);
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest q, int f) {
			return silent ? null : super.getExtractedText(q, f);
		}
	}

	private Silent field;

	private void open() throws Exception {
		start(1170);
		ready();
		k.f = field = new Silent(new View(k));
		field(k.i.inputType);
		v.shift = 0;
	}

	/** The letters arrive all the same, and Backspace erases one, whatever a hotstring wrote before. */
	@Test
	public void theKeysStillWrite() throws Exception {
		open();
		assertEquals("bonjour ", after("bjr★").toLowerCase(java.util.Locale.ROOT));
		field.silent = true;
		k.back();
		assertEquals("one letter, not the hotstring", "bonjour", field.e.toString().toLowerCase(java.util.Locale.ROOT));
		field.e.clear();
		for (String s : new String[] { "a", "b", " ", "c", "." }) k.value(s);
		assertEquals("ab c.", field.e.toString().toLowerCase(java.util.Locale.ROOT));
		k.enter();
		assertTrue(field.e.toString().endsWith("\n"));
	}

	/** The actions that read the text do nothing, and never stop the keyboard. */
	@Test
	public void theActionsThatReadDoNothing() throws Exception {
		open();
		for (boolean gone : new boolean[] { false, true }) {
			field.e.clear();
			write("un deux");
			String was = field.e.toString();
			field.silent = true;
			if (gone) k.f = null;
			k.speak();
			assertFalse("nothing to change the case of", k.cased(true));
			for (String act : new String[] { "undo", "redo", "end" }) k.act(act);
			k.f = field;
			field.silent = false;
			assertEquals("gone " + gone, was, field.e.toString());
			k.value("x");
			assertEquals(was + "x", field.e.toString());
		}
	}

	/** A password is kept only when the application tells it. */
	@Test
	public void aPasswordNobodyTells() throws Exception {
		open();
		Store.prefs(k).edit().putInt(ClipLimits.TYPED, 7).commit();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		field.silent = true;
		for (String s : "secret".split("")) k.value(s);
		k.onUpdateSelection(5, 5, 6, 6, -1, -1);
		assertEquals("secret", field.e.toString());
		k.onFinishInputView(true);
		written();
		assertEquals("[]", new Vault(k, Vault.TYPED).read().toString());
	}

	/** The new line of a list, in a field that tells its text for the first question alone. */
	@Test
	public void aListNobodyTells() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean(Extras.LISTS, true).commit();
		field.e.append("- Un\n- ");
		android.text.Selection.setSelection(field.e, field.e.length());
		k.onUpdateSelection(0, 0, field.e.length(), field.e.length(), -1, -1);
		field.silent = true;
		k.value("d");
		assertTrue(field.e.toString(), field.e.toString().toLowerCase(java.util.Locale.ROOT).endsWith("- d"));
	}

	/** Android makes the service, tells it fields and turns the screen before it asks for any key. */
	@Test
	public void aKeyboardNeverShown() throws Exception {
		K early = Robolectric.buildService(K.class).create().get();
		early.f = new Fake(new View(early));
		early.shown = false;
		early.onStartInput(early.i, false);
		early.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		early.onStartInput(early.i, true);
		early.onConfigurationChanged(early.getResources().getConfiguration());
		android.inputmethodservice.InputMethodService.Insets o = new android.inputmethodservice.InputMethodService.Insets();
		early.onComputeInsets(o);
		early.onFinishInput();
		org.robolectric.shadows.ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
		assertEquals("", early.f.e.toString());
		// Asked for at last, the keys come and write.
		early.shown = true;
		early.i.inputType = InputType.TYPE_CLASS_TEXT;
		k = early;
		W = 1170;
		fr = (android.widget.FrameLayout) k.onCreateInputView();
		lay();
		k.onStartInput(k.i, false);
		v = (KeyboardView) fr.getChildAt(1);
		k.onStartInputView(k.i, false);
		lay();
		k.value("a");
		assertEquals("a", early.f.e.toString().toLowerCase(java.util.Locale.ROOT));
	}

	/** The keys of a computer are left to a field that says nothing of itself; those of the screen still write. */
	@Test
	public void aFieldWithoutADescription() throws Exception {
		open();
		k.i = null;
		android.view.KeyEvent e = new android.view.KeyEvent(0, 0, 0, android.view.KeyEvent.KEYCODE_A, 0, 0, -1, 30);
		assertFalse(k.onKeyDown(android.view.KeyEvent.KEYCODE_A, e));
		assertFalse(k.onKeyUp(android.view.KeyEvent.KEYCODE_A, e));
		assertEquals("", field.e.toString());
		k.value("a");
		k.enter();
		assertTrue(field.e.toString(), field.e.toString().toLowerCase(java.util.Locale.ROOT).startsWith("a"));
	}
}

package keyboard;

import android.content.SharedPreferences;
import android.text.InputType;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** « Laisser mon texte tranquille »: one tap, and what is typed is what is written. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class QuietTest extends Bench {

	private static final int SENTENCES =
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void open() throws Exception {
		start(1170);
		ready();
		// All the usual buttons leave it no room at rest on this phone: here one of them was taken off.
		Store.prefs(k)
			.edit()
			.putBoolean("tool" + KeyboardView.STAND_TOOL, false)
			.putBoolean("tool" + KeyboardView.EDIT_TOOL, false)
			.commit();
		field(SENTENCES);
		shot(fr, "quiet");
	}

	/** The button as a screen reader hears it, or null. */
	private android.view.accessibility.AccessibilityNodeInfo button() {
		android.view.accessibility.AccessibilityNodeProvider all = v.getAccessibilityNodeProvider();
		for (int i = 0; ; i++) {
			android.view.accessibility.AccessibilityNodeInfo n = all.createAccessibilityNodeInfo(i);
			if (n == null || ("" + n.getContentDescription()).startsWith("Laisser mon texte")) return n;
		}
	}

	private static String name(android.view.accessibility.AccessibilityNodeInfo n) {
		return "" + n.getContentDescription();
	}

	private void tapped() throws Exception {
		android.graphics.Rect r = new android.graphics.Rect();
		button().getBoundsInParent(r);
		ev(0, r.centerX(), r.centerY());
		ev(1, r.centerX(), r.centerY());
		lay();
		shot(fr, "quiet_on");
	}

	@Test
	public void nothingIsChangedUntilItIsTappedAgain() throws Exception {
		open();
		Assert.assertEquals("Laisser mon texte tranquille, désactivé", name(button()));
		tapped();
		Assert.assertEquals("Laisser mon texte tranquille, activé", name(button()));
		Assert.assertEquals(0, v.shift);
		String all = "regle  maisno. etat; j'ai manger ";
		write(all);
		eq(all);
		// What is asked for is still done.
		k.f.e.clear();
		write("bjr★");
		eq("bonjour");
		tapped();
		k.f.e.clear();
		write("maisno ");
		eq("maison ");
	}

	/** The button stays beside the suggestions, and the keyboard forgets when it closes. */
	@Test
	public void alwaysInReachAndNeverForgotten() throws Exception {
		open();
		write("bonj");
		shot(fr, "quiet_typing");
		Assert.assertFalse(v.tips.isEmpty());
		Assert.assertNotNull(button());
		tapped();
		Assert.assertTrue(v.quiet);
		k.onWindowHidden();
		Assert.assertFalse(v.quiet);
	}

	/** A screen reader presses it as a finger does. */
	@Test
	public void aScreenReaderPressesIt() throws Exception {
		open();
		android.view.accessibility.AccessibilityNodeProvider all = v.getAccessibilityNodeProvider();
		int i = 0;
		while (!name(all.createAccessibilityNodeInfo(i)).startsWith("Laisser mon texte")) i++;
		all.performAction(i, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null);
		Assert.assertTrue(v.quiet);
	}

	/** It gives way to the buttons the user chose, at rest only, and comes back beside the words. */
	@Test
	public void theChosenButtonsComeFirst() throws Exception {
		open();
		Assert.assertNotNull(button());
		Store.prefs(k)
			.edit()
			.putBoolean("tool" + KeyboardView.STAND_TOOL, true)
			.commit();
		shot(fr, "quiet_yields");
		Assert.assertNull(button());
		write("bonj");
		shot(fr, "quiet_yields_words");
		tapped();
		Assert.assertTrue(v.quiet);
		k.f.e.clear();
		field(SENTENCES);
		shot(fr, "quiet_yields_on");
		Assert.assertNotNull("once on, it stays to be turned off", button());
	}

	/** On the narrowest phones the buttons and three words come first; it stays once it is on. */
	@Test
	@Config(qualifiers = "w320dp-h640dp-port-xhdpi")
	public void onANarrowPhoneItWaitsForRoom() throws Exception {
		start(640);
		ready();
		field(SENTENCES);
		shot(fr, "quiet_narrow");
		Assert.assertNull(button());
		SharedPreferences.Editor e = Store.prefs(k).edit();
		for (int t = 0; t < KeyboardView.TOOLS.length; t++) e.putBoolean("tool" + t, t == KeyboardView.HIDE_TOOL);
		e.commit();
		shot(fr, "quiet_narrow_few");
		Assert.assertNotNull("fewer buttons leave it its room", button());
		write("bonj");
		shot(fr, "quiet_narrow_words");
		Assert.assertNull(button());
		k.act(KeyboardView.QUIET);
		write("o");
		shot(fr, "quiet_narrow_on");
		Assert.assertNotNull(button());
	}

	/** Who asked for no correction at all is offered none here either, and a line keeps its last word. */
	@Test
	public void whatWasAlreadyOffStaysOff() throws Exception {
		open();
		Store.prefs(k).edit().putString(Clavier.CORRECT, Clavier.CORRECTS[2]).commit();
		tapped();
		write("maisno");
		Assert.assertFalse(bar(), bar().contains("maison"));
		k.f.e.clear();
		write("etait");
		k.enter();
		eq("etait\n");
	}

	/** Neither where nothing is corrected, nor for who does not want it. */
	@Test
	public void onlyWhereItSaysSomething() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		shot(fr, "quiet_secret");
		Assert.assertNull(button());
		field(SENTENCES);
		Store.prefs(k).edit().putBoolean(KeyboardView.QUIET, false).commit();
		shot(fr, "quiet_off");
		Assert.assertNull(button());
	}
}

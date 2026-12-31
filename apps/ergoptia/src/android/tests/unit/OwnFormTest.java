package keyboard;

import android.text.InputType;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import ergopti.hotstrings.Exchange;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.junit.*;
import org.robolectric.annotation.Config;

/** The form over the keys that adds a hotstring: what it starts with, what it says, and what it keeps. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OwnFormTest extends Bench {

	private void open(Exchange.Entry... own) throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putString("mine", Mine.write(Arrays.asList(own)))
			.commit();
		ready();
	}

	/** Opens the form as the action of a gesture does. */
	private OwnForm form() throws Exception {
		k.act("addhotstring");
		lay();
		return shown();
	}

	private OwnForm shown() {
		return fr.getChildCount() > 2 ? (OwnForm) fr.getChildAt(2) : null;
	}

	/** Everything that says something, in its order. */
	private static List<TextView> texts(View v) {
		List<TextView> all = new ArrayList<>();
		if (v instanceof TextView) all.add((TextView) v);
		else if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all.addAll(
			texts(((ViewGroup) v).getChildAt(i))
		);
		return all;
	}

	private String said() {
		StringBuilder b = new StringBuilder();
		for (TextView t : texts(shown())) if (t.length() > 0) b.append(t.getText()).append('|');
		return b.toString();
	}

	private void press(String name) {
		for (TextView t : texts(shown()))
			if (name.contentEquals(t.getText())) {
				t.performClick();
				return;
			}
		throw new AssertionError(name + " is not in " + said());
	}

	private String kept() {
		StringBuilder b = new StringBuilder();
		for (Exchange.Entry e : Mine.read(Store.mine(k)))
			b.append(e.trigger).append('=').append(e.output).append(e.flags).append(' ');
		return b.toString().trim();
	}

	/** Two taps for the word just typed: one abbreviation proposed, then the button. */
	@Test
	public void theWordBeforeTheCursor() throws Exception {
		open();
		k.f.commitText("un essai « anticonstitutionnellement ! ", 1);
		form();
		shot(fr, "own_form");
		Assert.assertTrue(said(), said().contains("|anticonstitutionnellement|"));
		String first = "";
		for (TextView t : texts(shown()))
			if (first.isEmpty() && t.getText().toString().matches("a.+★")) first = t.getText().toString();
		press(first);
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_FREE));
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertNull("the form is closed", shown());
		Assert.assertEquals(first + "=anticonstitutionnellement3", kept());
		Assert.assertTrue(bar(), bar().contains(first + " écrit maintenant ce texte"));
		eq("un essai « anticonstitutionnellement ! ");
		k.f.e.clear();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		write(first);
		eq("anticonstitutionnellement ");
	}

	/** The cases both phones replay. */
	private static org.json.JSONArray vectors(String name) throws Exception {
		return new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "own_form_vectors.json")
				),
				"UTF-8"
			)
		).getJSONArray(name);
	}

	@Test
	public void howItStands() throws Exception {
		org.json.JSONArray cases = vectors("shapes");
		Assert.assertTrue(cases.length() > 5);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			OwnForm.Shape s = new OwnForm.Shape(x.getInt("high"), x.getInt("wide"));
			Assert.assertEquals(
				x.toString(),
				x.getInt("rows") + " " + x.getBoolean("isBeside") + " " + x.getBoolean("takesTurns"),
				s.rows + " " + s.beside + " " + s.turns
			);
		}
	}

	@Test
	public void whatItStartsWith() throws Exception {
		org.json.JSONArray cases = vectors("cases");
		Assert.assertTrue(cases.length() > 5);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			Assert.assertEquals(
				x.toString(),
				x.getString("text"),
				OwnForm.first(x.getString("selected"), x.getString("before"), x.getString("copied"))
			);
		}
	}

	/** A long press on a word of the bar, or on what was just copied, opens the form on it. */
	@Test
	public void whatIsHeldInTheBar() throws Exception {
		open();
		write("bonj");
		held("bonjour");
		Assert.assertTrue(said(), said().contains("|bonjour|"));
		k.close();
		k.f.e.clear();
		((Clips) f(k, "clips")).add("bien à toi");
		k.onStartInputView(k.i, false);
		eq("");
		held("bien à toi");
		Assert.assertTrue(said(), said().contains("|bien à toi|"));
		k.close();
	}

	private void held(String label) {
		Tip found = null;
		for (Tip t : v.tips) if (t.label.equals(label)) found = t;
		Assert.assertNotNull(label + " in " + bar(), found);
		found.held.run();
		for (Tip t : v.tips) if (t.label.equals(Shared.Texts.OWN_NEW)) found = t;
		found.run();
	}

	/** The star of the keyboard on a selected text opens the same form, on that text. */
	@Test
	public void theSelectedText() throws Exception {
		open();
		k.f.commitText("12 rue des Lilas\n44000 Nantes", 1);
		select(0, 29);
		k.value("★");
		Assert.assertTrue(said(), said().contains("12 rue des Lilas\n44000 Nantes"));
		write("adr★");
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertEquals("adr★=12 rue des Lilas\n44000 Nantes3", kept());
		eq("12 rue des Lilas\n44000 Nantes");
	}

	/** An empty field gives what was copied last; a sensitive copy is never shown there. */
	@Test
	public void whatWasCopied() throws Exception {
		open();
		Clips clips = (Clips) f(k, "clips");
		clips.add("bien à toi");
		Assert.assertTrue(form().expands() || said().contains("bien à toi"));
		Assert.assertTrue(said(), said().contains("bien à toi"));
		k.close();
		clips.all.get(0).sensitive = true;
		StringBuilder page = new StringBuilder("bien à toi");
		while (page.length() <= Shared.Typing.SELECTION_LONGEST) page.append(" et à tous");
		clips.add(page.toString());
		clips.add("image");
		clips.all.get(0).picture = "image.png";
		form();
		Assert.assertFalse("neither private, nor a page, nor a picture: " + said(), said().contains("bien à toi"));
		Assert.assertTrue("the text comes first when there is none", shown().expands());
	}

	/** The abbreviation is typed as it is, even one that a hotstring knows; the text goes through the hotstrings. */
	@Test
	public void theHotstringsInTheForm() throws Exception {
		open(new Exchange.Entry("bj★", "bonjour"));
		form();
		write("bj★");
		Assert.assertTrue(said(), said().contains("|bonjour|"));
		press(Shared.Texts.OWN_TRIGGER);
		write("bj★");
		Assert.assertTrue(said(), said().contains("|bj★|"));
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_TAKEN.replace("{text}", "bonjour")));
		eq("");
	}

	/** What the abbreviation meets is said at once, and one that is taken gives its place by a button that says so. */
	@Test
	public void whatItMeets() throws Exception {
		open(
			new Exchange.Entry("bj★", "bonjour à toutes et à tous"),
			new Exchange.Entry("qz", "quinze", Exchange.AUTO),
			new Exchange.Entry("abcd★x", "alphabet")
		);
		k.f.commitText("salut", 1);
		form();
		write("qzz");
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_SHORTER.replace("{trigger}", "qz")));
		for (int i = 0; i < 3; i++) k.back();
		write("abcd★");
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_LONGER.replace("{trigger}", "abcd★x")));
		for (int i = 0; i < 5; i++) k.back();
		write("bj");
		press(Hotstrings.MAGIC);
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_REPLACE_ONE));
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_TAKEN.replace("{text}", "bonjour à toutes…")));
		press(Shared.Texts.OWN_REPLACE_ONE);
		Assert.assertEquals("qz=quinze2 abcd★x=alphabet1 bj★=salut3", kept());
	}

	/** One of the two texts is missing: the form says it, and the keys go where it is. */
	@Test
	public void nothingToAdd() throws Exception {
		open();
		form();
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertTrue(said(), said().contains(Shared.Texts.OWN_NEEDS_BOTH));
		Assert.assertFalse("the abbreviation comes first", shown().expands());
		write("ab");
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertTrue("then the text", shown().expands());
		press("ab");
		k.enter();
		Assert.assertTrue("Enter goes to the text", shown().expands());
		write("c");
		k.enter();
		write("d");
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertEquals("ab=c\nd1", kept());
	}

	@Test
	public void theWayOut() throws Exception {
		open();
		form();
		write("zut");
		press("Annuler");
		Assert.assertNull(shown());
		Assert.assertEquals("", kept());
		write("ok");
		eq("ok");
	}

	/** In a password nothing is read, and no form opens. */
	@Test
	public void notInAPassword() throws Exception {
		open();
		k.f.commitText("secret", 1);
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		k.act("addhotstring");
		Assert.assertNull(shown());
		Assert.assertTrue(bar(), bar().contains(Shared.Texts.OWN_NOT_HERE));
	}

	/** Nor on a locked screen, which shows nothing of the user. */
	@Test
	public void notOnALockedScreen() throws Exception {
		open();
		k.f.commitText("bonsoir", 1);
		lock(true);
		field(InputType.TYPE_CLASS_TEXT);
		k.act("addhotstring");
		Assert.assertNull(shown());
		Assert.assertTrue(bar(), bar().contains(Shared.Texts.OWN_NOT_HERE));
	}

	/** On its side, a phone has no height for four rows. */
	@Test
	@Config(qualifiers = "w860dp-h390dp-land-notnight-480dpi")
	public void onItsSide() throws Exception {
		start(2580);
		Store.prefs(k).edit().putString("mine", "[]").commit();
		ready();
		k.f.commitText("bonsoir", 1);
		form();
		shot(fr, "own_form_side");
		Assert.assertTrue(fr.getHeight() + " px", fr.getHeight() <= 390 * 3);
		write("bs★");
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertEquals("bs★=bonsoir3", kept());
	}

	/** Types over narrow keys: every part keeps its place, and what the form says takes that of the proposals. */
	private void narrow(String name, int wide) throws Exception {
		start(wide * 3);
		Store.prefs(k).edit().putString("mine", "[]").commit();
		ready();
		k.f.commitText("bonsoir", 1);
		form();
		Assert.assertTrue(said(), said().contains("bn★"));
		shot(fr, name);
		write("bs★");
		lay();
		shot(fr, name + "_typed");
		TextView free = text(Shared.Texts.OWN_FREE),
			one = text("bn★");
		Assert.assertTrue(seen(free) && free.getWidth() > 0);
		Assert.assertFalse(seen(one));
		for (TextView t : texts(shown()))
			if (seen(t)) Assert.assertTrue(t.getText() + ": " + t.getWidth(), t.getWidth() >= 48 * 3);
		press(Shared.Texts.OWN_ADD_ONE);
		Assert.assertEquals("bs★=bonsoir3", kept());
	}

	/** Whether a part of the form shows; the test has no window. */
	private boolean seen(View v) {
		for (View p = v; p != shown(); p = (View) p.getParent()) if (p.getVisibility() != View.VISIBLE) return false;
		return true;
	}

	private TextView text(String said) {
		for (TextView t : texts(shown())) if (said.contentEquals(t.getText())) return t;
		throw new AssertionError(said + " is not in " + said());
	}

	/** For one hand, the keys are as narrow as the user made them. */
	@Test
	public void forOneHand() throws Exception {
		narrow("own_form_hand", Stand.LEAST);
	}

	/** Floating over a phone on its side: low and narrow at once. */
	@Test
	@Config(qualifiers = "w860dp-h390dp-land-notnight-480dpi")
	public void floatingOnItsSide() throws Exception {
		narrow("own_form_float", 300);
	}
}

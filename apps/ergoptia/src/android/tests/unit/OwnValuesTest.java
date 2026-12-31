package keyboard;

import android.app.AlertDialog;
import android.view.View;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** Back to the usual values: one setting, one page, and the list of what was changed. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OwnValuesTest extends Options {

	private View showing(View w, String start) {
		if (w.getVisibility() != View.VISIBLE) return null;
		CharSequence d = w.getContentDescription();
		if (d != null && d.toString().startsWith(start)) return w;
		if (w instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) w).getChildCount(); i++) {
			View f = showing(((android.view.ViewGroup) w).getChildAt(i), start);
			if (f != null) return f;
		}
		return null;
	}

	private android.widget.EditText field(View w) {
		if (w instanceof android.widget.EditText) return (android.widget.EditText) w;
		if (w instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) w).getChildCount(); i++) {
			android.widget.EditText f = field(((android.view.ViewGroup) w).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	private View page(String id) throws Exception {
		a.show(Reglages.of(id));
		settle(a);
		return a.getWindow().getDecorView();
	}

	@Test
	public void oneSettingAndItsReturn() throws Exception {
		open(1170);
		String mark = "Vibration : Remettre la valeur d’origine";
		Assert.assertNull("as delivered, no arrow", showing(page("feel"), mark));
		press(Reglages.FEEL, "Vibration");
		boolean chosen = !Shared.Defaults.VIBRATE;
		Assert.assertEquals(chosen, p.getBoolean("vibrate", !chosen));
		View arrow = showing(a.getWindow().getDecorView(), mark);
		Assert.assertNotNull("changed: the arrow shows at once", arrow);
		shot(a.getWindow().getDecorView(), "own_value");
		Assert.assertTrue("" + arrow.getContentDescription(), arrow.getContentDescription().toString().endsWith(": oui"));
		arrow.performClick();
		settle(a);
		Assert.assertFalse("it follows the usual value again", p.contains("vibrate"));
		Assert.assertNull(showing(a.getWindow().getDecorView(), mark));
		press(Reglages.FEEL, "Vibration");
		showing(a.getWindow().getDecorView(), mark).performClick();
		settle(a);
		for (View w : pressed(a.getWindow().getDecorView()))
			if (words(w).equals("Annuler")) {
				w.performClick();
				break;
			}
		Assert.assertEquals("taken back", chosen, p.getBoolean("vibrate", !chosen));
	}

	@Test
	public void onePageOnly() throws Exception {
		open(1170);
		p.edit().putBoolean("vibrate", !Shared.Defaults.VIBRATE).putBoolean("caps", !Shared.Defaults.CAPS).commit();
		press(Reglages.FEEL, Shared.Texts.SETTINGS_ORIGIN_PAGE);
		AlertDialog d = dialog();
		Assert.assertNotNull("what changes is shown first", d);
		Assert.assertTrue(p.contains("vibrate"));
		d.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
		settle(a);
		Assert.assertFalse(p.contains("vibrate"));
		Assert.assertTrue("another page keeps its own", p.contains("caps"));
	}

	@Test
	public void theListLeadsToEachSetting() throws Exception {
		open(1170);
		a.show(Reglages.CHANGES);
		settle(a);
		for (String key : new java.util.ArrayList<String>(p.getAll().keySet())) p.edit().remove(key).commit();
		a.show(Reglages.CHANGES);
		settle(a);
		Assert.assertTrue(words(a.getWindow().getDecorView()).contains(Shared.Texts.SETTINGS_CHANGES_NONE));
		p.edit().putBoolean("vibrate", !Shared.Defaults.VIBRATE).putBoolean("caps", !Shared.Defaults.CAPS).commit();
		a.show(Reglages.CHANGES);
		settle(a);
		shot(a.getWindow().getDecorView(), "own_changes");
		press(Reglages.CHANGES, "Vibration");
		settle(a);
		android.os.Bundle b = new android.os.Bundle();
		a.onSaveInstanceState(b);
		Assert.assertEquals(Reglages.FEEL, b.getInt("page"));
	}

	/** The arrow at the top leads one level up, and says where to. */
	@Test
	public void oneLevelUp() throws Exception {
		open(1170);
		a.show(Reglages.MENU);
		settle(a);
		shot(a.getWindow().getDecorView(), "own_menu");
		page("typing");
		shot(a.getWindow().getDecorView(), "own_part");
		View root = page("gestures");
		View up = showing(root, "Retour à « Touches et gestes »");
		Assert.assertNotNull(up);
		up.performClick();
		settle(a);
		Assert.assertNotNull(showing(root, "Retour au menu"));
	}

	/** A switch found by the search changes there, without leaving the list. */
	@Test
	public void changedInTheResults() throws Exception {
		open(1170);
		a.show(Reglages.MENU);
		settle(a);
		android.widget.EditText field = field(a.getWindow().getDecorView());
		field.setText("vibration");
		settle(a);
		for (View w : pressed(a.getWindow().getDecorView()))
			if (inside(w) != null && words(w).startsWith("Vibration")) {
				w.performClick();
				break;
			}
		Assert.assertEquals(!Shared.Defaults.VIBRATE, p.getBoolean("vibrate", Shared.Defaults.VIBRATE));
		Assert.assertEquals("vibration", field.getText().toString());
		Assert.assertNotNull(showing(a.getWindow().getDecorView(), "Ouvrir « Sons et vibrations »"));
	}

	/** A button of the bar acts when the finger leaves; held, it opens the page of its settings and does nothing else. */
	@Test
	public void aHeldButtonOpensItsPage() throws Exception {
		open(1170);
		for (String page : Shared.Menu.BUTTONS) Assert.assertTrue(page, Reglages.of(page) >= 0);
		k.about(KeyboardView.CLIPS_TOOL);
		Assert.assertEquals(
			Reglages.CLIPS,
			org.robolectric.Shadows.shadowOf(k).getNextStartedActivity().getIntExtra(Reglages.PAGE, -1)
		);
	}
}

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
		p.edit()
			.putBoolean("vibrate", !Shared.Defaults.VIBRATE)
			.putBoolean("caps", !Shared.Defaults.CAPS)
			.putInt("hold", Shared.Defaults.HOLD)
			.commit();
		a.show(Reglages.CHANGES);
		settle(a);
		int titles = words(a.getWindow().getDecorView()).split(Reglages.PAGES[Reglages.FEEL], -1).length;
		p.edit().putBoolean("sound", !Shared.Defaults.SOUND).commit();
		a.show(Reglages.CHANGES);
		settle(a);
		String said = words(a.getWindow().getDecorView());
		Assert.assertFalse("the usual value is no change", said.contains("Durée de l’appui long"));
		Assert.assertEquals("one title for two settings", titles, said.split(Reglages.PAGES[Reglages.FEEL], -1).length);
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
		View way = showing(a.getWindow().getDecorView(), "Ouvrir « Sons et vibrations »");
		Assert.assertNotNull(way);
		way.performClick();
		settle(a);
		java.lang.reflect.Field page = Reglages.class.getDeclaredField("page");
		page.setAccessible(true);
		Assert.assertEquals(Reglages.FEEL, page.get(a));
	}

	/** A button of the bar acts when the finger leaves; held, it opens the page of its settings and does nothing else. */
	@Test
	public void aHeldButtonOpensItsPage() throws Exception {
		open(1170);
		for (String page : Shared.Menu.BUTTONS) Assert.assertTrue(page, Reglages.of(page) >= 0);
		Assert.assertThrows(IllegalStateException.class, () -> Reglages.of("none"));
		org.robolectric.util.ReflectionHelpers.setField(v, "shownTools", true);
		lay();
		v.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(1170, 900, android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
		android.graphics.RectF box = null;
		java.util.List<?> tools = (java.util.List<?>) g("tools"),
			boxes = (java.util.List<?>) g("toolBoxes");
		for (int i = 0; i < boxes.size(); i++) if (tools.get(i).equals(KeyboardView.CLIPS_TOOL)) box =
			(android.graphics.RectF) boxes.get(i);
		Assert.assertNotNull(box);
		org.robolectric.shadows.ShadowApplication phone = org.robolectric.Shadows.shadowOf(k.getApplication());
		phone.clearNextStartedActivities();
		ev(android.view.MotionEvent.ACTION_DOWN, box.centerX(), box.centerY());
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		ev(android.view.MotionEvent.ACTION_UP, box.centerX(), box.centerY());
		Assert.assertEquals(Reglages.CLIPS, phone.getNextStartedActivity().getIntExtra(Reglages.PAGE, -1));
		Assert.assertNull("held, it does nothing else", phone.getNextStartedActivity());
		// A screen reader, whose fingers explore, has it among the actions.
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		String name = KeyboardView.TOOL_NAMES[KeyboardView.CLIPS_TOOL];
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		for (int i = 0; i < all; i++) if (
			name.contentEquals("" + n.createAccessibilityNodeInfo(i).getContentDescription())
		) n.performAction(i, Spoken.DOES, null);
		Assert.assertEquals(Reglages.CLIPS, phone.getNextStartedActivity().getIntExtra(Reglages.PAGE, -1));
	}

	/** The lines that fill a width, from the side a language begins at. */
	@Test
	public void linesFromEitherSide() {
		open(1170);
		Flow l = new Flow(a, 10);
		for (int i = 0; i < 3; i++) {
			android.widget.TextView t = new android.widget.TextView(a);
			t.setWidth(40);
			t.setHeight(20);
			l.addView(t);
		}
		int[][] left = {
			{ 0, 50, 0 },
			{ 60, 10, 60 },
		};
		for (int side : new int[] { View.LAYOUT_DIRECTION_LTR, View.LAYOUT_DIRECTION_RTL }) {
			l.setLayoutDirection(side);
			l.measure(View.MeasureSpec.makeMeasureSpec(100, View.MeasureSpec.EXACTLY), View.MeasureSpec.UNSPECIFIED);
			l.layout(0, 0, 100, l.getMeasuredHeight());
			for (int i = 0; i < 3; i++) {
				View v = l.getChildAt(i);
				Assert.assertEquals(i + " from " + side, left[side == View.LAYOUT_DIRECTION_RTL ? 1 : 0][i], v.getLeft());
				Assert.assertEquals(i < 2 ? 0 : 30, v.getTop());
			}
		}
	}
}

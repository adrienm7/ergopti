package keyboard;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.view.View;
import java.util.List;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The buttons of the bar, in the order the user gives them. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class BarOrderTest extends Bench {

	@Test
	public void theChosenButtonComesFirst() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		List<Integer> usual = KeyboardView.ordered(p);
		KeyboardView.first(p, KeyboardView.CLIPS_TOOL);
		settle();
		shot(v, "bar_order");
		List<?> shown = (List<?>) g("tools");
		Assert.assertEquals(KeyboardView.CLIPS_TOOL, shown.get(0));
		KeyboardView.first(p, 6);
		List<Integer> now = KeyboardView.ordered(p);
		Assert.assertEquals("[6, 4]", now.subList(0, 2).toString());
		Assert.assertEquals("none is lost", new java.util.TreeSet<Integer>(usual), new java.util.TreeSet<Integer>(now));
		Assert.assertEquals(usual.size(), now.size());
		p.edit().putString(KeyboardView.TOOLS_FIRST, "99,x,4,4").commit();
		Assert.assertEquals("what is not known is passed over", 4, (int) KeyboardView.ordered(p).get(0));
		Assert.assertEquals(usual.size(), KeyboardView.ordered(p).size());
	}

	@Test
	public void theSettingsOrderThem() throws Exception {
		Reglages r = page();
		SharedPreferences p = Store.prefs(r);
		r.show(Reglages.BAR);
		List<Integer> usual = KeyboardView.ordered(p);
		View row = says(r.getWindow().getDecorView(), "Ordre des boutons");
		while (!row.isClickable()) row = (View) row.getParent();
		row.performClick();
		AlertDialog d = (AlertDialog) ShadowAlertDialog.getLatestDialog();
		d.getListView().performItemClick(null, 3, 3);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(usual.get(3), KeyboardView.ordered(p).get(0));
		AlertDialog again = (AlertDialog) ShadowAlertDialog.getLatestDialog();
		Assert.assertNotSame("open for the next one", d, again);
		again.getButton(AlertDialog.BUTTON_NEUTRAL).performClick();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(usual, KeyboardView.ordered(p));
	}
}

package keyboard;

import android.app.AlertDialog;
import android.content.*;
import android.view.View;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** The windows that choose what a gesture or a key does: the applications of the phone, and the navigation layer. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ActionWindowsTest extends Options {

	private static final int YES = DialogInterface.BUTTON_POSITIVE;
	private static final String GESTURE = Gestes.MOVE_NAMES[0];

	@Before
	public void open() {
		open(1170);
	}

	/** The window in front: closing one brings back the one it opened from. */
	@Override
	AlertDialog dialog() {
		List<android.app.Dialog> all = ShadowDialog.getShownDialogs();
		for (int i = all.size() - 1; i >= 0; i--) if (all.get(i).isShowing()) return (AlertDialog) all.get(i);
		return null;
	}

	private List<String> lines() {
		ListAdapter l = dialog().getListView().getAdapter();
		List<String> all = new ArrayList<>();
		for (int i = 0; i < l.getCount(); i++) all.add(String.valueOf(l.getItem(i)));
		return all;
	}

	private void choose(String line) {
		int i = lines().indexOf(line);
		Assert.assertTrue(line + " in " + lines(), i >= 0);
		dialog().getListView().performItemClick(null, i, i);
		settle(a);
	}

	private EditText box(String hint) {
		return find(dialog().getWindow().getDecorView(), EditText.class, hint);
	}

	private void fill(String hint, String text) {
		box(hint).setText(text);
		close();
	}

	private void close() {
		dialog().getButton(YES).performClick();
		settle(a);
	}

	/** What the window of a workflow lets a finger press. */
	private List<String> inWindow() {
		List<String> all = new ArrayList<>();
		for (View w : pressed(dialog().getWindow().getDecorView())) all.add(words(w));
		return all;
	}

	private void inWindow(String line) {
		for (View w : pressed(dialog().getWindow().getDecorView()))
			if (words(w).startsWith(line)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no line " + line + " in " + inWindow());
	}

	/** Puts a window of this application on the phone, with an icon to open it. */
	private void icon(String app, String... windows) {
		ShadowPackageManager m = Shadows.shadowOf(k.getPackageManager());
		android.content.pm.PackageInfo i = new android.content.pm.PackageInfo();
		i.packageName = app;
		i.applicationInfo = new android.content.pm.ApplicationInfo();
		i.applicationInfo.packageName = app;
		i.applicationInfo.nonLocalizedLabel = "Le " + app;
		m.installPackage(i);
		IntentFilter f = new IntentFilter(Intent.ACTION_MAIN);
		f.addCategory(Intent.CATEGORY_LAUNCHER);
		for (String window : windows) {
			ComponentName c = new ComponentName(app, app + window);
			m.addActivityIfNotPresent(c);
			m.addIntentFilterForActivity(c, f);
		}
	}

	/** An application with two icons is one line; and a page closed while the names are read shows nothing. */
	@Test
	public void theApplications() throws Exception {
		icon("org.b", ".Main");
		icon("org.a", ".Main", ".Other");
		press(Reglages.GESTURES, GESTURE);
		choose("Ouvrir une application…");
		listed();
		settle(a);
		Assert.assertEquals(
			3,
			k
				.getPackageManager()
				.queryIntentActivities(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
				.stream()
				.filter(i -> i.activityInfo.packageName.startsWith("org."))
				.count()
		);
		Assert.assertEquals(1, Collections.frequency(lines(), "Le org.a"));
		Assert.assertTrue(lines().indexOf("Le org.a") < lines().indexOf("Le org.b"));
		Assert.assertEquals("Ouvrir Le org.a", Gestes.name(k, "app=org.a"));
		Assert.assertEquals("Ouvrir org.parti", Gestes.name(k, "app=org.parti"));
		dialog().dismiss();
		for (boolean left : new boolean[] { true, false }) {
			ActivityController<Reglages> page = Robolectric.buildActivity(Reglages.class).setup();
			a = page.get();
			press(Reglages.GESTURES, GESTURE);
			// Without waiting: their names must come once the page is gone.
			int i = lines().indexOf("Ouvrir une application…");
			dialog().getListView().performItemClick(null, i, i);
			listed();
			// Left by the user, or taken away by Android.
			if (left) a.finish();
			else page.pause().stop().destroy();
			settle(a);
			Assert.assertNull("" + left, dialog());
		}
	}

	/** A key of the navigation layer changes in its own window, whose line says it at once. */
	@Test
	public void aNavigationKey() throws Exception {
		p.edit().putBoolean(Roles.ON, true).putString(Roles.holdKey("caps_lock"), Roles.NAV).commit();
		press(Reglages.PHYSICAL, "Ses touches");
		String line = inWindow().get(0),
			letter = line.substring(0, line.indexOf(' '));
		inWindow(line);
		choose("Écrire un texte…");
		fill("Texte à écrire", "oui");
		String layout = Store.layout(a).id,
			code = Navigation.keys(Navigation.of(a, layout)).get(0);
		Assert.assertEquals("text=oui", Navigation.of(a, layout).of(code, false).action);
		Assert.assertTrue(
			inWindow().get(0),
			inWindow()
				.get(0)
				.startsWith(letter + " ")
		);
		Assert.assertTrue(inWindow().get(0), inWindow().get(0).contains("oui"));
	}
}

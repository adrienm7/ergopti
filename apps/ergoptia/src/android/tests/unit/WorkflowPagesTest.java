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

/** The windows that make a workflow and change it: what they refuse, and what they leave as it was. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class WorkflowPagesTest extends Options {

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

	private Workflows.Workflow kept(String id, String... steps) {
		Workflows.Workflow w = new Workflows.Workflow(id, "Nom " + id);
		w.steps.addAll(Arrays.asList(steps));
		Workflows.keep(p, w);
		return w;
	}

	private List<String> steps(String id) {
		return Workflows.get(p, id).steps;
	}

	private static String said() {
		return ShadowToast.getTextOfLatestToast();
	}

	/** One that exists is chosen without making another, and each says how many steps it has. */
	@Test
	public void oneThatExistsIsChosen() throws Exception {
		kept("vide");
		kept("un", "copy");
		kept("deux", "copy", "wait=5");
		press(Reglages.GESTURES, GESTURE);
		choose("Lancer un workflow…");
		Assert.assertEquals(Arrays.asList("Nom vide", "Nom un", "Nom deux", "Nouveau workflow…"), lines());
		choose("Nom deux");
		Assert.assertEquals("workflow=deux", Gestes.action(p, 2, Gestes.TAP));
		Assert.assertEquals(3, Workflows.all(p).size());
		a.show(Reglages.GESTURES);
		settle(a);
		List<String> said = new ArrayList<>();
		for (View w : body())
			if (words(w).startsWith("Nom ")) said.add(words(w).replace("null", "").trim().replaceAll("\\s+", " "));
		Assert.assertEquals(Arrays.asList("Nom vide Aucune étape", "Nom un 1 étape", "Nom deux 2 étapes"), said);
	}

	/** Made from the page itself, no gesture runs it, and the page shows it once its window closes. */
	@Test
	public void thePageMakesOne() throws Exception {
		String before = Gestes.action(p, 2, Gestes.TAP);
		press(Reglages.GESTURES, "Nouveau workflow");
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "  Neuf ");
		close();
		Assert.assertNull(dialog());
		Assert.assertEquals("Neuf", Workflows.all(p).get(0).name);
		Assert.assertEquals(before, Gestes.action(p, 2, Gestes.TAP));
		press(Reglages.GESTURES, "Neuf");
		inWindow("Nom");
		Assert.assertEquals("Neuf", box(Shared.Texts.WORKFLOWS_NAME_HINT).getText().toString());
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "Autre");
		Assert.assertEquals("Autre", Workflows.all(p).get(0).name);
		Assert.assertTrue("" + inWindow(), inWindow().toString().contains("Autre"));
	}

	/** A name that is empty or too long is said, and its window stays. */
	@Test
	public void aWrongName() throws Exception {
		press(Reglages.GESTURES, "Nouveau workflow");
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "  ");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_NAME, said());
		char[] long_ = new char[Shared.Workflows.NAME_BYTES];
		Arrays.fill(long_, 'a');
		// Its bytes count, not its letters.
		long_[0] = 'é';
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, new String(long_));
		Assert.assertEquals(Shared.Texts.WORKFLOWS_LONG_NAME, said());
		Assert.assertTrue(Workflows.all(p).isEmpty());
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, new String(long_).substring(1));
		Assert.assertEquals(1, Workflows.all(p).size());
	}

	/** Deleted while it is made, a gesture keeps what it did. */
	@Test
	public void deletedFromItsOwnWindow() throws Exception {
		String before = Gestes.action(p, 2, Gestes.TAP);
		press(Reglages.GESTURES, GESTURE);
		choose("Lancer un workflow…");
		choose("Nouveau workflow…");
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "Neuf");
		inWindow(Shared.Texts.WORKFLOWS_DELETE);
		Assert.assertTrue(Workflows.all(p).isEmpty());
		Assert.assertEquals(before, Gestes.action(p, 2, Gestes.TAP));
	}

	@Test
	public void asManyAsAllowed() throws Exception {
		for (int i = 1; i < Shared.Workflows.WORKFLOWS_MAX; i++) kept("n" + i);
		Assert.assertTrue(Workflows.room(p));
		kept("dernier");
		Assert.assertFalse(Workflows.room(p));
		press(Reglages.GESTURES, "Nouveau workflow");
		Assert.assertNull(dialog());
		Assert.assertEquals(Shared.Texts.WORKFLOWS_TOO_MANY, said());
		Assert.assertEquals(Shared.Workflows.WORKFLOWS_MAX, Workflows.all(p).size());
	}

	/** A step changes where it stands, moves by one place, and goes no further than the ends. */
	@Test
	public void theStepsChange() throws Exception {
		kept("w", "text=a", "wait=300", "copy");
		press(Reglages.GESTURES, "Nom w");
		inWindow("1. ");
		choose("Monter");
		inWindow("3. ");
		choose("Descendre");
		Assert.assertEquals(Arrays.asList("text=a", "wait=300", "copy"), steps("w"));
		inWindow("1. ");
		choose("Descendre");
		Assert.assertEquals(Arrays.asList("wait=300", "text=a", "copy"), steps("w"));
		inWindow("1. Attendre 300 ms");
		choose("Changer");
		choose("Attendre…");
		Assert.assertEquals("300", box(Shared.Texts.WORKFLOWS_DURATION).getText().toString());
		fill(Shared.Texts.WORKFLOWS_DURATION, "20");
		Assert.assertEquals(Arrays.asList("wait=20", "text=a", "copy"), steps("w"));
		inWindow("2. ");
		choose("Changer");
		choose("Écrire un texte…");
		Assert.assertEquals("a", box("Texte à écrire").getText().toString());
		fill("Texte à écrire", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_TEXT, said());
		fill("Texte à écrire", "b");
		Assert.assertEquals(Arrays.asList("wait=20", "text=b", "copy"), steps("w"));
		inWindow("3. ");
		choose("Changer");
		choose("Ouvrir un lien…");
		fill("exemple.fr", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_ADDRESS, said());
		fill("exemple.fr", "ergopti.fr");
		Assert.assertEquals(Arrays.asList("wait=20", "text=b", "link=ergopti.fr"), steps("w"));
	}

	/** Full, a workflow no longer offers a step; one removed gives the place back. */
	@Test
	public void asManyStepsAsAllowed() throws Exception {
		String[] steps = new String[Shared.Workflows.STEPS_MAX];
		Arrays.fill(steps, "copy");
		kept("w", steps);
		press(Reglages.GESTURES, "Nom w");
		Assert.assertFalse(inWindow().contains(Shared.Texts.WORKFLOWS_ADD_STEP));
		inWindow("1. ");
		choose("Retirer");
		Assert.assertTrue(inWindow().contains(Shared.Texts.WORKFLOWS_ADD_STEP));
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
		Assert.assertEquals("text=oui", p.getString(Navigation.KEY + Navigation.keys().get(0), ""));
		Assert.assertTrue(
			inWindow().get(0),
			inWindow()
				.get(0)
				.startsWith(letter + " ")
		);
		Assert.assertTrue(inWindow().get(0), inWindow().get(0).contains("oui"));
	}

	// ----- What is stored -----

	@Test
	public void theOthersStay() {
		kept("un", "copy");
		kept("deux", "copy");
		Workflows.Workflow changed = new Workflows.Workflow("un", "Nouveau nom");
		Workflows.keep(p, changed);
		Assert.assertEquals("Nouveau nom", Workflows.all(p).get(0).name);
		Assert.assertEquals("Nom deux", Workflows.get(p, "deux").name);
		Assert.assertNull(Workflows.get(p, "trois"));
		Workflows.remove(p, "un");
		Assert.assertEquals(1, Workflows.all(p).size());
		Assert.assertEquals("Nom deux", Workflows.all(p).get(0).name);
	}

	/** A workflow never runs another, nor nothing; and a stored text that cannot be read stops, it is never replaced. */
	@Test
	public void whatIsRefused() {
		Assert.assertTrue(Workflows.takes("copy"));
		Assert.assertTrue(Workflows.takes("wait=" + Shared.Workflows.WAIT_MAX_MS));
		for (String bad : new String[] { Gestes.NONE, "workflow=w", "wait=" + (Shared.Workflows.WAIT_MAX_MS + 1), "rien" })
			Assert.assertFalse(bad, Workflows.takes(bad));
		Assert.assertFalse(Known.takes(Workflows.KEY, 1));
		String key = Roles.tapKey("caps_lock");
		for (Object good : new Object[] { "text=a", "escape" }) Assert.assertTrue("" + good, Known.takes(key, good));
		// One that asks for something is never stored without it.
		for (Object bad : new Object[] { true, "text", "rien" }) Assert.assertFalse("" + bad, Known.takes(key, bad));
		p.edit().putString(Workflows.KEY, "{").commit();
		try {
			Workflows.all(p);
			Assert.fail();
		} catch (IllegalStateException e) {
			Assert.assertEquals(Workflows.KEY, e.getMessage());
		}
	}
}

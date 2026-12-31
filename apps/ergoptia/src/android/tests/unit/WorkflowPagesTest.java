package keyboard;

import android.app.AlertDialog;
import android.content.*;
import android.view.View;
import android.widget.*;
import java.util.*;
import org.json.JSONArray;
import org.json.JSONObject;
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

	private static String step(String kind) {
		return Workflows.named(Shared.Workflows.KINDS_ID, Shared.Workflows.KINDS_NAME, kind);
	}

	/** Keeps workflows as the computers write them: an identity, whose name is « Nom » and it, then its steps. */
	private void keep(String... idsAndSteps) throws Exception {
		JSONArray all = new JSONArray();
		for (int i = 0; i < idsAndSteps.length; i += 2) all.put(
			new JSONObject()
				.put("id", idsAndSteps[i])
				.put("name", "Nom " + idsAndSteps[i])
				.put("origin", "local")
				.put("steps", new JSONArray(idsAndSteps[i + 1]))
		);
		Workflows.save(k, all);
	}

	private static String copies(int n) {
		return "[" + String.join(",", Collections.nCopies(n, "{'kind':'run_action','action':'copy'}")) + "]";
	}

	/** What each step does, a word for each: its kind, and what it holds. */
	private List<String> steps() throws Exception {
		JSONArray steps = Workflows.all(k).getJSONObject(0).getJSONArray("steps");
		List<String> all = new ArrayList<>();
		for (int i = 0; i < steps.length(); i++) {
			JSONObject s = steps.getJSONObject(i);
			String held = s.has("text") ? s.getString("text") : s.has("value") ? s.getString("value") : s.optString("action");
			all.add(s.getString("kind") + " " + (s.has("duration_ms") ? s.getString("duration_ms") : held));
		}
		return all;
	}

	/** The page of the workflows, or of one of them. */
	private void see(String row) throws Exception {
		press(Reglages.WORKFLOWS, row);
	}

	/** A line of the page in sight. */
	private void row(String line) throws Exception {
		for (View w : body())
			if (words(w).startsWith(line)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no line " + line);
	}

	private List<String> page(String start) throws Exception {
		List<String> all = new ArrayList<>();
		for (View w : body())
			if (words(w).startsWith(start)) all.add(words(w).replace("null", "").trim().replaceAll("\\s+", " "));
		return all;
	}

	private static String said() {
		return ShadowToast.getTextOfLatestToast();
	}

	/** One that exists is chosen without making another, and each says how many steps it has. */
	@Test
	public void oneThatExistsIsChosen() throws Exception {
		keep("vide", "[]", "un", copies(1), "deux", copies(2));
		press(Reglages.GESTURES, GESTURE);
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		Assert.assertEquals(Arrays.asList("Nom vide", "Nom un", "Nom deux", Shared.Workflows.ADD + "…"), lines());
		choose("Nom deux");
		Assert.assertEquals("workflow=deux", Gestes.action(p, 2, Gestes.TAP));
		Assert.assertEquals(3, Workflows.all(k).length());
		a.show(Reglages.WORKFLOWS);
		settle(a);
		Assert.assertEquals(Arrays.asList("Nom vide 0 étapes", "Nom un 1 étape", "Nom deux 2 étapes"), page("Nom "));
	}

	/** Made from the page itself, no gesture runs it, and its own page opens; made for a gesture, the gesture runs it. */
	@Test
	public void thePageMakesOne() throws Exception {
		String before = Gestes.action(p, 2, Gestes.TAP);
		see(Shared.Workflows.ADD);
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "  Neuf ");
		Assert.assertNull(dialog());
		Assert.assertEquals("Neuf", Workflows.all(k).getJSONObject(0).getString("name"));
		Assert.assertEquals(before, Gestes.action(p, 2, Gestes.TAP));
		row(Shared.Texts.WORKFLOWS_NAME);
		Assert.assertEquals("Neuf", box(Shared.Texts.WORKFLOWS_NAME).getText().toString());
		fill(Shared.Texts.WORKFLOWS_NAME, "Autre");
		Assert.assertEquals("Autre", Workflows.all(k).getJSONObject(0).getString("name"));
		press(Reglages.GESTURES, GESTURE);
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		choose(Shared.Workflows.ADD + "…");
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "Second");
		String made = Workflows.all(k).getJSONObject(1).getString("id");
		Assert.assertEquals("workflow=" + made, Gestes.action(p, 2, Gestes.TAP));
	}

	/** A name that is too long is said, and its window stays. */
	@Test
	public void aWrongName() throws Exception {
		see(Shared.Workflows.ADD);
		char[] long_ = new char[Shared.Workflows.NAME_BYTES];
		Arrays.fill(long_, 'a');
		// Its bytes count, not its letters.
		long_[0] = 'é';
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, new String(long_));
		Assert.assertEquals(Shared.Texts.WORKFLOWS_LONG_NAME, said());
		// Its length is right, and it holds a sign no system takes in a name.
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, "a\u007fb");
		Assert.assertEquals(
			Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "bad_text"),
			said()
		);
		Assert.assertEquals(0, Workflows.all(k).length());
		fill(Shared.Texts.WORKFLOWS_NAME_HINT, new String(long_).substring(1));
		Assert.assertEquals(1, Workflows.all(k).length());
	}

	@Test
	public void asManyAsAllowed() throws Exception {
		String[] most = new String[2 * Shared.Workflows.WORKFLOWS_MAX];
		for (int i = 0; i < most.length; i += 2) {
			most[i] = "n" + i;
			most[i + 1] = "[]";
		}
		keep(most);
		see(Shared.Workflows.ADD);
		Assert.assertNull(dialog());
		Assert.assertEquals(Shared.Texts.WORKFLOWS_TOO_MANY, said());
		Assert.assertEquals(Shared.Workflows.WORKFLOWS_MAX, Workflows.all(k).length());
	}

	/** A step moves by one place, and goes no further than the ends. */
	@Test
	public void theStepsMove() throws Exception {
		keep(
			"w",
			"[{'kind':'type_text','text':'a'},{'kind':'wait','duration_ms':300},{'kind':'run_action','action':'copy'}]"
		);
		see("Nom w");
		row("1 · ");
		Assert.assertFalse(lines().contains(Shared.Workflows.UP));
		choose(Shared.Workflows.DOWN);
		Assert.assertEquals(Arrays.asList("wait 300", "type_text a", "run_action copy"), steps());
		row("3 · ");
		Assert.assertFalse(lines().contains(Shared.Workflows.DOWN));
		choose(Shared.Workflows.UP);
		Assert.assertEquals(Arrays.asList("wait 300", "run_action copy", "type_text a"), steps());
	}

	/** A step changes where it stands: its window shows what it holds, and says what is wrong with an answer. */
	@Test
	public void theStepsChange() throws Exception {
		keep(
			"w",
			"[{'kind':'wait','duration_ms':300},{'kind':'type_text','text':'a'},{'kind':'open','target_kind':'url','value':'a.fr'}]"
		);
		see("Nom w");
		row("1 · ");
		choose(Shared.Workflows.EDIT);
		choose(Shared.Workflows.OTHER);
		Assert.assertEquals("300", box(Shared.Texts.WORKFLOWS_DURATION).getText().toString());
		for (String wrong : new String[] { "", "1234567890", "" + (Shared.Workflows.WAIT_MAX_MS + 1) }) {
			fill(Shared.Texts.WORKFLOWS_DURATION, wrong);
			Assert.assertEquals(wrong, Shared.Workflows.RANGE.replace("{most}", "" + Shared.Workflows.WAIT_MAX_MS), said());
		}
		fill(Shared.Texts.WORKFLOWS_DURATION, "20");
		Assert.assertEquals(Arrays.asList("wait 20", "type_text a", "open a.fr"), steps());
		row("2 · ");
		choose(Shared.Workflows.EDIT);
		Assert.assertEquals("a", box(step("type_text")).getText().toString());
		fill(step("type_text"), "b");
		Assert.assertEquals(Arrays.asList("wait 20", "type_text b", "open a.fr"), steps());
		row("3 · ");
		choose(Shared.Workflows.EDIT);
		choose(Shared.Texts.ACTIONS_LINK);
		Assert.assertEquals("a.fr", box("exemple.fr").getText().toString());
		fill("exemple.fr", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_ADDRESS, said());
		fill("exemple.fr", "ergopti.fr");
		Assert.assertEquals(Arrays.asList("wait 20", "type_text b", "open ergopti.fr"), steps());
	}

	/** A step that runs an action becomes what the one chosen does, and asks for what it needs. */
	@Test
	public void anActionBecomesAnother() throws Exception {
		keep("w", copies(1));
		see("Nom w");
		row("1 · ");
		choose(Shared.Workflows.EDIT);
		choose("Écrire un texte…");
		fill("Texte à écrire", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_TEXT, said());
		fill("Texte à écrire", "b");
		Assert.assertEquals(Arrays.asList("type_text b"), steps());
	}

	/** One step more than allowed is refused, and nothing is kept of it; one removed gives the place back. */
	@Test
	public void asManyStepsAsAllowed() throws Exception {
		int most = Workflows.rules(k).getJSONObject("catalogue").getJSONObject("limits").getInt("steps_max");
		keep("w", copies(most));
		see("Nom w");
		row(Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("wait"));
		choose("500 ms");
		Assert.assertEquals(
			Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "too_many_steps"),
			said()
		);
		Assert.assertEquals(most, steps().size());
		row("1 · ");
		choose(Shared.Workflows.REMOVE_STEP);
		row(Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("wait"));
		choose("500 ms");
		Assert.assertEquals("wait 500", steps().get(most - 1));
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

	// ----- What is stored -----

	@Test
	public void theOthersStay() throws Exception {
		keep("un", copies(1), "deux", copies(1));
		see("Nom un");
		row(Shared.Texts.WORKFLOWS_DELETE);
		Assert.assertEquals(1, Workflows.all(k).length());
		Assert.assertEquals("Nom deux", Workflows.all(k).getJSONObject(0).getString("name"));
		Assert.assertNull(Workflows.find(Workflows.all(k), "un"));
	}

	/** A text that is no list of workflows is not one of the settings; and an action that asks for something needs it. */
	@Test
	public void whatIsRefused() throws Exception {
		Assert.assertFalse(Known.takes(Workflows.KEY, 1));
		Assert.assertFalse(Known.takes(Workflows.KEY, "{"));
		String key = Roles.tapKey("caps_lock");
		for (Object good : new Object[] { "text=a", "escape" }) Assert.assertTrue("" + good, Known.takes(key, good));
		// One that asks for something is never stored without it.
		for (Object bad : new Object[] { true, "text", "rien" }) Assert.assertFalse("" + bad, Known.takes(key, bad));
	}

	/** A file nothing can read is never replaced by the choice of a gesture: its page opens, and says it. */
	@Test
	public void aBrokenFileIsNotReplaced() throws Exception {
		press(Reglages.GESTURES, GESTURE);
		p.edit().putString(Workflows.KEY, "{").commit();
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		Assert.assertNull(dialog());
		Assert.assertEquals(Arrays.asList(Shared.Workflows.DELETE), page(Shared.Workflows.DELETE));
		Assert.assertEquals("{", p.getString(Workflows.KEY, ""));
	}
}

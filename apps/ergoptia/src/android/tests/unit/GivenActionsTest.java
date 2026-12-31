package keyboard;

import android.content.*;
import android.text.Selection;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The actions that need something the user gives them, those of a line or a paragraph, and the workflows made of them. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class GivenActionsTest extends Options {

	private static final int YES = DialogInterface.BUTTON_POSITIVE;

	/** A field that remembers the keys sent to it, « code+modifiers ». */
	private static final class Told extends Fake {

		final List<String> keys = new ArrayList<>();

		Told(View v) {
			super(v);
		}

		public boolean sendKeyEvent(KeyEvent e) {
			if (e.getAction() == KeyEvent.ACTION_DOWN) keys.add(e.getKeyCode() + "+" + e.getMetaState());
			return super.sendKeyEvent(e);
		}
	}

	private Told field;

	/** A field with this text, where « | » is the cursor, or one end of the selection. */
	private void text(String s) {
		if (k == null) {
			open(1170);
			p.edit().putBoolean("caps", false).putBoolean("words_fr", false).putBoolean("words_en", false).commit();
			settle(a);
		}
		k.f = field = new Told(v);
		int from = s.indexOf('|'),
			to = s.lastIndexOf('|');
		field.e.append(s.replace("|", ""));
		Selection.setSelection(field.e, from, to == from ? from : to - 1);
	}

	private void is(String s) {
		StringBuilder b = new StringBuilder(field.e);
		int from = Selection.getSelectionStart(field.e),
			to = Selection.getSelectionEnd(field.e);
		b.insert(Math.max(from, to), '|');
		if (from != to) b.insert(Math.min(from, to), '|');
		Assert.assertEquals(s, b.toString());
	}

	private void does(String action, String before, String after) {
		text(before);
		k.act(action);
		is(after);
	}

	@Test
	public void aLine() {
		does("selectline", "un\nde|ux trois\nquatre", "un\n|deux trois|\nquatre");
		does("selectline", "u|n\nde|ux\ntrois", "|un\ndeux|\ntrois");
		does("parens", "un\n  de|ux trois \nquatre", "un\n|  (deux trois) \nquatre");
		k.act("undo");
		is("un\n  de|ux trois \nquatre");
		// Nothing to go around.
		does("parens", "un\n|\nquatre", "un\n|\nquatre");
	}

	/** The cases both phones replay; the application moves to the ends of its text at the keys of a computer. */
	@Test
	public void everyCaretOfTheSharedCases() throws Exception {
		org.json.JSONArray cases = ExtrasTest.shared("caret_vectors.json", "cases"),
			ends = ExtrasTest.shared("caret_vectors.json", "ends");
		Assert.assertTrue(cases.length() > 12);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			String action = x.getString("action");
			does(action, x.getString("from"), x.getString("to"));
			if (!action.startsWith("delete")) continue;
			// Two changes without a pause are one step to undo.
			android.os.SystemClock.sleep(History.PAUSE_MS + 1);
			k.act("undo");
			is(x.getString("from"));
		}
		Assert.assertEquals(5, ends.length());
		for (int i = 0; i < ends.length(); i++) {
			String action = ends.getJSONObject(i).getString("action");
			text(ends.getJSONObject(i).getString("from"));
			k.act(action);
			int key = action.endsWith("end") ? KeyEvent.KEYCODE_MOVE_END : KeyEvent.KEYCODE_MOVE_HOME;
			int with = action.startsWith("doc") ? Modifiers.CONTROL : 0;
			Assert.assertEquals(action, Arrays.asList(key + "+" + with), field.keys);
		}
	}

	/** Half an emoji is never left behind, nor is the cursor put in its middle, where the text read is cut. */
	@Test
	public void aCutEmoji() {
		Assert.assertEquals(2, Actions.toLineStart("\ude00bc"));
		Assert.assertEquals(2, Actions.toLineEnd("bc\ud83d"));
	}

	/** A terminal tells nothing of its text: it gets the keys of a computer. */
	@Test
	public void aFieldThatTellsNothing() {
		text("|");
		field.mute = true;
		k.act("selectline");
		k.act("paraprev");
		k.act("paranext");
		String ctrl = "+" + Modifiers.CONTROL;
		Assert.assertEquals(
			Arrays.asList(
				KeyEvent.KEYCODE_MOVE_HOME + "+0",
				KeyEvent.KEYCODE_MOVE_END + "+" + Modifiers.SHIFTED,
				KeyEvent.KEYCODE_DPAD_UP + ctrl,
				KeyEvent.KEYCODE_DPAD_DOWN + ctrl
			),
			field.keys
		);
		k.act("parens");
		Assert.assertEquals("()", field.e.toString());
	}

	@Test
	public void theShortcutsOfTheApplications() {
		text("|");
		for (String id : new String[] { "pageup", "pagedown", "find" }) k.act(id);
		Assert.assertEquals(
			Arrays.asList(
				KeyEvent.KEYCODE_PAGE_UP + "+0",
				KeyEvent.KEYCODE_PAGE_DOWN + "+0",
				KeyEvent.KEYCODE_F + "+" + Modifiers.CONTROL
			),
			field.keys
		);
	}

	@Test
	public void aSelectionIsWrapped() {
		does("wrap=(", "un |deux| trois", "un (|deux|) trois");
		does("wrap=« ", "un |deux| trois", "un « |deux| » trois");
		does("wrap=(", "un| deux", "un| deux");
	}

	@Test
	public void aLinkOpens() {
		text("|");
		String[][] links = {
			{ "exemple.fr/page?a=b", "https://exemple.fr/page?a=b" },
			{ "exemple.fr:8080", "https://exemple.fr:8080" },
			{ " HTTP://exemple.fr ", "http://exemple.fr" },
			{ "mailto:moi@exemple.fr", "mailto:moi@exemple.fr" },
		};
		for (String[] l : links) {
			Assert.assertTrue(l[0], Gestes.takes("link=" + l[0]));
			k.act("link=" + l[0]);
			Intent i = Shadows.shadowOf(k).getNextStartedActivity();
			Assert.assertEquals(Intent.ACTION_VIEW, i.getAction());
			Assert.assertEquals(l[1], i.getDataString());
		}
		for (String l : new String[] {
			"",
			"deux mots",
			"file:///sdcard/a",
			"content://a/b",
			"intent:#Intent;end",
			"javascript:1",
		})
			Assert.assertFalse(l, Gestes.takes("link=" + l));
	}

	/** The page of a picture opens in the browser; a phone without one says so, and the keyboard goes on. */
	@Test
	public void aPageOpensOrSaysWhyNot() {
		text("|");
		k.open("https://exemple.fr/image");
		Assert.assertEquals("https://exemple.fr/image", Shadows.shadowOf(k).getNextStartedActivity().getDataString());
		Assert.assertFalse(bar(), bar().contains("navigateur"));
		Shadows.shadowOf(k.getApplication()).checkActivities(true);
		k.open("https://exemple.fr/image");
		Assert.assertNull(Shadows.shadowOf(k).getNextStartedActivity());
		Assert.assertTrue(bar(), bar().contains("Aucun navigateur sur ce téléphone"));
	}

	/** Puts an application on the phone, with an icon to open it. */
	private void installed(String app, String name) {
		ShadowPackageManager m = Shadows.shadowOf(k.getPackageManager());
		ComponentName c = new ComponentName(app, app + ".Main");
		android.content.pm.PackageInfo i = new android.content.pm.PackageInfo();
		i.packageName = app;
		i.applicationInfo = new android.content.pm.ApplicationInfo();
		i.applicationInfo.packageName = app;
		i.applicationInfo.nonLocalizedLabel = name;
		m.installPackage(i);
		m.addActivityIfNotPresent(c);
		IntentFilter f = new IntentFilter(Intent.ACTION_MAIN);
		f.addCategory(Intent.CATEGORY_LAUNCHER);
		m.addIntentFilterForActivity(c, f);
	}

	@Test
	public void anApplicationOpens() throws Exception {
		text("|");
		installed("org.carnet", "Carnet");
		p.edit().putString(Gestes.key(2, Gestes.TAP), "none").commit();
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Ouvrir une application…");
		listed();
		settle(a);
		choose("Carnet");
		String action = Gestes.action(p, 2, Gestes.TAP);
		Assert.assertEquals("app=org.carnet", action);
		Assert.assertEquals("Ouvrir Carnet", Gestes.name(k, action));
		k.act(action);
		Assert.assertEquals("org.carnet", Shadows.shadowOf(k).getNextStartedActivity().getComponent().getPackageName());
		// It was removed from the phone since.
		k.act("app=org.parti");
		Assert.assertNull(Shadows.shadowOf(k).getNextStartedActivity());
		Assert.assertEquals("Aucune application ne peut le faire", ShadowToast.getTextOfLatestToast());
	}

	/** The window in front: closing one brings back the one it opened from. */
	@Override
	android.app.AlertDialog dialog() {
		List<android.app.Dialog> all = ShadowDialog.getShownDialogs();
		for (int i = all.size() - 1; i >= 0; i--) if (all.get(i).isShowing()) return (android.app.AlertDialog) all.get(i);
		return null;
	}

	/** Touches the line of a list that says this. */
	private void choose(String line) {
		ListAdapter l = dialog().getListView().getAdapter();
		for (int i = 0; i < l.getCount(); i++) if (String.valueOf(l.getItem(i)).equals(line)) {
			dialog().getListView().performItemClick(null, i, i);
			settle(a);
			return;
		}
		Assert.fail("no line " + line);
	}

	private void fill(String hint, String text) {
		find(dialog().getWindow().getDecorView(), EditText.class, hint).setText(text);
		dialog().getButton(YES).performClick();
		settle(a);
	}

	private void inWindow(String line) {
		for (View w : pressed(dialog().getWindow().getDecorView()))
			if (words(w).startsWith(line)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no line " + line);
	}

	/** A wrong address keeps its window open, and says why. */
	@Test
	public void aWrongLinkIsSaid() throws Exception {
		text("|");
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Ouvrir un lien…");
		fill("exemple.fr", "file:///sdcard/a");
		Assert.assertEquals("Cette adresse ne peut pas s’ouvrir d’ici", ShadowToast.getTextOfLatestToast());
		Assert.assertNotNull(dialog());
		fill("exemple.fr", "ergopti.fr");
		Assert.assertEquals("link=ergopti.fr", Gestes.action(p, 2, Gestes.TAP));
	}

	/** An empty answer keeps the window open; the one already given is there again. */
	@Test
	public void anEmptyAnswerIsSaid() throws Exception {
		text("|");
		String gesture = Gestes.key(2, Gestes.TAP);
		p.edit().putString(gesture, "link=ergopti.fr").commit();
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Ouvrir un lien…");
		Assert.assertEquals(
			"ergopti.fr",
			find(dialog().getWindow().getDecorView(), EditText.class, "exemple.fr").getText().toString()
		);
		fill("exemple.fr", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_ADDRESS, ShadowToast.getTextOfLatestToast());
		dialog().dismiss();
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Écrire un texte…");
		fill("Texte à écrire", "");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_TEXT, ShadowToast.getTextOfLatestToast());
		Assert.assertEquals("link=ergopti.fr", p.getString(gesture, ""));
	}

	/** A name the rules refuse makes nothing, and the choice of a workflow in a wrong file opens the page that says why. */
	@Test
	public void aRefusedWorkflowIsNotChosen() throws Exception {
		text("|");
		String before = Gestes.action(p, 2, Gestes.TAP);
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Lancer un workflow…");
		choose("Nouveau workflow…");
		fill("Signature, adresse, formulaire…", "a\u0007b");
		Assert.assertEquals("texte vide ou caractère de contrôle", ShadowToast.getTextOfLatestToast());
		fill("Signature, adresse, formulaire…", "ab");
		Assert.assertEquals(1, Workflows.all(k).length());
		Assert.assertEquals("ab", Workflows.all(k).getJSONObject(0).getString("name"));
		p.edit().putString(Gestes.key(2, Gestes.TAP), before).putString(Workflows.KEY, "{'workflows':[{}]}").commit();
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Lancer un workflow…");
		Assert.assertNull(dialog());
		tapRow(Shared.Workflows.DELETE);
		Assert.assertEquals(0, Workflows.all(k).length());
		Assert.assertEquals(before, Gestes.action(p, 2, Gestes.TAP));
	}

	/** A workflow is made from the choice of an action, runs with its wait, and changes in its page. */
	@Test
	public void aWorkflow() throws Exception {
		text("|");
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose("Lancer un workflow…");
		choose("Nouveau workflow…");
		fill("Signature, adresse, formulaire…", "Adresse");
		String action = Gestes.action(p, 2, Gestes.TAP);
		Assert.assertEquals("Workflow : Adresse", Gestes.name(k, action));
		// Its page is there for its steps.
		tapRow(Shared.Texts.WORKFLOWS_ADD_STEP);
		choose("Taper du texte");
		fill("Taper du texte", "1 rue");
		tapRow(Shared.Texts.WORKFLOWS_ADD_STEP);
		choose("Attendre");
		choose(Shared.Workflows.OTHER);
		fill("Durée en millisecondes", "999999999");
		Assert.assertEquals(
			"De 0 à " + Shared.Workflows.WAIT_MAX_MS + " millisecondes",
			ShadowToast.getTextOfLatestToast()
		);
		fill("Durée en millisecondes", "300");
		does("Sélectionner la ligne");
		Assert.assertTrue(Known.takes(Workflows.KEY, p.getString(Workflows.KEY, null)));
		k.act(action);
		idle(0);
		is("1 rue|");
		idle(299);
		is("1 rue|");
		idle(1);
		is("|1 rue|");
		// Its steps move in its page, where it is reached from the gestures too.
		press(Reglages.GESTURES, Shared.Workflows.MINE);
		tapRow("Adresse");
		tapRow("3 · ");
		choose("Monter");
		tapRow("1 · ");
		choose("Retirer l’étape");
		Assert.assertEquals("[run_action, wait]", kinds(0).toString());
		tapRow(Shared.Texts.WORKFLOWS_DELETE);
		Assert.assertEquals(0, Workflows.all(k).length());
		Assert.assertEquals(Shared.Texts.WORKFLOWS_GONE, Gestes.name(k, action));
		k.act(action);
		idle(0);
		is("|1 rue|");
	}

	/** Adds a step that runs this action. */
	private void does(String action) throws Exception {
		tapRow(Shared.Texts.WORKFLOWS_ADD_STEP);
		for (int i = 0; i < Shared.Workflows.KINDS_ID.length; i++) if (
			Shared.Workflows.KINDS_ID[i].equals("run_action")
		) choose(Shared.Workflows.KINDS_NAME[i]);
		choose(action);
	}

	private static void idle(int ms) {
		ShadowLooper.idleMainLooper(ms, java.util.concurrent.TimeUnit.MILLISECONDS);
	}

	private void tapRow(String line) {
		for (View w : pressed(a.getWindow().getDecorView()))
			if (words(w).startsWith(line)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no line " + line);
	}

	private List<String> kinds(int workflow) throws Exception {
		List<String> kinds = new ArrayList<>();
		org.json.JSONArray l = Workflows.all(k).getJSONObject(workflow).getJSONArray("steps");
		for (int i = 0; i < l.length(); i++) kinds.add(l.getJSONObject(i).getString("kind"));
		return kinds;
	}

	/** What a step does is chosen among the actions, and kept as every system writes it. */
	@Test
	public void everyActionIsAStep() throws Exception {
		text("|");
		installed("org.carnet", "Carnet");
		p.edit()
			.putString(Workflows.KEY, "{'schema_version':1,'workflows':[{'id':'w','name':'w','origin':'local','steps':[]}]}")
			.commit();
		press(Reglages.WORKFLOWS, "w");
		does(Shared.Texts.ACTIONS_WRAP);
		choose("(…)");
		does(Shared.Texts.ACTIONS_LINK);
		fill("exemple.fr", "ergopti.fr");
		does(Shared.Texts.ACTIONS_APP);
		listed();
		settle(a);
		choose("Carnet");
		does(Shared.Texts.ACTIONS_WORKFLOW);
		choose("w");
		// It would run itself: refused, said, and nothing of it stays.
		Assert.assertEquals(
			"un workflow se lance lui-même, directement ou à travers un autre",
			ShadowToast.getTextOfLatestToast()
		);
		Assert.assertEquals("[run_action, open, open]", kinds(0).toString());
		tapRow("3 · ");
		choose(Shared.Workflows.EDIT);
		choose(Shared.Texts.ACTIONS_LINK);
		fill("exemple.fr", "mailto:moi@exemple.fr");
		org.json.JSONObject step = Workflows.all(k).getJSONObject(0).getJSONArray("steps").getJSONObject(2);
		Assert.assertEquals("url mailto:moi@exemple.fr", step.getString("target_kind") + " " + step.getString("value"));
	}

	/** A keyboard that was hidden writes nothing by itself in the field that comes next. */
	@Test
	public void aHiddenKeyboardStopsIt() {
		text("|");
		stored("{'kind':'type_text','text':'a'},{'kind':'wait','duration_ms':100},{'kind':'type_text','text':'b'}");
		k.act("workflow=w");
		idle(0);
		k.onWindowHidden();
		idle(200);
		is("a|");
	}

	/** One workflow as the first version of the phone stored it: without what made it. */
	private void stored(String steps) {
		p.edit()
			.putString(Workflows.KEY, "{'schema_version':1,'workflows':[{'id':'w','name':'w','steps':[" + steps + "]}]}")
			.commit();
	}

	/** The signs that go around a selection are chosen in a list. */
	@Test
	public void theSignsAreChosen() throws Exception {
		text("|");
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		choose(Needs.NAMES[0]);
		choose(Shared.WrapSymbols.PAIRS_LEFT[1] + "…" + Shared.WrapSymbols.PAIRS_RIGHT[1]);
		String action = Gestes.action(p, 2, Gestes.TAP);
		Assert.assertEquals("wrap=" + Shared.WrapSymbols.PAIRS_LEFT[1], action);
		Assert.assertTrue(Gestes.name(k, action).startsWith("Encadrer : "));
	}

	/** Every kind of step the first version stored is read, runs, and is kept with what every system asks for. */
	@Test
	public void theStoredWorkflows() throws Exception {
		text("|");
		installed("org.a", "A");
		stored(
			"{'kind':'type_text','text':'a=b'},{'kind':'wait','duration_ms':5}" +
				",{'kind':'open','target_kind':'app','value':'org.a'},{'kind':'open','target_kind':'url','value':'b.fr'}" +
				",{'kind':'run_action','action':'selectline'},{'kind':'run_action','action':'wrap','parameter':'('}"
		);
		Assert.assertTrue(Known.takes(Workflows.KEY, p.getString(Workflows.KEY, "")));
		k.act("workflow=w");
		idle(10);
		is("(|a=b|)");
		Assert.assertEquals("https://b.fr", Shadows.shadowOf(k).getNextStartedActivity().getDataString());
		Assert.assertEquals("org.a", Shadows.shadowOf(k).getNextStartedActivity().getComponent().getPackageName());
		Workflows.save(k, Workflows.all(k));
		Assert.assertEquals(
			"local",
			new org.json.JSONObject(p.getString(Workflows.KEY, ""))
				.getJSONArray("workflows")
				.getJSONObject(0)
				.getString("origin")
		);
	}

	/**
	 * A text that is no list of workflows is refused; one wrong workflow in a list is told in its page, for the others are
	 * worth keeping, and none of them runs.
	 */
	@Test
	public void theWrongWorkflows() throws Exception {
		text("|");
		Assert.assertEquals(
			Shared.Texts.WORKFLOWS_LONG_NAME,
			Workflows.wrongName(new String(new char[99]).replace("\0", "é"))
		);
		StringBuilder many = new StringBuilder();
		for (int i = 0; i < Shared.Workflows.WORKFLOWS_MAX; i++) many
			.append(i == 0 ? "" : ",")
			.append("{'id':'" + i + "','name':'n','steps':[]}");
		String list = "{'schema_version':1,'workflows':[%s]}";
		Assert.assertTrue(Known.takes(Workflows.KEY, String.format(list, many)));
		p.edit().putString(Workflows.KEY, String.format(list, many)).commit();
		press(Reglages.WORKFLOWS, Shared.Workflows.ADD);
		Assert.assertEquals(Shared.Texts.WORKFLOWS_TOO_MANY, ShadowToast.getTextOfLatestToast());
		for (String bad : new String[] { "{", "[]", "{}", String.format(list, many + ",{}") })
			Assert.assertFalse(bad, Known.takes(Workflows.KEY, bad));
		for (String bad : new String[] {
			"{'kind':'wait','duration_ms':-5}",
			"{'kind':'run_action','action':'nothing_known'}",
			"{'kind':'run_action','action':'wrap','parameter':'x'}",
			"{'kind':'mouse_click','x':1,'y':1}",
		}) {
			stored(bad);
			k.act("workflow=w");
			idle(10);
			is("|");
			Assert.assertNull(bad, Shadows.shadowOf(k).getNextStartedActivity());
			a.show(Reglages.WORKFLOWS);
			settle(a);
		}
	}

	/** An action that needs something is stored with it, never alone; the key of a physical keyboard may have one too. */
	@Test
	public void whatIsStored() {
		for (String id : Needs.IDS) Assert.assertFalse(id, Gestes.takes(id));
		for (String bad : new String[] { "text", "wrap=x", "app=", "nothing=a" })
			Assert.assertFalse(bad, Gestes.takes(bad));
		Assert.assertTrue(Known.takes(Roles.tapKey("caps_lock"), "link=ergopti.fr"));
		Assert.assertFalse(Known.takes(Roles.tapKey("caps_lock"), "link"));
		Assert.assertFalse(Known.takes(Roles.holdKey("caps_lock"), "link=ergopti.fr"));
		Assert.assertTrue(Known.takes(Navigation.KEY + "KeyD", "text=a"));
	}
}

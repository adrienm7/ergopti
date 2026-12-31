package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.view.KeyEvent;
import android.view.View;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowToast;
import org.robolectric.util.ReflectionHelpers;

/** The workflows where a step is rare, a file comes from elsewhere, or an answer is wrong then right. */
public class WorkflowEdgesTest extends Fingers {

	private View all;
	private Reglages a;

	/** One workflow, « Un », of the identity wf_1, and what its file says besides. */
	private void workflow(String steps) throws Exception {
		open("caps", "false", "correct", "off", "learn", "false", "layout", "azerty");
		stored("{'id':'wf_1','name':'Un','origin':'local','steps':" + steps + "}");
	}

	private void stored(String... workflows) {
		Store.prefs(k)
			.edit()
			.putString(Workflows.KEY, "{'schema_version':1,'workflows':[" + String.join(",", workflows) + "]}")
			.commit();
	}

	private void run(int n) {
		k.act(Needs.of(Needs.WORKFLOW, "wf_" + n));
		pass(SHORT);
	}

	private String said() {
		StringBuilder b = new StringBuilder();
		for (Tip t : v.tips) b.append(t.label);
		return b.toString();
	}

	/** The page of the workflow « Un ». */
	private void opened() throws Exception {
		// A file the rules refuse would show another page.
		Assert.assertEquals("Un", Workflows.all(k).getJSONObject(0).getString("name"));
		listed();
		row(all, "Un");
	}

	private void listed() {
		a = page();
		a.show(Reglages.WORKFLOWS);
		settle();
		all = a.getWindow().getDecorView();
	}

	private static String step(String kind) {
		return Workflows.named(Shared.Workflows.KINDS_ID, Shared.Workflows.KINDS_NAME, kind);
	}

	private static String condition(String type) {
		return Workflows.named(Shared.Workflows.CONDITIONS_ID, Shared.Workflows.CONDITIONS_NAME, type);
	}

	private static String op(String id) {
		return Workflows.named(Shared.Workflows.OPS_ID, Shared.Workflows.OPS_NAME, id);
	}

	private JSONArray steps() throws Exception {
		return Workflows.all(k).getJSONObject(0).getJSONArray("steps");
	}

	private JSONObject last() throws Exception {
		return steps().getJSONObject(steps().length() - 1);
	}

	private void is(String expected, JSONObject got) throws Exception {
		JSONObject e = new JSONObject(expected);
		Assert.assertEquals(got.toString(), e.length(), got.length());
		for (java.util.Iterator<String> i = e.keys(); i.hasNext(); ) {
			String key = i.next();
			Assert.assertEquals(key, e.get(key).toString(), got.get(key).toString());
		}
	}

	/** Adds a step by its name. */
	private void adds(String kind) {
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step(kind));
	}

	private static String toast() {
		return ShadowToast.getTextOfLatestToast();
	}

	// ----- What runs -----

	/** Each key of the shared list is a key of Android, but the signs and the function keys no Android keyboard has. */
	@Test
	public void theKeysOfACombination() {
		Object[][] keys = {
			{ "a", KeyEvent.KEYCODE_A },
			{ "z", KeyEvent.KEYCODE_Z },
			{ "0", KeyEvent.KEYCODE_0 },
			{ "9", KeyEvent.KEYCODE_9 },
			{ ".", KeyEvent.KEYCODE_PERIOD },
			{ ",", KeyEvent.KEYCODE_COMMA },
			{ "/", KeyEvent.KEYCODE_UNKNOWN },
			{ ";", KeyEvent.KEYCODE_UNKNOWN },
			{ "~", KeyEvent.KEYCODE_UNKNOWN },
			{ "+", KeyEvent.KEYCODE_UNKNOWN },
			{ "😀", KeyEvent.KEYCODE_UNKNOWN },
			{ "enter", KeyEvent.KEYCODE_ENTER },
			{ "tab", KeyEvent.KEYCODE_TAB },
			{ "escape", KeyEvent.KEYCODE_ESCAPE },
			{ "backspace", KeyEvent.KEYCODE_DEL },
			{ "delete", KeyEvent.KEYCODE_FORWARD_DEL },
			{ "insert", KeyEvent.KEYCODE_INSERT },
			{ "space", KeyEvent.KEYCODE_SPACE },
			{ "up", KeyEvent.KEYCODE_DPAD_UP },
			{ "down", KeyEvent.KEYCODE_DPAD_DOWN },
			{ "left", KeyEvent.KEYCODE_DPAD_LEFT },
			{ "right", KeyEvent.KEYCODE_DPAD_RIGHT },
			{ "home", KeyEvent.KEYCODE_MOVE_HOME },
			{ "end", KeyEvent.KEYCODE_MOVE_END },
			{ "page_up", KeyEvent.KEYCODE_PAGE_UP },
			{ "page_down", KeyEvent.KEYCODE_PAGE_DOWN },
			{ "f1", KeyEvent.KEYCODE_F1 },
			{ "f12", KeyEvent.KEYCODE_F12 },
			{ "f13", KeyEvent.KEYCODE_UNKNOWN },
		};
		for (Object[] one : keys) Assert.assertEquals("" + one[0], one[1], Workflows.code((String) one[0]));
	}

	@Test
	public void theModifiersOfACombination() throws Exception {
		workflow("[{'kind':'send_keys','combo':'alt+f4'},{'kind':'send_keys','combo':'super+a'}]");
		run(1);
		String got = received();
		Assert.assertTrue(got, got.contains("+f4/alt"));
		Assert.assertTrue(got, got.contains("+a/meta"));
		stored("{'id':'wf_1','name':'Un','origin':'local','steps':[{'kind':'send_keys','combo':'ctrl+f13'}]}");
		run(1);
		Assert.assertEquals("", received());
		Assert.assertTrue(said(), said().startsWith("« Un » s’est arrêté à l’étape 1 : "));
	}

	@Test
	public void aNotificationIsTheLineOfTheBar() throws Exception {
		workflow("[{'kind':'notify','text':'fini'}]");
		run(1);
		Assert.assertEquals("fini", said());
	}

	@Test
	public void anActionGetsWhatItNeeds() throws Exception {
		workflow("[{'kind':'run_action','action':'wrap','parameter':'('}]");
		k.f.e.append("mot");
		android.text.Selection.setSelection(k.f.e, 0, 3);
		run(1);
		Assert.assertEquals("(mot)", text());
		// Without it nothing can be done, and the run says so.
		stored("{'id':'wf_1','name':'Un','origin':'local','steps':[{'kind':'run_action','action':'wrap'}]}");
		run(1);
		Assert.assertTrue(said(), said().startsWith("« Un » s’est arrêté à l’étape 1 : "));
	}

	@Test
	public void whatIsNotThereStopsIt() throws Exception {
		workflow("[{'kind':'open','target_kind':'app','value':'org.example.none'}]");
		run(1);
		Assert.assertEquals(Shared.Texts.ACTIONS_NOBODY_CAN, toast());
		Assert.assertTrue(said(), said().startsWith("« Un » s’est arrêté à l’étape 1 : "));
		stored("{'id':'wf_1','name':'Un','origin':'local','steps':[{'kind':'type_text','text':'a'}]}");
		Fake field = k.f;
		k.f = null;
		run(1);
		k.f = field;
		Assert.assertEquals("", text());
		Assert.assertTrue(said(), said().startsWith("« Un » s’est arrêté à l’étape 1 : "));
	}

	@Test
	public void anEmptyClipboardIsAnEmptyText() throws Exception {
		workflow("[{'kind':'clipboard_get','into':'c'},{'kind':'type_text','text':'<{{c}}>'}]");
		ClipboardManager board = (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
		board.clearPrimaryClip();
		run(1);
		Assert.assertEquals("<>", text());
		ClipData none = ClipData.newPlainText("", "x");
		ReflectionHelpers.<List<?>>getField(none, "mItems").clear();
		board.setPrimaryClip(none);
		run(1);
		Assert.assertEquals("<>", text());
	}

	// ----- The file -----

	@Test
	public void aFileFromElsewhere() throws Exception {
		open();
		String one = "{'id':'wf_1','name':'Un','steps':[]}",
			two = "{'id':'wf_2','name':'Deux','origin':'import','steps':[]}";
		stored(one, two);
		JSONArray read = Workflows.all(k);
		Assert.assertEquals("local", read.getJSONObject(0).getString("origin"));
		Assert.assertEquals("import", read.getJSONObject(1).getString("origin"));
		Assert.assertEquals("2 workflows", Workflows.told(k));
		stored(one);
		Assert.assertEquals("1 workflow", Workflows.told(k));
		stored();
		Assert.assertEquals("", Workflows.told(k));
		for (String wrong : new String[] { "{}", "{'schema_version':1,'workflows':[1]}" }) {
			Store.prefs(k).edit().putString(Workflows.KEY, wrong).commit();
			Assert.assertEquals(wrong, 0, Workflows.usable(k).length());
		}
		Assert.assertFalse(Known.takes(Workflows.KEY, 1));
		Assert.assertFalse(Known.takes(Workflows.KEY, "{}"));
		Assert.assertTrue(Known.takes(Workflows.KEY, "{'workflows':[]}"));
		Assert.assertTrue(Workflows.reads(""));
		// The next one takes the first free identity.
		stored(one);
		read = Workflows.all(k);
		Assert.assertEquals("wf_2", Workflows.added(read, " Trois ").getString("id"));
		Assert.assertEquals("Trois", read.getJSONObject(1).getString("name"));
		Assert.assertEquals("unheard", step("unheard"));
	}

	/** An action that needs something is no value of a setting without it. */
	@Test
	public void anActionWithoutWhatItNeedsIsNoValue() {
		String key = Navigation.KEY + Navigation.keys().get(0);
		Assert.assertTrue(Known.takes(key, "copy"));
		Assert.assertTrue(Known.takes(key, "wrap=("));
		Assert.assertFalse(Known.takes(key, "wrap"));
		Assert.assertFalse(Known.takes(key, "unheard"));
		Assert.assertFalse(Known.takes(key, 1));
	}

	/** The choice of a workflow for a gesture writes nothing over a file at fault: its page says what is wrong. */
	@Test
	public void aFileAtFaultIsShownWhereOneIsChosen() throws Exception {
		open();
		String wrong = "{'schema_version':1,'workflows':[{}]}";
		Store.prefs(k).edit().putString(Workflows.KEY, wrong).commit();
		a = page();
		a.show(Reglages.GESTURES);
		settle();
		all = a.getWindow().getDecorView();
		row(all, Gestes.MOVE_NAMES[1]);
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		Assert.assertNotNull(says(all, Shared.Workflows.DELETE));
		Assert.assertEquals(wrong, Store.prefs(k).getString(Workflows.KEY, ""));
	}

	@Test
	public void aNameWithATabIsNone() throws Exception {
		open();
		listed();
		press(all, Shared.Workflows.ADD);
		answer("a\tb");
		Assert.assertEquals(
			Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "bad_text"),
			toast()
		);
		Assert.assertEquals(0, Workflows.all(k).length());
		// The one refused is not kept beside the good one.
		answer("ab");
		Assert.assertEquals(1, Workflows.all(k).length());
		row(all, Shared.Texts.WORKFLOWS_NAME);
		answer(" ");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_NAME, toast());
		Assert.assertEquals("ab", Workflows.all(k).getJSONObject(0).getString("name"));
	}

	// ----- The page -----

	/** What each step does reads in its line, that of a computer too. */
	@Test
	public void eachStepSaysWhatItDoes() throws Exception {
		workflow(
			"[{'kind':'mouse_click','x':1,'y':1}" +
				",{'kind':'send_keys','combo':'super+f5'},{'kind':'send_keys','combo':'ctrl++'}" +
				",{'kind':'clipboard_get','into':'lu'}" +
				",{'kind':'set_variable','name':'nom','value':'Zoé'}" +
				",{'kind':'open','target_kind':'url','value':'example.org'}" +
				",{'kind':'run_action','action':'copy'}" +
				",{'kind':'run_action','action':'wrap'}" +
				",{'kind':'run_action','action':'run_workflow','parameter':'wf_9'}" +
				",{'kind':'if','condition':{'type':'app_front','app':'org.example'},'then':[]}" +
				",{'kind':'if','condition':{'type':'matches','source':'variable','variable':'v','op':'equals','value':'1'},'then':[]}]"
		);
		opened();
		String[] lines = {
			"Un téléphone n’a pas de souris.",
			"super + f5",
			"Ctrl + +",
			"lu",
			"nom : Zoé",
			Needs.name(k, "link=example.org"),
			Gestes.name(k, "copy"),
			"wrap",
			Shared.Texts.WORKFLOWS_GONE,
			condition("app_front") + " : org.example",
			"v · " + op("equals") + " 1",
		};
		for (String line : lines) Assert.assertNotNull(line, says(all, line));
		// A step a phone cannot make is moved or taken away, not changed.
		row(all, "1 · " + Workflows.named(Shared.Workflows.ALL_ID, Shared.Workflows.ALL_NAME, "mouse_click"));
		android.widget.ListView l = ShadowAlertDialog.getLatestAlertDialog().getListView();
		Assert.assertEquals(2, l.getAdapter().getCount());
		choose(Shared.Workflows.DOWN);
		Assert.assertEquals("send_keys", steps().getJSONObject(0).getString("kind"));
		Assert.assertEquals("mouse_click", steps().getJSONObject(1).getString("kind"));
	}

	@Test
	public void theStepsThatAskForATextOrTwo() throws Exception {
		workflow("[]");
		opened();
		adds("set_variable");
		answer(" nom ");
		answer(" Zoé ");
		is("{'kind':'set_variable','name':'nom','value':' Zoé '}", last());
		// A wrong name is asked again, and the step is there once.
		adds("clipboard_get");
		answer("à côté");
		Assert.assertEquals(1, steps().length());
		answer("lu");
		is("{'kind':'clipboard_get','into':'lu'}", last());
		Assert.assertEquals(2, steps().length());
		adds("wait");
		choose(Shared.Workflows.OTHER);
		String range = Shared.Workflows.RANGE.replace("{most}", String.valueOf(Shared.Workflows.WAIT_MAX_MS));
		for (String wrong : new String[] { "", String.valueOf(Shared.Workflows.WAIT_MAX_MS + 1), "12345678901" }) {
			ShadowToast.reset();
			answer(wrong);
			Assert.assertEquals(wrong, range, toast());
		}
		answer("750");
		is("{'kind':'wait','duration_ms':750}", last());
	}

	@Test
	public void theStepsThatOpenOrRunSomething() throws Exception {
		workflow("[]");
		opened();
		adds("open");
		choose(Shared.Texts.ACTIONS_LINK);
		answer("");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_ADDRESS, toast());
		answer("file:///a");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_WRONG_ADDRESS, toast());
		answer("example.org");
		is("{'kind':'open','target_kind':'url','value':'example.org'}", last());
		// Changed, it shows what it opened; another kind of thing starts from nothing.
		row(all, "1 · " + step("open"));
		choose(Shared.Workflows.EDIT);
		choose(Shared.Texts.ACTIONS_LINK);
		answer(null);
		is("{'kind':'open','target_kind':'url','value':'example.org'}", last());
		stored(
			"{'id':'wf_1','name':'Un','origin':'local','steps':[{'kind':'open','target_kind':'app','value':'org.example'}]}"
		);
		opened();
		row(all, "1 · " + step("open"));
		choose(Shared.Workflows.EDIT);
		choose(Shared.Texts.ACTIONS_LINK);
		answer(null);
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_ADDRESS, toast());
		answer("ergopti.fr");
		is("{'kind':'open','target_kind':'url','value':'ergopti.fr'}", last());
		adds("run_action");
		choose(Gestes.name(k, "copy"));
		is("{'kind':'run_action','action':'copy'}", last());
		row(all, "2 · " + step("run_action"));
		choose(Shared.Workflows.EDIT);
		choose(Gestes.name(k, "paste"));
		is("{'kind':'run_action','action':'paste'}", last());
		// A text to write has a step of its own on every system.
		row(all, "2 · " + step("run_action"));
		choose(Shared.Workflows.EDIT);
		choose(Gestes.NAMES[java.util.Arrays.asList(Gestes.IDS).indexOf(Bottom.TEXT)]);
		answer("");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_TEXT, toast());
		answer("bonjour");
		is("{'kind':'type_text','text':'bonjour'}", last());
	}

	@Test
	public void theConditionsAndWhatTheyHold() throws Exception {
		workflow("[{'kind':'repeat','count':2,'steps':[{'kind':'type_text','text':'x'}]}]");
		opened();
		// Its number changes, what it holds stays.
		row(all, "1 · " + step("repeat"));
		choose(Shared.Workflows.EDIT);
		choose("5 fois");
		is("{'kind':'repeat','count':5,'steps':[{'kind':'type_text','text':'x'}]}", last());
		adds("if");
		choose(condition("app_front"));
		Assert.assertEquals("no application was seen yet", Shared.Workflows.APPS, toast());
		Assert.assertEquals(1, steps().length());
		Store.prefs(k).edit().putString(PerApp.SEEN, "org.mail\n").commit();
		adds("if");
		choose(condition("app_front"));
		choose(ClipApps.label(k, "org.mail"));
		is("{'kind':'if','condition':{'type':'app_front','app':'org.mail'},'then':[]}", last());
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.INSIDE);
		choose(step("type_text"));
		answer("a");
		for (int i = 0; i < 2; i++) {
			row(all, "2 · " + step("if"));
			choose(Shared.Workflows.OTHERWISE);
			choose(step("type_text"));
			answer("b" + i);
		}
		// Another condition keeps the steps of both sides.
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.EDIT);
		choose(condition("matches"));
		choose(Workflows.named(Shared.Workflows.SOURCES_ID, Shared.Workflows.SOURCES_NAME, "variable"));
		answer(" lu ");
		choose(op("empty"));
		JSONObject s = last();
		is("{'type':'matches','source':'variable','variable':'lu','op':'empty'}", s.getJSONObject("condition"));
		Assert.assertEquals("a", s.getJSONArray("then").getJSONObject(0).getString("text"));
		Assert.assertEquals("b1", s.getJSONArray("else").getJSONObject(1).getString("text"));
	}

	@Test
	public void theListGoesBackToTheMenu() throws Exception {
		workflow("[]");
		opened();
		a.onBackPressed();
		settle();
		Assert.assertNotNull("the list", says(all, Shared.Workflows.ADD));
		a.onBackPressed();
		settle();
		Assert.assertNull("the menu", says(all, Shared.Workflows.ADD));
	}

	/** Of two workflows, the one on the page goes. */
	@Test
	public void theSecondOneIsDeleted() throws Exception {
		open();
		stored(
			"{'id':'wf_1','name':'Un','origin':'local','steps':[]}",
			"{'id':'wf_2','name':'Deux','origin':'local','steps':[]}"
		);
		listed();
		row(all, "Deux");
		press(all, Shared.Texts.WORKFLOWS_DELETE);
		Assert.assertEquals(1, Workflows.all(k).length());
		Assert.assertEquals("wf_1", Workflows.all(k).getJSONObject(0).getString("id"));
	}

	/** A second touch on « Supprimer », before the page is drawn again, takes nothing more and ends. */
	@Test(timeout = 60000)
	public void deletedTwice() throws Exception {
		JSONArray from = new JSONArray("[{'id':'wf_1'},{'id':'wf_2'}]");
		JSONObject what = from.getJSONObject(0);
		for (int i = 0; i < 2; i++) {
			org.robolectric.util.ReflectionHelpers.callStaticMethod(
				WorkflowsPage.class,
				"remove",
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(JSONArray.class, from),
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(JSONObject.class, what)
			);
			Assert.assertEquals("[{\"id\":\"wf_2\"}]", from.toString());
		}
	}
}

package keyboard;

import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.text.InputType;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.ListView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowToast;

/** The workflows under the fingers: what each step does on the phone, what stops one, and the page that makes them. */
public class WorkflowsTest extends Fingers {

	private static final String STEP = "{'kind':'type_text','text':'%s'}";

	/** Workflows named « Un », « Deux »…, of the identities wf_1, wf_2…, each from its steps. */
	private void workflows(String... steps) throws Exception {
		String[] names = { "Un", "Deux", "Trois" };
		JSONArray all = new JSONArray();
		for (int i = 0; i < steps.length; i++) all.put(
			new JSONObject()
				.put("id", "wf_" + (i + 1))
				.put("name", names[i])
				.put("origin", "local")
				.put("steps", new JSONArray(steps[i]))
		);
		open("caps", "false", "correct", "off", "learn", "false", "layout", "azerty");
		if (steps.length > 0) Workflows.save(k, all);
	}

	private static String types(String text) {
		return String.format(STEP, text);
	}

	private void run(int n) {
		k.act(Needs.of(Needs.WORKFLOW, "wf_" + n));
	}

	private String said() {
		StringBuilder b = new StringBuilder();
		for (Tip t : v.tips) b.append(b.length() == 0 ? "" : " | ").append(t.label);
		return b.toString();
	}

	private ClipboardManager board() {
		return (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
	}

	// ----- What runs -----

	@Test
	public void itsStepsActOnTheField() throws Exception {
		workflows(
			"[" +
				types("a") +
				",{'kind':'send_keys','combo':'ctrl+shift+f5'}" +
				",{'kind':'clipboard_set','text':'copied'},{'kind':'clipboard_get','into':'c'}" +
				",{'kind':'repeat','count':2,'steps':[" +
				types("{{c}}") +
				"]}" +
				",{'kind':'run_action','action':'run_workflow','parameter':'wf_2'}]",
			"[" + types("!") + "]"
		);
		run(1);
		pass(SHORT);
		Assert.assertTrue(got.toString(), received().contains("+f5/ctrl/shift"));
		Assert.assertEquals("acopiedcopied!", text());
	}

	@Test
	public void aConditionChoosesItsSteps() throws Exception {
		String when = "[{'kind':'if','condition':%s,'then':[" + types("yes") + "],'else':[" + types("no") + "]}]";
		workflows(
			String.format(when, "{'type':'app_front','app':'org.example.notes'}"),
			String.format(when, "{'type':'matches','source':'clipboard','op':'contains','value':'x'}")
		);
		run(1);
		pass(SHORT);
		Assert.assertEquals("no", text());
		k.i.packageName = "org.example.notes";
		k.onStartInput(k.i, false);
		run(1);
		pass(SHORT);
		Assert.assertEquals("yes", text());
		board().setPrimaryClip(ClipData.newPlainText("", "abc"));
		run(2);
		pass(SHORT);
		Assert.assertEquals("no", text());
	}

	@Test
	public void aSiteOpensAndNoFile() throws Exception {
		workflows(
			"[{'kind':'open','target_kind':'url','value':'example.org'}]",
			"[{'kind':'open','target_kind':'url','value':'https://{{c}}'}]",
			"[{'kind':'open','target_kind':'url','value':'file:///sdcard/a'}]"
		);
		while (Shadows.shadowOf(k).getNextStartedActivity() != null);
		run(1);
		pass(SHORT);
		Intent i = Shadows.shadowOf(k).getNextStartedActivity();
		Assert.assertEquals("https://example.org", i.getDataString());
		run(3);
		pass(SHORT);
		Assert.assertNull(Shadows.shadowOf(k).getNextStartedActivity());
		Assert.assertTrue(said(), said().startsWith("« Trois » s’est arrêté à l’étape 1 : "));
	}

	/** A shortcut that the keyboards of the computers have and Android has not is no other key: it stops the workflow. */
	@Test
	public void everyShortcutIsItsOwnKey() throws Exception {
		workflows();
		JSONArray keys = Workflows.rules(k).getJSONObject("catalogue").getJSONObject("vocabulary").getJSONArray("keys");
		List<String> none = new ArrayList<>(),
			all = new ArrayList<>(Arrays.asList("a", "z", "0", "9", ".", ","));
		for (int i = 0; i < keys.length(); i++) all.add(keys.getJSONObject(i).getString("id"));
		Set<Integer> codes = new HashSet<>();
		for (String key : all) {
			int code = Workflows.code(key);
			if (code == KeyEvent.KEYCODE_UNKNOWN) none.add(key);
			else Assert.assertTrue(key, codes.add(code));
		}
		Assert.assertEquals("[f13, f14, f15, f16, f17, f18, f19, f20]", none.toString());
		String[][] named = {
			{ "backspace", "del" },
			{ "delete", "forward_del" },
			{ "up", "dpad_up" },
			{ "down", "dpad_down" },
			{ "left", "dpad_left" },
			{ "right", "dpad_right" },
			{ "home", "move_home" },
			{ "end", "move_end" },
			{ ".", "period" },
			{ ",", "comma" },
		};
		List<String> others = new ArrayList<>(all);
		others.removeAll(none);
		for (String[] n : named) {
			Assert.assertEquals(n[1], name(Workflows.code(n[0])));
			others.remove(n[0]);
		}
		for (String key : others) Assert.assertEquals(key, name(Workflows.code(key)));
		for (String key : new String[] { "é", "/", ":", "{", "-" })
			Assert.assertEquals(key, KeyEvent.KEYCODE_UNKNOWN, Workflows.code(key));
	}

	@Test
	public void aShortcutHoldsItsModifiers() throws Exception {
		workflows(
			"[{'kind':'send_keys','combo':'alt+super+a'},{'kind':'send_keys','combo':'primary+7'}]",
			"[{'kind':'send_keys','combo':'ctrl+f13'}," + types("b") + "]"
		);
		run(1);
		pass(SHORT);
		String all = received();
		Assert.assertTrue(all, all.contains("+a/alt/meta"));
		Assert.assertTrue(all, all.contains("+7/ctrl"));
		run(2);
		pass(SHORT);
		Assert.assertEquals("", received());
		Assert.assertEquals("", text());
		Assert.assertEquals("« Deux » s’est arrêté à l’étape 1 : l’étape a échoué", said().replaceAll("\\.$", ""));
	}

	/** What needs no field runs without one; what writes stops there. */
	@Test
	public void aClosedFieldTakesNoText() throws Exception {
		workflows(
			"[{'kind':'clipboard_get','into':'c'},{'kind':'clipboard_set','text':'<{{c}}>'},{'kind':'notify','text':'Fait'}]",
			"[" + types("a") + "]"
		);
		k.f = null;
		run(1);
		pass(SHORT);
		Assert.assertEquals("Fait", said());
		Assert.assertEquals("<>", board().getPrimaryClip().getItemAt(0).getText().toString());
		run(2);
		pass(SHORT);
		Assert.assertTrue(said(), said().startsWith("« Deux » s’est arrêté à l’étape 1"));
	}

	/** Each new one has an identity of its own, and the page of the gestures says how many there are. */
	@Test
	public void theyAreCounted() throws Exception {
		workflows();
		Assert.assertEquals("", Workflows.told(k));
		JSONArray all = new JSONArray();
		Assert.assertEquals("wf_1", Workflows.added(all, " Un ").getString("id"));
		Workflows.save(k, all);
		Assert.assertEquals(Shared.Workflows.ONE_MADE, Workflows.told(k));
		Assert.assertEquals("wf_2", Workflows.added(all, "Deux").getString("id"));
		all.remove(0);
		Assert.assertEquals("wf_1", Workflows.added(all, "Trois").getString("id"));
		Workflows.save(k, all);
		Assert.assertEquals(Shared.Workflows.MANY_MADE.replace("{n}", "2"), Workflows.told(k));
		Assert.assertEquals("Workflow : Trois", Workflows.name(k, "wf_1"));
		Assert.assertEquals("later", Workflows.named(new String[0], new String[0], "later"));
	}

	// ----- What stops it -----

	@Test
	public void theBarAndEscapeStopIt() throws Exception {
		workflows("[" + types("a") + ",{'kind':'wait','duration_ms':5000}," + types("b") + "]");
		run(1);
		pass(LONG);
		Assert.assertEquals("Arrêter « Un »", v.tips.get(0).label);
		shot(fr, "workflow_runs");
		run(1);
		Assert.assertTrue(said(), said().contains(Shared.Workflows.BUSY));
		v.tips.get(0).run();
		Assert.assertEquals("« Un » est arrêté.", said());
		pass(6000);
		Assert.assertEquals("a", text());
		run(1);
		pass(LONG);
		got.clear();
		tap("escape");
		Assert.assertEquals("", received());
		pass(6000);
		Assert.assertEquals("a", text());
		// Nothing runs any more: the key is the application's.
		tap("escape");
		Assert.assertEquals("+escape -escape", received());
		// A wait does end.
		run(1);
		pass(6000);
		Assert.assertEquals("ab", text());
	}

	@Test
	public void noneRunsInAPassword() throws Exception {
		workflows("[{'kind':'wait','duration_ms':1000}," + types("a") + "]");
		run(1);
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		pass(2000);
		Assert.assertEquals("", text());
		run(1);
		Assert.assertEquals(Shared.Workflows.SECRET, said());
		pass(2000);
		Assert.assertEquals("", text());
	}

	@Test
	public void whatAPhoneCannotDoIsRefusedBeforeItStarts() throws Exception {
		String click = "{'kind':'mouse_click','x':1,'y':1}";
		workflows(
			"[" + types("a") + ",{'kind':'repeat','count':2,'steps':[" + click + "]}]",
			"[" + types("b") + ",{'kind':'run_action','action':'run_workflow','parameter':'wf_1'}]"
		);
		run(1);
		pass(SHORT);
		Assert.assertEquals("", text());
		Assert.assertEquals("« Un » s’est arrêté à l’étape 2 › 1 : Un téléphone n’a pas de souris.", said());
		// Through another one it starts, and stops at that step without harm.
		run(2);
		pass(SHORT);
		Assert.assertEquals("ba", text());
		Assert.assertTrue(said(), said().startsWith("« Un » s’est arrêté à l’étape 2"));
		run(3);
		Assert.assertEquals(Shared.Texts.WORKFLOWS_GONE, said());
	}

	/** A setting that no rule accepts gives no workflow and no crash. */
	@Test
	public void aBrokenFileRunsNothing() throws Exception {
		workflows();
		Store.prefs(k).edit().putString(Workflows.KEY, "{'schema_version':1,'workflows':[{}]}").commit();
		run(1);
		Assert.assertEquals(Shared.Texts.WORKFLOWS_GONE, said());
		Reglages a = page();
		a.show(Reglages.WORKFLOWS);
		settle();
		View all = a.getWindow().getDecorView();
		Assert.assertNull(says(all, Shared.Workflows.ADD));
		press(all, Shared.Workflows.DELETE);
		Assert.assertNotNull(says(all, Shared.Workflows.ADD));
		Store.prefs(k).edit().putString(Workflows.KEY, "nonsense").commit();
		a.show(Reglages.WORKFLOWS);
		settle();
		Assert.assertNotNull(
			says(all, Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "not_object"))
		);
	}

	// ----- The settings -----

	@Test
	public void oneIsMadeFromShortLists() throws Exception {
		workflows();
		Reglages a = page();
		a.show(Reglages.WORKFLOWS);
		settle();
		View all = a.getWindow().getDecorView();
		Assert.assertNotNull(says(all, Shared.Workflows.ABOUT));
		press(all, Shared.Workflows.ADD);
		// A name the rules refuse leaves its window open, and says why.
		answer(" ");
		Assert.assertEquals(Shared.Texts.WORKFLOWS_NEEDS_NAME, ShadowToast.getTextOfLatestToast());
		Assert.assertEquals(0, Workflows.all(k).length());
		answer("Adresse");
		row(all, Shared.Texts.WORKFLOWS_NAME);
		answer("Signature");
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("repeat"));
		choose("3 fois");
		row(all, "1 · " + step("repeat"));
		choose(Shared.Workflows.INSIDE);
		choose(step("type_text"));
		answer("x");
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("wait"));
		choose("500 ms");
		row(all, "2 · " + step("wait"));
		choose(Shared.Workflows.UP);
		Assert.assertNotNull(says(all, "1 · " + step("wait")));
		Assert.assertNotNull(says(all, "2 › 1 · " + step("type_text")));
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("if"));
		choose(Shared.Workflows.CONDITIONS_NAME[1]);
		choose(Shared.Workflows.SOURCES_NAME[0]);
		choose(Shared.Workflows.OPS_NAME[0]);
		answer("abc");
		row(all, "3 · " + step("if"));
		choose(Shared.Workflows.OTHERWISE);
		choose(step("send_keys"));
		choose("Ctrl");
		choose("Entrée");
		Assert.assertNotNull(says(all, "Ctrl + Entrée"));
		shot(all, "workflow_page");
		JSONObject w = Workflows.all(k).getJSONObject(0);
		Assert.assertEquals("Signature", w.getString("name"));
		Assert.assertEquals(
			"wait repeat if",
			w.getJSONArray("steps").getJSONObject(0).getString("kind") +
				" " +
				w.getJSONArray("steps").getJSONObject(1).getString("kind") +
				" " +
				w.getJSONArray("steps").getJSONObject(2).getString("kind")
		);
		Assert.assertEquals(
			"ctrl+enter",
			w.getJSONArray("steps").getJSONObject(2).getJSONArray("else").getJSONObject(0).getString("combo")
		);
		// Back goes to the list, then it is one of the actions of a gesture.
		a.onBackPressed();
		settle();
		Assert.assertNotNull(says(all, "Signature"));
		a.show(Reglages.GESTURES);
		settle();
		row(all, Gestes.MOVE_NAMES[1]);
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		choose("Signature");
		Assert.assertEquals("workflow=wf_1", Store.prefs(k).getString(Gestes.key(Gestes.ALONE, Gestes.MOVES[1]), ""));
		Assert.assertNotNull(says(all, "Workflow : Signature"));
		a.show(Reglages.WORKFLOWS);
		settle();
		row(all, "Signature");
		row(all, "1 · " + step("wait"));
		choose(Shared.Workflows.REMOVE_STEP);
		Assert.assertEquals(2, Workflows.all(k).getJSONObject(0).getJSONArray("steps").length());
		press(all, Shared.Texts.WORKFLOWS_DELETE);
		Assert.assertEquals(0, Workflows.all(k).length());
	}

	/** What the rules refuse is told, and nothing is kept of it. */
	@Test
	public void aWrongAnswerChangesNothing() throws Exception {
		workflows("[]");
		Reglages a = page();
		a.show(Reglages.WORKFLOWS);
		settle();
		View all = a.getWindow().getDecorView();
		row(all, "Un");
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step("clipboard_get"));
		answer("pas un nom !");
		Assert.assertEquals("nom invalide (lettres, chiffres et _ uniquement)", ShadowToast.getTextOfLatestToast());
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		Assert.assertTrue(d.isShowing());
		d.dismiss();
		settle();
		Assert.assertEquals(0, Workflows.all(k).getJSONObject(0).getJSONArray("steps").length());
		Assert.assertNotNull(says(all, Shared.Workflows.NONE));
	}

	private static String step(String kind) {
		return Workflows.named(Shared.Workflows.KINDS_ID, Shared.Workflows.KINDS_NAME, kind);
	}

	// ----- Every key, every question -----

	private static String keys(String combo) {
		return "{'kind':'send_keys','combo':'" + combo + "'}";
	}

	/** Each key a combination may name is the one the application gets; one without a key of its own stops the workflow. */
	@Test
	public void everyKeyOfACombination() throws Exception {
		String[][] all = {
			{ "ctrl+a", "a/ctrl" },
			{ "ctrl+z", "z/ctrl" },
			{ "ctrl+0", "0/ctrl" },
			{ "ctrl+9", "9/ctrl" },
			{ "ctrl+.", "period/ctrl" },
			{ "ctrl+,", "comma/ctrl" },
			{ "ctrl+tab", "tab/ctrl" },
			{ "alt+enter", "enter/alt" },
			{ "super+escape", "escape/meta" },
			{ "ctrl+backspace", "del/ctrl" },
			{ "ctrl+delete", "forward_del/ctrl" },
			{ "ctrl+insert", "insert/ctrl" },
			{ "ctrl+space", "space/ctrl" },
			{ "ctrl+up", "dpad_up/ctrl" },
			{ "ctrl+down", "dpad_down/ctrl" },
			{ "ctrl+left", "dpad_left/ctrl" },
			{ "ctrl+right", "dpad_right/ctrl" },
			{ "ctrl+home", "move_home/ctrl" },
			{ "ctrl+end", "move_end/ctrl" },
			{ "ctrl+page_up", "page_up/ctrl" },
			{ "ctrl+page_down", "page_down/ctrl" },
			{ "ctrl+f1", "f1/ctrl" },
			{ "ctrl+f12", "f12/ctrl" },
		};
		for (String[] a : all) {
			workflows("[" + keys(a[0]) + "]");
			run(1);
			pass(SHORT);
			Assert.assertEquals("+" + a[1] + " -" + a[1], received());
		}
		for (String none : new String[] { "ctrl+f13", "ctrl+é", "ctrl+{", "ctrl+:" }) {
			workflows("[" + keys(none) + "]");
			run(1);
			pass(SHORT);
			Assert.assertEquals(none, "", received());
			Assert.assertTrue(none + " " + said(), said().startsWith("« Un » s’est arrêté à l’étape 1 : "));
		}
	}

	@Test
	public void aStepSpeaksInTheBar() throws Exception {
		workflows("[{'kind':'notify','text':'Prêt'}]");
		run(1);
		pass(SHORT);
		Assert.assertTrue(said(), said().contains("Prêt"));
	}

	/** Nothing copied is an empty text, not a stop. */
	@Test
	public void anEmptyClipboardIsAnEmptyText() throws Exception {
		workflows("[{'kind':'clipboard_get','into':'c'}," + types("<{{c}}>") + "]");
		board().clearPrimaryClip();
		run(1);
		pass(SHORT);
		Assert.assertEquals("<>", text());
	}

	/** The field closed while it waited: what writes stops it, and nothing goes to another one. */
	@Test
	public void withoutAFieldNothingIsWritten() throws Exception {
		workflows("[{'kind':'wait','duration_ms':1000}," + types("a") + "]");
		run(1);
		Fake was = k.f;
		k.f = null;
		pass(2000);
		k.f = was;
		Assert.assertEquals("", text());
	}

	/** How many there are, as the settings say it. */
	@Test
	public void howManyThereAre() throws Exception {
		workflows();
		Assert.assertEquals("", Workflows.told(k));
		workflows("[]");
		Assert.assertEquals(Shared.Workflows.ONE_MADE, Workflows.told(k));
		workflows("[]", "[]");
		Assert.assertEquals(Shared.Workflows.MANY_MADE.replace("{n}", "2"), Workflows.told(k));
	}

	/** One the first version of the phone made says nothing of where it comes from: it was made here. */
	@Test
	public void theFirstVersionIsRead() throws Exception {
		workflows("[" + types("a") + "]");
		android.content.SharedPreferences p = Store.prefs(k);
		p.edit().putString(Workflows.KEY, p.getString(Workflows.KEY, "").replace("\"origin\":\"local\",", "")).commit();
		Assert.assertFalse(p.getString(Workflows.KEY, "").contains("origin"));
		run(1);
		pass(SHORT);
		Assert.assertEquals("a", text());
	}

	/** The page of the workflows, on the one named « Un ». */
	private View opened() throws Exception {
		Reglages a = page();
		a.show(Reglages.WORKFLOWS);
		settle();
		View all = a.getWindow().getDecorView();
		row(all, "Un");
		return all;
	}

	private JSONObject kept(int i) throws Exception {
		return Workflows.all(k).getJSONObject(0).getJSONArray("steps").getJSONObject(i);
	}

	private void add(View all, String kind) {
		press(all, Shared.Texts.WORKFLOWS_ADD_STEP);
		choose(step(kind));
	}

	private static String condition(String id) {
		return Workflows.named(Shared.Workflows.CONDITIONS_ID, Shared.Workflows.CONDITIONS_NAME, id);
	}

	private static String source(String id) {
		return Workflows.named(Shared.Workflows.SOURCES_ID, Shared.Workflows.SOURCES_NAME, id);
	}

	private static String op(String id) {
		return Workflows.named(Shared.Workflows.OPS_ID, Shared.Workflows.OPS_NAME, id);
	}

	/** A variable is made by two questions, then a condition reads it; each line says what it holds. */
	@Test
	public void aVariableAndItsCondition() throws Exception {
		workflows("[]");
		View all = opened();
		add(all, "set_variable");
		answer(" ville ");
		answer("Lyon");
		Assert.assertEquals("ville", kept(0).getString("name"));
		Assert.assertNotNull(says(all, "ville : Lyon"));
		add(all, "if");
		choose(condition("matches"));
		choose(source("variable"));
		answer("ville");
		choose(op("empty"));
		JSONObject c = kept(1).getJSONObject("condition");
		Assert.assertEquals("ville", c.getString("variable"));
		Assert.assertFalse(c.has("value"));
		Assert.assertNotNull(says(all, "ville · " + op("empty") + " "));
		add(all, "clipboard_get");
		answer("copie");
		Assert.assertNotNull(says(all, "copie"));
		// The last one goes up, then down again.
		row(all, "3 · " + step("clipboard_get"));
		choose(Shared.Workflows.UP);
		Assert.assertEquals("clipboard_get", kept(1).getString("kind"));
		row(all, "2 · " + step("clipboard_get"));
		choose(Shared.Workflows.DOWN);
		Assert.assertEquals("clipboard_get", kept(2).getString("kind"));
		// What an « if » does goes inside it.
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.INSIDE);
		choose(step("type_text"));
		answer("vide");
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.OTHERWISE);
		choose(step("type_text"));
		answer("plein");
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.OTHERWISE);
		choose(step("type_text"));
		answer("!");
		Assert.assertEquals(1, kept(1).getJSONArray("then").length());
		Assert.assertEquals(2, kept(1).getJSONArray("else").length());
		// Its condition changes, and what was inside stays.
		row(all, "2 · " + step("if"));
		choose(Shared.Workflows.EDIT);
		choose(condition("matches"));
		choose(source("clipboard"));
		choose(op("contains"));
		answer("x");
		Assert.assertEquals(1, kept(1).getJSONArray("then").length());
		Assert.assertEquals("x", kept(1).getJSONObject("condition").getString("value"));
	}

	/** An application is chosen among those where the keyboard served; before the first one, the page says so. */
	@Test
	public void theApplicationInFront() throws Exception {
		workflows("[]");
		Store.prefs(k).edit().remove(PerApp.SEEN).commit();
		View all = opened();
		add(all, "if");
		choose(condition("app_front"));
		Assert.assertEquals(Shared.Workflows.APPS, ShadowToast.getTextOfLatestToast());
		Assert.assertEquals(0, Workflows.all(k).getJSONObject(0).getJSONArray("steps").length());
		Store.prefs(k).edit().putString(PerApp.SEEN, "org.example.notes").commit();
		add(all, "if");
		choose(condition("app_front"));
		choose(ClipApps.label(k, "org.example.notes"));
		Assert.assertEquals("org.example.notes", kept(0).getJSONObject("condition").getString("app"));
		Assert.assertNotNull(says(all, condition("app_front") + " : " + ClipApps.label(k, "org.example.notes")));
	}

	/** Steps a computer wrote are shown with why they do not run here, or as they are, and are moved like any other. */
	@Test
	public void whatAComputerWroteIsShown() throws Exception {
		workflows(
			"[{'kind':'mouse_click','x':1,'y':1},{'kind':'send_keys','combo':'ctrl+f5'}" +
				",{'kind':'run_action','action':'copy'},{'kind':'open','target_kind':'url','value':'example.org'}" +
				",{'kind':'repeat','count':2,'steps':[]}]"
		);
		View all = opened();
		Assert.assertNotNull(says(all, Workflows.named(Shared.Workflows.WHY_ID, Shared.Workflows.WHY_NAME, "pointer")));
		Assert.assertNotNull(says(all, "Ctrl + f5"));
		row(all, "1 · " + Workflows.named(Shared.Workflows.ALL_ID, Shared.Workflows.ALL_NAME, "mouse_click"));
		List<String> lines = new ArrayList<>();
		ListView l = ShadowAlertDialog.getLatestAlertDialog().getListView();
		for (int i = 0; i < l.getAdapter().getCount(); i++) lines.add(l.getAdapter().getItem(i).toString());
		Assert.assertEquals("[" + Shared.Workflows.DOWN + ", " + Shared.Workflows.REMOVE_STEP + "]", lines.toString());
		choose(Shared.Workflows.REMOVE_STEP);
		// One that is there is filled with what it holds.
		row(all, "3 · " + step("open"));
		choose(Shared.Workflows.EDIT);
		choose(Shared.Texts.ACTIONS_LINK);
		Assert.assertEquals(
			"example.org",
			field(ShadowAlertDialog.getLatestAlertDialog().getWindow().getDecorView()).getText().toString()
		);
		answer("ergopti.fr");
		Assert.assertEquals("ergopti.fr", kept(2).getString("value"));
		row(all, "4 · " + step("repeat"));
		choose(Shared.Workflows.EDIT);
		choose("3 fois");
		Assert.assertEquals(3, kept(3).getInt("count"));
		row(all, "4 · " + step("repeat"));
		choose(Shared.Workflows.INSIDE);
		choose(step("wait"));
		choose(Shared.Workflows.OTHER);
		answer(String.valueOf(Shared.Workflows.WAIT_MAX_MS + 1));
		Assert.assertEquals(
			Shared.Workflows.RANGE.replace("{most}", String.valueOf(Shared.Workflows.WAIT_MAX_MS)),
			ShadowToast.getTextOfLatestToast()
		);
		answer("1234");
		Assert.assertEquals(1234, kept(3).getJSONArray("steps").getJSONObject(0).getInt("duration_ms"));
	}

	/** A workflow cannot be chosen from a file nobody can read: its page says why, and nothing is written over it. */
	@Test
	public void aGestureOfABrokenFileOpensItsPage() throws Exception {
		workflows();
		Reglages a = page();
		Store.prefs(k).edit().putString(Workflows.KEY, "nonsense").commit();
		a.show(Reglages.GESTURES);
		settle();
		View all = a.getWindow().getDecorView();
		row(all, Gestes.MOVE_NAMES[1]);
		choose(Shared.Texts.ACTIONS_WORKFLOW);
		Assert.assertNotNull(
			says(all, Workflows.named(Shared.Workflows.REFUSALS_ID, Shared.Workflows.REFUSALS_NAME, "not_object"))
		);
		Assert.assertEquals("nonsense", Store.prefs(k).getString(Workflows.KEY, ""));
	}

	/** What a step becomes for each kind of action, and what it says it runs. */
	@Test
	public void aStepTakesTheKindOfItsAction() throws Exception {
		String[][] kinds = {
			{ Needs.of(Needs.APP, "org.example"), Needs.APP, "org.example" },
			{ Needs.of(Needs.LINK, "https://example.org"), "url", "https://example.org" },
		};
		for (String[] c : kinds) {
			JSONObject step = new JSONObject().put("old", 1);
			Workflows.becomes(step, c[0]);
			Assert.assertFalse(step.has("old"));
			Assert.assertEquals(c[1], step.getString(ergopti.workflows.Fields.TARGET));
			Assert.assertEquals(c[2], step.getString(ergopti.workflows.Fields.VALUE));
			Assert.assertEquals(c[0], Workflows.opened(step));
		}
		for (String action : new String[] { Gestes.IDS[1], Needs.of(Needs.WORKFLOW, "one") }) {
			JSONObject step = new JSONObject();
			Workflows.becomes(step, action);
			Assert.assertEquals(action, Workflows.action(step));
			Assert.assertEquals(action.contains("one"), Workflows.is(action));
		}
		Assert.assertFalse("none was chosen", Workflows.is(Needs.WORKFLOW));
	}

	/** A stored list is read up to the most workflows a phone keeps. */
	@Test
	public void howManyAreRead() throws Exception {
		org.json.JSONArray all = new org.json.JSONArray();
		for (int i = 0; i < Shared.Workflows.WORKFLOWS_MAX; i++) all.put(i);
		JSONObject file = new JSONObject().put(ergopti.workflows.Fields.WORKFLOWS, all);
		Assert.assertTrue(Workflows.reads(""));
		Assert.assertTrue(Workflows.reads(file.toString()));
		all.put(0);
		Assert.assertFalse(Workflows.reads(file.toString()));
		Assert.assertFalse(Workflows.reads("{"));
	}
}

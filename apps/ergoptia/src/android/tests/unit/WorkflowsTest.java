package keyboard;

import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.DialogInterface;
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

	private void choose(String line) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		Assert.assertTrue(line, d.isShowing());
		ListView l = d.getListView();
		List<String> all = new ArrayList<>();
		for (int i = 0; i < l.getAdapter().getCount(); i++) {
			all.add(l.getAdapter().getItem(i).toString());
			if (!line.equals(l.getAdapter().getItem(i))) continue;
			l.performItemClick(l.getAdapter().getView(i, null, l), i, i);
			settle();
			return;
		}
		Assert.fail("no line " + line + " in " + all);
	}

	private static EditText field(View v) {
		if (v instanceof EditText) return (EditText) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			EditText t = field(((ViewGroup) v).getChildAt(i));
			if (t != null) return t;
		}
		return null;
	}

	private void answer(String text) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		field(d.getWindow().getDecorView()).setText(text);
		d.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle();
	}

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
}

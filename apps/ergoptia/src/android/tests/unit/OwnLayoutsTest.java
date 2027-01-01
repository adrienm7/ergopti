package keyboard;

import android.app.AlertDialog;
import android.app.Application;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.widget.EditText;
import android.widget.ListView;
import android.widget.TextView;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Iterator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowActivity;
import org.robolectric.shadows.ShadowDialog;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowToast;

/** The layouts of the user: brought or made in the page of the Lab, kept, managed, tried and taken away. */
public class OwnLayoutsTest extends Bench {

	private static Application app() {
		return RuntimeEnvironment.getApplication();
	}

	private static SharedPreferences p() {
		return Store.prefs(app());
	}

	@After
	public void ended() {
		Trial.end();
	}

	private static JSONObject layout(String name, String first) throws Exception {
		return new JSONObject(FilesTest.layout(name, first));
	}

	private static String keep(String name, String first) throws Exception {
		return OwnLayouts.keep(app(), layout(name, first), new JSONObject(), null);
	}

	// ----- The files -----

	@Test
	public void keptThenReplaced() throws Exception {
		String id = OwnLayouts.keep(app(), layout(" Une ", "é"), new JSONObject().put("KeyA", "à â"), null);
		Assert.assertEquals("own-une", id);
		Assert.assertEquals("Une", Store.name(app(), id));
		Assert.assertEquals("é", Store.layout(app(), id).at("KeyA", 0));
		Assert.assertEquals("à â", OwnLayouts.held(app(), id).getString("KeyA"));
		// A key changed in the settings meanwhile is in what the page gives back.
		p()
			.edit()
			.putString("own_" + id, "{\"KeyA\":[\"x\",null,null,null]}")
			.commit();
		Assert.assertEquals(id, OwnLayouts.keep(app(), layout("Deux", "è"), new JSONObject(), id));
		Assert.assertEquals("è", Store.layout(app(), id).at("KeyA", 0));
		Assert.assertEquals("Deux", Store.name(app(), id));
		Assert.assertFalse(p().contains("own_" + id));
		Assert.assertFalse(p().contains(Held.KEYS + id));
	}

	private static void refused(JSONObject layout, JSONObject held, String id, String why) throws Exception {
		try {
			OwnLayouts.keep(app(), layout, held, id);
			Assert.fail(why);
		} catch (IOException e) {
			Assert.assertEquals(why, e.getMessage());
		} catch (JSONException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains(why));
		}
	}

	/** What the page gives is read again before it is kept: nothing broken gets a file. */
	@Test
	public void refusedInWords() throws Exception {
		JSONObject none = new JSONObject(),
			few = layout("Peu", "é"),
			good = layout("Une", "é");
		for (int i = 0; i < 10; i++) few.getJSONObject("rows").remove("Key" + (char) ('A' + i));
		refused(few, none, null, Shared.Texts.OWN_LAYOUTS_FEW.replace("{least}", "20"));
		refused(layout("  ", "é"), none, null, "name");
		refused(new JSONObject(), none, null, "name");
		refused(good, none, "own-gone", Shared.Texts.OWN_LAYOUTS_GONE);
		refused(good, none, "bepo", Shared.Texts.OWN_LAYOUTS_GONE);
		Assert.assertEquals(0, OwnLayouts.folder(app()).list().length);
		Assert.assertTrue(OwnLayouts.names(app()).isEmpty());
	}

	@Test
	public void copiedWithItsChanges() throws Exception {
		p()
			.edit()
			.putString("own_bepo", "{\"KeyA\":[\"ß\",null,null,null]}")
			.putString(Held.KEYS + "bepo", "{\"KeyA\":\"à\"}")
			.commit();
		String first = OwnLayouts.copy(app(), "bepo"),
			second = OwnLayouts.copy(app(), "bepo");
		Layout source = Store.layout(app(), "bepo"),
			copy = Store.layout(app(), first);
		Assert.assertEquals(source.name + " (copie)", copy.name);
		Assert.assertEquals(source.name + " (copie 2)", Store.name(app(), second));
		Assert.assertEquals("ß", copy.at("KeyA", 0));
		Assert.assertEquals("à", OwnLayouts.held(app(), first).getString("KeyA"));
		Assert.assertEquals(source.lang, copy.lang);
		Assert.assertEquals(source.dead, copy.dead);
		Assert.assertEquals(source.rows.keySet(), copy.rows.keySet());
		OwnLayouts.rename(app(), first, " À moi ");
		Assert.assertEquals("À moi", Store.name(app(), first));
		Assert.assertTrue(OwnLayouts.taken(app(), "à moi", second));
		Assert.assertFalse(OwnLayouts.taken(app(), "À moi", first));
		Assert.assertFalse(OwnLayouts.taken(app(), "Autre", null));
	}

	/** Nothing names a layout that is gone: not the choice, not a keyboard, not an application. */
	@Test
	public void takenAwayEverywhere() throws Exception {
		String id = keep("Une", "é");
		Store.choose(app(), id);
		OwnKeyboards all = InUse.all(app());
		all.change(new OwnKeyboards.One("k1", id, Arrays.asList("fr"), null));
		all.add("qwerty", Arrays.asList("en"));
		all.add(id, Arrays.asList("de"));
		InUse.write(app(), all, "k1");
		String mail = PerApp.key("org.mail", PerApp.LAYOUT),
			other = PerApp.key("org.other", PerApp.LAYOUT);
		p()
			.edit()
			.putString(mail, id)
			.putString(other, "qwerty")
			.putString("own_" + id, "{}")
			.commit();
		OwnLayouts.remove(app(), id);
		Assert.assertFalse(OwnLayouts.file(app(), id).exists());
		Assert.assertEquals(Shared.Defaults.LAYOUT, p().getString("layout", ""));
		for (OwnKeyboards.One k : InUse.all(app()).all) Assert.assertNotEquals(id, k.layout);
		Assert.assertEquals(3, InUse.all(app()).all.size());
		Assert.assertFalse(p().contains(mail));
		Assert.assertEquals("qwerty", p().getString(other, ""));
		Assert.assertFalse(p().contains("own_" + id));
		Assert.assertFalse(Store.recent(app()).contains(id));
		start(1080);
		Assert.assertEquals(Shared.Defaults.LAYOUT, ((Layout) g("layout")).id);
	}

	/** Each layout the page of the Lab gives is written, read and typed as it says. */
	@Test
	public void whatThePageGives() throws Exception {
		String file = System.getProperty("ergopti.touch") + "/layout_page_vectors.json";
		JSONObject adds = new JSONObject(new String(Files.readAllBytes(Paths.get(file)), "UTF-8")).getJSONObject("adds");
		Assert.assertTrue(adds.length() > 0);
		for (Iterator<String> i = adds.keys(); i.hasNext(); ) {
			String sample = i.next();
			JSONObject given = adds.getJSONObject(sample).getJSONObject("layout"),
				held = adds.getJSONObject(sample).getJSONObject("held"),
				rows = given.getJSONObject("rows"),
				dead = given.getJSONObject("dead");
			if (rows.length() < Shared.AppPages.LEAST_KEYS) {
				// A part of a layout, made to be laid over another: the page says it too, and offers no « Ajouter ».
				refused(given, new JSONObject(), null, Shared.Texts.OWN_LAYOUTS_FEW.replace("{least}", "20"));
				continue;
			}
			String id = OwnLayouts.keep(app(), new JSONObject(given.toString()), held, null);
			Assert.assertEquals(sample, held.toString(), OwnLayouts.held(app(), id).toString());
			Layout l = Store.layout(app(), id);
			Assert.assertEquals(sample, given.getString("name"), l.name);
			Assert.assertEquals(sample, given.getString("language"), l.lang);
			Assert.assertEquals(sample, rows.length(), l.rows.size());
			for (Iterator<String> r = rows.keys(); r.hasNext(); ) {
				String code = r.next();
				JSONArray cells = rows.getJSONArray(code);
				for (int j = 0; j < cells.length(); j++) Assert.assertEquals(
					sample + " " + code + " " + j,
					cells.isNull(j) ? null : cells.getString(j),
					l.rows.get(code)[j]
				);
			}
			for (Iterator<String> d = dead.keys(); d.hasNext(); ) {
				String state = d.next();
				JSONObject made = dead.getJSONObject(state);
				for (Iterator<String> t = made.keys(); t.hasNext(); ) {
					String typed = t.next();
					Assert.assertEquals(sample + " " + state, made.getString(typed), l.dead.get(state).get(typed));
				}
			}
			JSONObject again = Layout.parse(id, l.json().toString()).json();
			Assert.assertEquals(sample, l.json().toString(), again.toString());
		}
	}

	// ----- The page -----

	private final List<String> said = new ArrayList<String>();

	private LayoutPage open(Intent i, Bundle b) {
		LayoutPage a = Robolectric.buildActivity(LayoutPage.class, i).create(b).start().resume().get();
		a.web.getWebViewClient().onPageFinished(a.web, "");
		Shadows.shadowOf(a.web).getCreatedPorts().get(0)[1].setWebMessageCallback(
			new WebMessagePort.WebMessageCallback() {
				@Override
				public void onMessage(WebMessagePort p, WebMessage m) {
					said.add(m.getData());
				}
			}
		);
		said.clear();
		return a;
	}

	private JSONObject last() throws Exception {
		ShadowLooper.idleMainLooper();
		Assert.assertFalse("nothing was said", said.isEmpty());
		return AppPage.message(said.get(said.size() - 1));
	}

	private JSONObject opened(LayoutPage a) throws Exception {
		a.hear(AppPage.say("ready", new JSONObject()));
		return last();
	}

	@Test
	public void itOpensToBringOne() throws Exception {
		keep("Une", "é");
		JSONObject o = opened(open(LayoutPage.brings(app()), null));
		Assert.assertEquals("import", o.getString("view"));
		Assert.assertEquals("fr", o.getString("language"));
		Assert.assertEquals(Shared.AppPages.LEAST_KEYS, o.getInt("least"));
		Assert.assertEquals("own-une", o.getJSONObject("names").getString("Une"));
		Assert.assertTrue(o.getJSONArray("languages").toString().contains("[\"fr\",\"Français\"]"));
		Assert.assertEquals("a text", opened(open(LayoutPage.brings(app(), "a text"), null)).getString("text"));
	}

	@Test
	public void itOpensToChangeOne() throws Exception {
		JSONObject o = opened(open(LayoutPage.changes(app(), "bepo", false), null));
		Assert.assertEquals("edit", o.getString("view"));
		Assert.assertTrue("a layout of the list is changed in a copy", o.isNull("id"));
		Layout bepo = Store.layout(app(), "bepo");
		Assert.assertEquals(
			"under the name of the one it makes",
			bepo
				.json()
				.put("name", bepo.name + " (personnalisée)")
				.toString(),
			o.getJSONObject("layout").toString()
		);
		String id = keep("Une", "é");
		o = opened(open(LayoutPage.changes(app(), id, true), null));
		Assert.assertEquals(id, o.getString("id"));
		Assert.assertTrue(o.getBoolean("export"));
	}

	/** What the page asks goes to the process of the keyboard; Robolectric gives it to the receiver as Android does. */
	private void asks(LayoutPage a, String what, JSONObject data) throws Exception {
		a.hear(AppPage.say(what, data));
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void addedFromThePage() throws Exception {
		LayoutPage a = open(LayoutPage.brings(app()), null);
		opened(a);
		JSONObject data = new JSONObject()
			.put("layout", layout("Une", "é"))
			.put("held", new JSONObject().put("KeyA", "à"))
			.put("id", JSONObject.NULL)
			.put("use", false);
		asks(a, "add", data);
		Assert.assertEquals("« Une » est dans les dispositions", String.valueOf(ShadowToast.getTextOfLatestToast()));
		Assert.assertTrue(a.isFinishing());
		Assert.assertNotEquals("own-une", p().getString("layout", ""));
		LayoutPage b = open(LayoutPage.changes(app(), "own-une", false), null);
		opened(b);
		asks(b, "add", data.put("id", "own-une").put("use", true).put("layout", layout("Une", "è")));
		Assert.assertEquals("own-une", p().getString("layout", ""));
		Assert.assertEquals("è", Store.layout(app(), "own-une").at("KeyA", 0));
		Assert.assertEquals("« Une » est utilisée", String.valueOf(ShadowToast.getTextOfLatestToast()));
		// Refused, the page stays and says it.
		LayoutPage c = open(LayoutPage.brings(app()), null);
		opened(c);
		asks(c, "add", data.put("id", "own-gone"));
		Assert.assertEquals("refused", last().getString("do"));
		Assert.assertTrue(last().getString("why").contains(Shared.Texts.OWN_LAYOUTS_GONE));
		Assert.assertFalse(c.isFinishing());
		int before = said.size();
		asks(c, "unknown", new JSONObject());
		Assert.assertEquals(before, said.size());
		for (String f : app().getCacheDir().list()) Assert.assertFalse(f, f.startsWith("asked-"));
	}

	/** Tried, a layout writes in this application alone, and nothing of it stays. */
	@Test
	public void triedBeforeItIsKept() throws Exception {
		LayoutPage a = open(LayoutPage.brings(app()), null);
		opened(a);
		JSONObject data = new JSONObject()
			.put("layout", layout("Essai", "ß"))
			.put("held", new JSONObject().put("KeyA", "à"));
		asks(a, "try", data);
		Assert.assertEquals("trying", last().getString("do"));
		Assert.assertFalse("another keyboard is in use", last().getBoolean("ours"));
		android.provider.Settings.Secure.putString(
			app().getContentResolver(),
			android.provider.Settings.Secure.DEFAULT_INPUT_METHOD,
			app().getPackageName() + "/.Clavier"
		);
		asks(a, "try", data);
		Assert.assertTrue(last().getBoolean("ours"));
		String tried = Trial.of(app(), app().getPackageName());
		Assert.assertEquals("ß", Store.layout(app(), tried).at("KeyA", 0));
		Assert.assertEquals("{\"KeyA\":\"à\"}", Trial.held(tried));
		Assert.assertNull(Trial.of(app(), "org.mail"));
		Assert.assertEquals(0, OwnLayouts.folder(app()).list().length);
		start(1080);
		k.i.packageName = app().getPackageName();
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(tried, ((Layout) g("layout")).id);
		k.i.packageName = "org.mail";
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(Shared.Defaults.LAYOUT, ((Layout) g("layout")).id);
		asks(a, "tried", new JSONObject());
		Assert.assertNull(Trial.of(app(), app().getPackageName()));
	}

	/** Only this application may ask: the receiver is closed to the others, and says why it refuses. */
	@Test
	public void askedByNoOther() throws Exception {
		android.content.pm.ActivityInfo asked = app()
			.getPackageManager()
			.getReceiverInfo(new android.content.ComponentName(app(), Asked.class), 0);
		Assert.assertFalse(asked.exported);
		for (String data : new String[] { "{", "{}", "{\"layout\":{},\"held\":{}}" }) {
			final int[] code = { 7 };
			app().sendOrderedBroadcast(
				Asked.of(app(), Asked.ADD, data),
				null,
				new BroadcastReceiver() {
					@Override
					public void onReceive(Context c, Intent i) {
						code[0] = getResultCode();
					}
				},
				null,
				7,
				null,
				null
			);
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(data, android.app.Activity.RESULT_CANCELED, code[0]);
		}
		Assert.assertEquals(0, OwnLayouts.folder(app()).list().length);
	}

	// ----- From another application -----

	private Intent received(Intent i) {
		Received a = Robolectric.buildActivity(Received.class, i).create().get();
		Assert.assertTrue(a.isFinishing());
		return Shadows.shadowOf(a).getNextStartedActivity();
	}

	@Test
	public void openedFromAnotherApplication() throws Exception {
		Uri u = Uri.parse("content://files/My%20layout.klc");
		for (Intent i : new Intent[] {
			new Intent(Intent.ACTION_VIEW).setData(u),
			new Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, u),
		}) {
			Shadows.shadowOf(app().getContentResolver()).registerInputStream(
				u,
				new ByteArrayInputStream("é".getBytes("UTF-8"))
			);
			LayoutPage a = open(received(i), null);
			JSONObject file = opened(a).getJSONObject("file");
			Assert.assertEquals("My layout.klc", file.getString("name"));
			Assert.assertEquals("w6k=", file.getString("base64"));
			a.finish();
			a.onDestroy();
			for (String f : app().getCacheDir().list()) Assert.assertFalse(f, f.startsWith("given-layout-"));
		}
		Intent text = received(new Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, "https://x"));
		Assert.assertEquals("https://x", opened(open(text, null)).getString("text"));
		Assert.assertFalse(opened(open(received(new Intent(Intent.ACTION_SEND)), null)).has("text"));
	}

	/** A path of this application would be read with its own rights: its settings would leave with the layout. */
	@Test
	public void nothingOfOursIsRead() {
		for (String u : new String[] {
			"file://" + app().getFilesDir() + "/x",
			"content://" + Partage.authority(app()) + "/x",
		}) {
			ShadowToast.reset();
			Assert.assertNull(received(new Intent(Intent.ACTION_VIEW).setData(Uri.parse(u))));
			Assert.assertNotNull(u, ShadowToast.getTextOfLatestToast());
		}
	}

	// ----- The settings -----

	/** The last line that says this: the name of the layout in use stands above the list too. */
	private static View found(View v, String line) {
		if (v instanceof TextView && line.contentEquals(((TextView) v).getText())) return v;
		if (v instanceof ViewGroup) for (int i = ((ViewGroup) v).getChildCount() - 1; i >= 0; i--) {
			View f = found(((ViewGroup) v).getChildAt(i), line);
			if (f != null) return f;
		}
		return null;
	}

	private static void touch(Reglages a, String line) {
		View v = found(a.getWindow().getDecorView(), line);
		Assert.assertNotNull(line, v);
		while (!v.hasOnClickListeners()) v = (View) v.getParent();
		v.performClick();
		ShadowLooper.idleMainLooper();
	}

	private static void choose(String line) {
		ListView l = ((AlertDialog) ShadowDialog.getLatestDialog()).getListView();
		for (int i = 0; i < l.getAdapter().getCount(); i++) if (l.getAdapter().getItem(i).equals(line)) {
			l.performItemClick(l, i, i);
			ShadowLooper.idleMainLooper();
			return;
		}
		throw new AssertionError("no line " + line);
	}

	private static void agree() {
		((AlertDialog) ShadowDialog.getLatestDialog()).getButton(-1).performClick();
		ShadowLooper.idleMainLooper();
	}

	private static EditText field(View v) {
		if (v instanceof EditText) return (EditText) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			EditText f = field(((ViewGroup) v).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	private static String asked(Reglages a) throws Exception {
		ShadowActivity.IntentForResult i = Shadows.shadowOf(a).getNextStartedActivityForResult();
		Assert.assertEquals(LayoutRows.PAGE, i.requestCode);
		JSONObject o = new JSONObject(i.intent.getStringExtra("opens"));
		return o.getString("view") + " " + o.optString("id") + " " + o.optBoolean("export");
	}

	@Test
	public void theSettingsManageThem() throws Exception {
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		Assert.assertNull(found(a.getWindow().getDecorView(), Shared.Texts.OWN_LAYOUTS_MINE));
		touch(a, Shared.Texts.OWN_LAYOUTS_BRING);
		Assert.assertEquals("import  false", asked(a));
		touch(a, Shared.Texts.OWN_LAYOUTS_CHANGE);
		Assert.assertEquals("edit null false", asked(a));
		touch(a, Shared.Texts.OWN_LAYOUTS_COPY_NOW);
		Assert.assertEquals("[Ergopti (copie)]", OwnLayouts.names(a).keySet().toString());
		OwnLayouts.remove(a, "own-ergopti-copie");
		keep("Une", "é");
		a.onActivityResult(LayoutRows.PAGE, android.app.Activity.RESULT_OK, null);
		ShadowLooper.idleMainLooper();
		Assert.assertNotNull(found(a.getWindow().getDecorView(), Shared.Texts.OWN_LAYOUTS_MINE));
		touch(a, "Une");
		choose(Shared.Texts.OWN_LAYOUTS_USE);
		Assert.assertEquals("own-une", p().getString("layout", ""));
		touch(a, Shared.Texts.OWN_LAYOUTS_CHANGE);
		Assert.assertEquals("edit own-une false", asked(a));
		touch(a, "Une");
		choose(Shared.Texts.OWN_LAYOUTS_EXPORT);
		Assert.assertEquals("edit own-une true", asked(a));
		touch(a, "Une");
		choose(Shared.Texts.OWN_LAYOUTS_COPY);
		touch(a, "Une (copie)");
		choose(Shared.Texts.OWN_LAYOUTS_NAME);
		field(ShadowDialog.getLatestDialog().getWindow().getDecorView()).setText("une");
		agree();
		Assert.assertEquals("Une (copie)", Store.name(a, "own-une-copie"));
		field(ShadowDialog.getLatestDialog().getWindow().getDecorView()).setText("Deux");
		agree();
		Assert.assertEquals("Deux", Store.name(a, "own-une-copie"));
		touch(a, "Une");
		choose(Shared.Texts.OWN_LAYOUTS_REMOVE);
		Assert.assertEquals(Shared.Defaults.LAYOUT, p().getString("layout", ""));
		Assert.assertEquals("[Deux]", OwnLayouts.names(a).keySet().toString());
		touch(a, "Annuler");
		Assert.assertEquals("[Deux, Une]", OwnLayouts.names(a).keySet().toString());
		Assert.assertEquals("own-une", p().getString("layout", ""));
	}

	// ----- What is rarer -----

	/** The files of the page come from the application, with the policy that refuses any other address. */
	@Test
	public void thePageGetsItsFiles() throws Exception {
		LayoutPage a = open(LayoutPage.brings(app()), null);
		android.webkit.WebResourceRequest asked =
			(android.webkit.WebResourceRequest) java.lang.reflect.Proxy.newProxyInstance(
				OwnLayoutsTest.class.getClassLoader(),
				new Class<?>[] { android.webkit.WebResourceRequest.class },
				(p, m, args) -> m.getName().equals("getUrl") ? Uri.parse(AppPage.address("layout", "fr")) : null
			);
		android.webkit.WebResourceResponse r = a.web.getWebViewClient().shouldInterceptRequest(a.web, asked);
		Assert.assertEquals(200, r.getStatusCode());
		Assert.assertEquals("text/html", r.getMimeType());
		Assert.assertEquals(Shared.AppPages.POLICY, r.getResponseHeaders().get("Content-Security-Policy"));
		Assert.assertTrue(r.getData().read() >= 0);
	}

	@Test
	public void aKeyboardWithoutLanguageOpensThePage() throws Exception {
		OwnKeyboards all = InUse.all(app());
		all.change(new OwnKeyboards.One("k1", "bepo", new ArrayList<String>(), "Signes"));
		InUse.write(app(), all, "k1");
		OwnLayouts.keep(app(), layout("Une", "é").put("language", ""), new JSONObject(), null);
		JSONObject o = opened(open(LayoutPage.brings(app()), null));
		Assert.assertEquals(Shared.Defaults.DICTATION_LANGUAGE.split("-")[0], o.getString("language"));
		JSONArray languages = o.getJSONArray("languages");
		for (int i = 0; i < languages.length(); i++) Assert.assertNotEquals("", languages.getJSONArray(i).getString(0));
	}

	/** Android may have emptied the cache before the page was shown again: it opens on what brings another file. */
	@Test
	public void aFileThatWentIsAskedAgain() throws Exception {
		File gone = new File(app().getCacheDir(), "gone.klc");
		LayoutPage a = open(LayoutPage.brings(app(), gone, "gone.klc"), null);
		Assert.assertFalse(opened(a).has("file"));
		a.finish();
		a.onDestroy();
		LayoutPage none = open(LayoutPage.brings(app()), null);
		none.finish();
		none.onDestroy();
		// Closed by the system and not by the user, the page keeps its file for its return.
		File there = new File(app().getCacheDir(), "there.klc");
		Files.write(there.toPath(), new byte[] { 1 });
		open(LayoutPage.brings(app(), there, "there.klc"), null).onDestroy();
		Assert.assertTrue(there.exists());
	}

	@Test
	public void aPhoneWithoutRoomSaysWhy() throws Exception {
		LayoutPage a = open(LayoutPage.brings(app()), null);
		opened(a);
		AppPageTest.noCache(a);
		asks(a, "tried", new JSONObject());
		Assert.assertEquals("refused", last().getString("do"));
		Assert.assertFalse(a.isFinishing());
	}

	/** Sent without anything to do, or for what no page asks, the receiver does nothing. */
	@Test
	public void nothingIsDoneForNothing() throws Exception {
		new Asked().onReceive(app(), new Intent());
		app().sendBroadcast(
			Asked.of(
				app(),
				"other",
				new JSONObject().put("layout", layout("Une", "é")).put("held", new JSONObject()).put("use", true).toString()
			)
		);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(0, OwnLayouts.folder(app()).list().length);
	}

	@Test
	public void triedUnderAnotherKeyboard() throws Exception {
		LayoutPage a = open(LayoutPage.brings(app()), null);
		opened(a);
		android.provider.Settings.Secure.putString(
			app().getContentResolver(),
			android.provider.Settings.Secure.DEFAULT_INPUT_METHOD,
			"org.other/.Keyboard"
		);
		asks(a, "try", new JSONObject().put("layout", layout("Essai", "ß")).put("held", new JSONObject().put("KeyA", "à")));
		Assert.assertFalse(last().getBoolean("ours"));
		// Its long presses are its own; those of any other layout are untouched.
		String tried = Trial.of(app(), app().getPackageName());
		Assert.assertEquals("à", Held.own(p(), tried, "KeyA"));
		Assert.assertNull(Trial.held("bepo"));
		Assert.assertNull(Held.own(p(), "bepo", "KeyA"));
	}

	/** The keys on the screen are those of the file, even when it changes while they are shown. */
	@Test
	public void theKeyboardFollowsTheFile() throws Exception {
		String id = keep("Une", "é");
		Store.choose(app(), id);
		start(1080);
		Assert.assertEquals("é", ((Layout) g("layout")).at("KeyA", 0));
		OwnLayouts.keep(app(), layout("Une", "è"), new JSONObject(), id);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals("è", ((Layout) g("layout")).at("KeyA", 0));
	}

	/** The keys of a layout made from another one stand at the same places: what the fingers taught goes on. */
	@Test
	public void theFingersKeepTheirHabits() throws Exception {
		Assert.assertNotEquals(Shared.Defaults.LAYOUT, Personal.ofUse(app()));
		start(1080);
		java.lang.reflect.Field name = Aims.class.getDeclaredField("name");
		name.setAccessible(true);
		Assert.assertTrue(String.valueOf(name.get(v.aims)).startsWith(Shared.Defaults.LAYOUT + "/"));
	}

	/** Taken away, a layout that nobody used changes nothing else; the last ones used lose it. */
	@Test
	public void takenAwayUnused() throws Exception {
		String id = keep("Une", "é");
		Assert.assertTrue(new File(OwnLayouts.folder(app()), "a.tmp").createNewFile());
		Assert.assertEquals("[Une]", OwnLayouts.names(app()).keySet().toString());
		p().edit().remove("last").putString("layout", "bepo").commit();
		OwnLayouts.remove(app(), id);
		Assert.assertEquals("bepo", p().getString("layout", ""));
		Assert.assertFalse(p().contains("last"));
		id = keep("Une", "é");
		p().edit().putString("last", id).commit();
		OwnLayouts.remove(app(), id);
		Assert.assertFalse(p().contains("last"));
	}

	/** What the files refuse is said, and the page is drawn again without what is gone. */
	@Test
	public void whatTheFilesRefuseIsSaid() throws Exception {
		String id = keep("Une", "é");
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		touch(a, "Une");
		choose(Shared.Texts.OWN_LAYOUTS_NAME);
		field(ShadowDialog.getLatestDialog().getWindow().getDecorView()).setText("  ");
		agree();
		Assert.assertEquals("Une", Store.name(a, id));
		ShadowDialog.getLatestDialog().dismiss();
		touch(a, "Une");
		Assert.assertTrue(OwnLayouts.file(a, id).delete());
		choose(Shared.Texts.OWN_LAYOUTS_REMOVE);
		String said = String.valueOf(ShadowToast.getTextOfLatestToast());
		Assert.assertTrue(
			said,
			said.startsWith(Shared.Texts.APP_PAGES_FAILED.replace("{why}", "")) && said.contains(id + ".json")
		);
		Assert.assertNull(found(a.getWindow().getDecorView(), "Une"));
	}

	/** A copy of a layout without a language says where it comes from, and nothing else. */
	@Test
	public void withoutALanguage() throws Exception {
		OwnLayouts.keep(app(), layout("Une", "é").put("language", "").put(Personal.FROM, "bepo"), new JSONObject(), null);
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		String origin = Shared.Texts.OWN_LAYOUTS_ORIGIN.replace("{name}", Store.name(a, "bepo"));
		Assert.assertNotNull(found(a.getWindow().getDecorView(), origin));
	}

	/** Changed in the page, a layout of the library makes one that knows it; saved in a file, it keeps its name. */
	@Test
	public void whatThePageMakesKnowsItsOriginal() throws Exception {
		JSONObject saved = opened(open(LayoutPage.changes(app(), "bepo", true), null));
		Assert.assertEquals(Store.name(app(), "bepo"), saved.getJSONObject("layout").getString("name"));
		LayoutPage a = open(LayoutPage.changes(app(), "bepo", false), null);
		opened(a);
		JSONObject data = new JSONObject()
			.put("layout", layout("Une", "é"))
			.put("held", new JSONObject())
			.put("id", JSONObject.NULL)
			.put("use", false);
		asks(a, "try", data);
		asks(a, "add", data);
		Assert.assertEquals("bepo", Personal.from(app(), "own-une"));
	}
}

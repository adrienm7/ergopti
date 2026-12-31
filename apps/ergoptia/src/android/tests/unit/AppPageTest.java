package keyboard;

import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.*;
import android.widget.TextView;
import java.io.*;
import java.util.ArrayList;
import java.util.List;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.shadows.*;

/**
 * A page of the computers in the application: the rules both phones share (app_pages_vectors.json), then what its screen
 * does. Robolectric runs no page: what one would say is given to hear(), and the phones try the rest (README).
 */
public class AppPageTest extends Bench {

	private static JSONArray cases(String list) throws Exception {
		JSONArray r = ExtrasTest.shared("app_pages_vectors.json", list);
		Assert.assertTrue(list, r.length() >= 4);
		return r;
	}

	private static String text(JSONObject o, String name) throws JSONException {
		return o.isNull(name) ? null : o.getString(name);
	}

	@Test
	public void onlyThePagesFilesAreGiven() throws Exception {
		JSONArray all = cases("files");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String file = AppPage.file(x.getString("page"), Shared.AppPages.ORIGIN + x.getString("asks"));
			Assert.assertEquals(x.toString(), text(x, "file"), file);
			if (file != null) Assert.assertEquals(x.getString("mime"), AppPage.mime(file));
		}
		Assert.assertNull(AppPage.file("lab", "https://example.org/lab/index.html"));
		Assert.assertNull(AppPage.file("lab", "file:///lab/index.html"));
	}

	@Test
	public void aPageSpeaksTheLanguageOfThePhone() throws Exception {
		JSONArray all = cases("languages");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(x.toString(), x.getString("page"), AppPage.language(x.getString("phone")));
		}
		Assert.assertEquals(Shared.AppPages.ORIGIN + "lab/index.html?lang=fr", AppPage.address("lab", "fr"));
	}

	@Test
	public void onlyAMessageOfThisVersionIsHeard() throws Exception {
		JSONArray all = cases("messages");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i),
				m = AppPage.message(x.getString("text"));
			Assert.assertEquals(x.toString(), text(x, "do"), m == null ? null : m.getString("do"));
		}
		Assert.assertNull(AppPage.message(null));
		String large = new String(new char[Shared.AppPages.LARGEST]).replace('\0', ' ');
		Assert.assertNull(AppPage.message("{\"v\":1,\"do\":\"ready\"}" + large));
	}

	// ----- The screen -----

	/** A page that keeps what it hears. */
	public static class Shown extends WebPage {

		final List<String> heard = new ArrayList<String>();

		@Override
		String page() {
			return "shown";
		}

		@Override
		JSONObject opens() throws JSONException {
			return new JSONObject().put("name", "é");
		}

		@Override
		void takes(String what, JSONObject data) throws JSONException {
			heard.add(what + " " + data.getString("text"));
		}
	}

	private final List<String> said = new ArrayList<String>();

	/** Opens the page and joins it, as its engine would once it is drawn. */
	private Shown open(Bundle b) {
		ActivityController<Shown> c = Robolectric.buildActivity(Shown.class).create(b).start().resume();
		Shown a = c.get();
		a.web.getWebViewClient().onPageFinished(a.web, "");
		WebMessagePort[] ports = Shadows.shadowOf(a.web).getCreatedPorts().get(0);
		ports[1].setWebMessageCallback(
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

	private static String message(String what, String... more) throws JSONException {
		JSONObject o = new JSONObject();
		for (int i = 0; i < more.length; i += 2) o.put(more[i], more[i + 1]);
		return AppPage.say(what, o);
	}

	private JSONObject last() throws Exception {
		ShadowLooper.idleMainLooper();
		Assert.assertFalse("nothing was said", said.isEmpty());
		return AppPage.message(said.get(said.size() - 1));
	}

	private static int answer(Shown a, String path) {
		return a.web.getWebViewClient().shouldInterceptRequest(a.web, asked(path)).getStatusCode();
	}

	private static WebResourceRequest asked(final String address) {
		return (WebResourceRequest) java.lang.reflect.Proxy.newProxyInstance(
			AppPageTest.class.getClassLoader(),
			new Class<?>[] { WebResourceRequest.class },
			(p, m, args) -> m.getName().equals("getUrl") ? Uri.parse(address) : null
		);
	}

	/** Every address gets an answer of the application: without one, the engine would ask the network. */
	@Test
	public void nothingIsAskedToANetwork() throws Exception {
		Shown a = open(null);
		for (String address : new String[] {
			"https://example.org/",
			"http://page.invalid/shown/index.html",
			Shared.AppPages.ORIGIN + "other/index.html",
			Shared.AppPages.ORIGIN + "shown/none.js",
		})
			Assert.assertEquals(address, 404, answer(a, address));
		Assert.assertTrue(a.web.getWebViewClient().shouldOverrideUrlLoading(a.web, asked("https://example.org/")));
		WebSettings s = a.web.getSettings();
		Assert.assertFalse(s.getAllowFileAccess() || s.getAllowContentAccess());
		Assert.assertTrue(s.getDomStorageEnabled());
	}

	@Test
	public void itOpensWithItsDataAndTheApplicationHearsIt() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		Assert.assertEquals("open", last().getString("do"));
		Assert.assertEquals("é", last().getString("name"));
		Assert.assertFalse(last().has("kept"));
		a.hear(message("done", "text", "x"));
		a.hear("nothing");
		a.hear(message("done"));
		Assert.assertEquals(java.util.Arrays.asList("done x"), a.heard);
		a.hear(message("close"));
		Assert.assertTrue(a.isFinishing());
	}

	/** Back closes what the page has open; before the page is there, it leaves. */
	@Test
	public void backIsThePagesAffair() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		a.onBackPressed();
		Assert.assertEquals("back", last().getString("do"));
		Assert.assertFalse(a.isFinishing());
		Shown early = open(null);
		early.onBackPressed();
		Assert.assertTrue(early.isFinishing());
	}

	@Test
	public void whatItKeepsComesBackAfterTheSystemClosedIt() throws Exception {
		ActivityController<Shown> c = Robolectric.buildActivity(Shown.class).create().start().resume();
		String keep = AppPage.say("keep", new JSONObject().put("state", new JSONObject().put("name", "mine")));
		c.get().hear(keep);
		Bundle b = new Bundle();
		c.saveInstanceState(b).pause().stop().destroy();
		Shown again = open(b);
		again.hear(message("ready"));
		Assert.assertEquals("mine", last().getJSONObject("kept").getString("name"));
		// Opened anew, it starts from nothing.
		Shown other = open(null);
		other.hear(message("ready"));
		Assert.assertFalse(last().has("kept"));
	}

	@Test
	public void aFileIsPickedAndSaved() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		a.hear(message("pick"));
		ShadowActivity.IntentForResult asked = Shadows.shadowOf(a).getNextStartedActivityForResult();
		Assert.assertEquals(Intent.ACTION_OPEN_DOCUMENT, asked.intent.getAction());
		Uri u = Uri.parse("content://files/some/My%20layout.klc");
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(u, new ByteArrayInputStream("é".getBytes("UTF-8")));
		a.onActivityResult(asked.requestCode, android.app.Activity.RESULT_OK, new Intent().setData(u));
		Assert.assertEquals("picked", last().getString("do"));
		Assert.assertEquals("My layout.klc", last().getString("name"));
		Assert.assertEquals("w6k=", last().getString("base64"));

		a.hear(message("save", "name", "x.toml", "mime", "text/plain", "text", "à"));
		asked = Shadows.shadowOf(a).getNextStartedActivityForResult();
		Assert.assertEquals("x.toml", asked.intent.getStringExtra(Intent.EXTRA_TITLE));
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		Uri to = Uri.parse("content://files/x.toml");
		Shadows.shadowOf(a.getContentResolver()).registerOutputStream(to, out);
		a.onActivityResult(asked.requestCode, android.app.Activity.RESULT_OK, new Intent().setData(to));
		Assert.assertEquals("à", out.toString("UTF-8"));
		Assert.assertEquals("saved", last().getString("do"));
		// Twice: there is nothing left to save, and the page is not told otherwise.
		int before = said.size();
		a.onActivityResult(asked.requestCode, android.app.Activity.RESULT_OK, new Intent().setData(to));
		a.onActivityResult(asked.requestCode, android.app.Activity.RESULT_CANCELED, null);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(before, said.size());
	}

	/** Picked while the system had closed the application: the page gets it once it is there again. */
	@Test
	public void aFileWaitsForThePage() throws Exception {
		Shown a = open(null);
		Uri u = Uri.parse("content://files/a.klc");
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(u, new ByteArrayInputStream(new byte[] { 1 }));
		a.given(u);
		a.hear(message("ready"));
		Assert.assertEquals("picked", last().getString("do"));
		Assert.assertEquals("a.klc", last().getString("name"));
	}

	private static String words(View v) {
		if (v instanceof TextView) return ((TextView) v).getText().toString();
		StringBuilder b = new StringBuilder();
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) b.append(
			words(((ViewGroup) v).getChildAt(i))
		);
		return b.toString();
	}

	/** An engine too old for the page never says it is ready; one that stops twice would stop for ever. */
	@Test
	public void itSaysWhyItDoesNotOpen() throws Exception {
		Shown a = open(null);
		ShadowLooper.idleMainLooper(Shared.AppPages.WAIT_MS, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertNull(a.web);
		Assert.assertTrue(words(a.findViewById(android.R.id.content)).startsWith(Shared.Texts.APP_PAGES_REFUSED));
		a.onBackPressed();
		Assert.assertTrue(a.isFinishing());

		Shown b = open(null);
		b.hear(message("ready"));
		WebView first = b.web;
		Assert.assertTrue(first.getWebViewClient().onRenderProcessGone(first, null));
		Assert.assertNotSame(first, b.web);
		Assert.assertTrue(b.web.getWebViewClient().onRenderProcessGone(first, null));
		WebView second = b.web;
		second.getWebViewClient().onRenderProcessGone(second, null);
		Assert.assertNull(b.web);
	}
}

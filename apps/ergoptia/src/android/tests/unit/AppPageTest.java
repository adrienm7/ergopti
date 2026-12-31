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

	// ----- What goes wrong -----

	/** A page that opens with nothing. */
	public static class Plain extends WebPage {

		@Override
		String page() {
			return "plain";
		}

		@Override
		void takes(String what, JSONObject data) {}
	}

	@Test
	public void aPageMayOpenWithNothing() throws Exception {
		Assert.assertEquals(0, Robolectric.buildActivity(Plain.class).create().get().opens().length());
	}

	/** The gesture of Back does what its button did. */
	@Test
	public void theGestureOfBackIsThePagesAffair() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		a.new Back().onBackInvoked();
		Assert.assertEquals("back", last().getString("do"));
	}

	/** Older versions have no gesture to give: only the button. */
	@Test
	@org.robolectric.annotation.Config(sdk = 26)
	public void itOpensOnTheOldestAndroid() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		a.onBackPressed();
		Assert.assertEquals("back", last().getString("do"));
	}

	/** The page speaks through its channel, which is joined once, and only by the page that is shown. */
	@Test
	public void onlyThePageShownIsHeard() throws Exception {
		Shown a = open(null);
		WebViewClient c = a.web.getWebViewClient();
		c.onPageFinished(a.web, "");
		c.onPageFinished(new WebView(a), "");
		Assert.assertEquals(1, Shadows.shadowOf(a.web).getCreatedPorts().size());
		Shadows.shadowOf(a.web)
			.getCreatedPorts()
			.get(0)[1]
			.postMessage(new WebMessage(message("done", "text", "x")));
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(java.util.Arrays.asList("done x"), a.heard);
	}

	/** Android may give a state that is not that of a page, and one that kept nothing or something broken. */
	@Test
	public void nothingComesBackWhereNothingWasKept() throws Exception {
		Shown a = open(new Bundle());
		a.hear(message("ready"));
		Assert.assertFalse(last().has("kept"));
		Bundle again = new Bundle();
		again.putBoolean("back", true);
		Shown b = open(again);
		b.hear(message("ready"));
		Assert.assertFalse(last().has("kept"));
		Store.write(new File(a.getCacheDir(), "page-shown.json"), "{");
		Shown c = open(again);
		c.hear(message("ready"));
		Assert.assertEquals("open", last().getString("do"));
		Assert.assertFalse(last().has("kept"));
	}

	/** What a page keeps goes with it. */
	@Test
	public void aPageThatClosesLeavesNothing() throws Exception {
		ActivityController<Shown> c = Robolectric.buildActivity(Shown.class).create().start().resume();
		c.get().hear(AppPage.say("keep", new JSONObject().put("state", new JSONObject())));
		File kept = new File(c.get().getCacheDir(), "page-shown.json");
		Assert.assertTrue(kept.isFile());
		c.get().finish();
		c.pause().stop().destroy();
		Assert.assertFalse(kept.exists());
	}

	/** Without room, or without a folder for it, the page goes on: only its return after a while is lost. */
	@Test
	public void aPageGoesOnWhenNothingCanBeKept() throws Exception {
		Shown a = open(null);
		noCache(a);
		a.hear(AppPage.say("keep", new JSONObject().put("state", new JSONObject())));
		a.hear(message("ready"));
		Assert.assertEquals("open", last().getString("do"));
	}

	/** Puts a file in the place of the folder of the cache: nothing can be written there any more. */
	static void noCache(android.content.Context c) throws IOException {
		File d = c.getCacheDir();
		for (File f : d.listFiles()) Assert.assertTrue(f.delete());
		Assert.assertTrue(d.delete() && d.createNewFile());
	}

	/** Some phones have no application that shows files. */
	@Test
	public void aPhoneWithoutFilesSaysSo() throws Exception {
		Shown a = open(null);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).checkActivities(true);
		a.hear(message("pick"));
		Assert.assertEquals(Shared.Texts.APP_PAGES_NO_FILES, String.valueOf(ShadowToast.getTextOfLatestToast()));
	}

	@Test
	public void anAnswerWithoutAFileChangesNothing() throws Exception {
		Shown a = open(null);
		a.hear(message("ready"));
		a.hear(message("save", "name", "x.toml", "mime", "text/plain", "text", "à"));
		int save = Shadows.shadowOf(a).getNextStartedActivityForResult().requestCode,
			ok = android.app.Activity.RESULT_OK,
			other = 99;
		Uri u = Uri.parse("content://files/x.toml");
		last();
		int before = said.size();
		a.onActivityResult(save, ok, null);
		a.onActivityResult(save, ok, new Intent());
		a.onActivityResult(other, ok, new Intent().setData(u));
		// An application that gives a name, and nothing to write to.
		Robolectric.buildContentProvider(PagesEdgesTest.Closed.class).create("files");
		a.onActivityResult(save, ok, new Intent().setData(u));
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(before, said.size());
		Assert.assertEquals(
			Shared.Texts.APP_PAGES_FAILED.replace("{why}", "fichier inaccessible"),
			String.valueOf(ShadowToast.getTextOfLatestToast())
		);
	}

	/** A phone whose engine of web pages is off, or being updated. */
	@org.robolectric.annotation.Implements(WebView.class)
	public static class NoEngine extends ShadowWebView {

		@org.robolectric.annotation.Implementation
		protected void __constructor__(android.content.Context c) {
			throw new IllegalStateException("no engine");
		}
	}

	@Test
	@org.robolectric.annotation.Config(shadows = NoEngine.class)
	public void withoutAnEngineThePageCanBeClosed() throws Exception {
		Shown a = Robolectric.buildActivity(Shown.class).create().start().resume().get();
		View all = a.findViewById(android.R.id.content);
		Assert.assertTrue(words(all).startsWith(Shared.Texts.APP_PAGES_REFUSED));
		// Said to a page that is not there, nothing breaks.
		a.send("back", new JSONObject());
		close(all).performClick();
		Assert.assertTrue(a.isFinishing());
	}

	private static View close(View v) {
		if (v instanceof TextView && Shared.Texts.APP_PAGES_CLOSE.contentEquals(((TextView) v).getText())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View f = close(((ViewGroup) v).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	/** An application that gives a file may name it, say nothing, or refuse to say. */
	@Test
	public void theNameOfAFile() {
		final android.database.Cursor[] answer = { null };
		class Named extends android.content.ContentProvider {

			public boolean onCreate() {
				return true;
			}

			public android.database.Cursor query(Uri u, String[] a, String b, String[] x, String d) {
				if (u.getLastPathSegment() != null && u.getLastPathSegment().equals("shut")) throw new SecurityException(
					"shut"
				);
				return answer[0];
			}

			public String getType(Uri u) {
				return null;
			}

			public Uri insert(Uri u, android.content.ContentValues v) {
				return null;
			}

			public int delete(Uri u, String a, String[] b) {
				return 0;
			}

			public int update(Uri u, android.content.ContentValues v, String a, String[] b) {
				return 0;
			}
		}
		ShadowContentResolver.registerProviderInternal("org.names", new Named());
		android.content.ContentResolver from = RuntimeEnvironment.getApplication().getContentResolver();
		Uri u = Uri.parse("content://org.names/primary%3ADownload%2Fa.klc");
		Assert.assertEquals("a.klc", Given.name(from, u));
		answer[0] = rows();
		Assert.assertEquals("a.klc", Given.name(from, u));
		answer[0] = rows((Object) null);
		Assert.assertEquals("a.klc", Given.name(from, u));
		answer[0] = rows("Ma disposition.klc");
		Assert.assertEquals("Ma disposition.klc", Given.name(from, u));
		Assert.assertEquals("shut", Given.name(from, Uri.parse("content://org.names/shut")));
		answer[0] = null;
		Assert.assertEquals("", Given.name(from, Uri.parse("content://org.names")));
	}

	private static android.database.Cursor rows(Object... names) {
		android.database.MatrixCursor c = new android.database.MatrixCursor(new String[] {
			android.provider.OpenableColumns.DISPLAY_NAME,
		});
		for (Object n : names) c.addRow(new Object[] { n });
		return c;
	}
}

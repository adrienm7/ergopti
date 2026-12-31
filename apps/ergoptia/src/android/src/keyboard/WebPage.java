package keyboard;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A page of the computers, shown in the application (app_pages.md of the touch-keyboard package). A page of its own
 * extends this: it says which one, what it opens with, and does what it asks. It must have a process apart from that of
 * the keyboard in the manifest (« :page »): the engine of the pages would weigh on every word typed.
 *
 * Nothing leaves the phone: each file comes from the application, or nothing answers; the page cannot go elsewhere; and
 * the policy sent with it refuses any other address.
 */
abstract class WebPage extends Activity {

	private static final int PICK = 1, // system-api: the number Android gives back with an answer
		SAVE = 2; // system-api: the number Android gives back with an answer
	/** Whether a page that is shown again must find what it asked to keep. */
	private static final String BACK = "back";

	/** Its name, a folder of the pages the application carries. */
	abstract String page();

	/** What it opens with. */
	JSONObject opens() throws JSONException {
		return new JSONObject();
	}

	/** Does what the page asks, beyond what every page may ask. */
	abstract void takes(String what, JSONObject data) throws JSONException;

	private Ui ui;
	private FrameLayout root;
	WebView web;
	private WebMessagePort port;
	private final Handler later = new Handler(Looper.getMainLooper());
	private boolean ready, again;
	private int crashes;
	/** What the page saves, once the person has said where. */
	private String saved;
	/** What waits for the page to be ready: a file picked while the system had closed it. */
	private JSONObject picked;

	private final Runnable slow = new Runnable() {
		public void run() {
			refuse();
		}
	};

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		again = b != null && b.getBoolean(BACK);
		ui = new Ui(this);
		root = new FrameLayout(this);
		root.setBackgroundColor(ui.page);
		root.setFitsSystemWindows(true);
		setContentView(root);
		if (android.os.Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
			android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
			new Back()
		);
		begin();
	}

	/** Apart, since older versions do not know this class. */
	final class Back implements android.window.OnBackInvokedCallback {

		@Override
		public void onBackInvoked() {
			back();
		}
	}

	@Override
	protected void onSaveInstanceState(Bundle b) {
		super.onSaveInstanceState(b);
		b.putBoolean(BACK, true);
	}

	@Override
	protected void onDestroy() {
		super.onDestroy();
		stop();
		if (isFinishing() && !kept().delete()) kept().deleteOnExit();
	}

	@Override
	public void onBackPressed() {
		back();
	}

	/** The page closes what is open on it first, and says when there is nothing left. */
	private void back() {
		if (ready) send("back", new JSONObject());
		else finish();
	}

	// ----- The page -----

	// The page is a script of the application: the view opens nothing else (its address, its policy, its files).
	@android.annotation.SuppressLint("SetJavaScriptEnabled")
	private void begin() {
		ready = false;
		try {
			web = new WebView(this);
		} catch (RuntimeException e) {
			// Android throws one of several kinds when its engine of web pages is missing, off, or being updated.
			android.util.Log.w("Clavier", "no engine for the pages", e);
			refuse();
			return;
		}
		web.setBackgroundColor(ui.page);
		web.getSettings().setJavaScriptEnabled(true);
		// Without it, a page that keeps the state of its panels stops at its first line.
		web.getSettings().setDomStorageEnabled(true);
		web.getSettings().setAllowFileAccess(false);
		web.getSettings().setAllowContentAccess(false);
		web.setWebViewClient(new Files());
		root.addView(web, new FrameLayout.LayoutParams(-1, -1));
		later.postDelayed(slow, Shared.AppPages.WAIT_MS);
		web.loadUrl(AppPage.address(page(), Locale.getDefault().getLanguage()));
	}

	private void stop() {
		later.removeCallbacks(slow);
		if (port != null) port.close();
		port = null;
		if (web == null) return;
		root.removeView(web);
		web.destroy();
		web = null;
	}

	/** Says why the page does not open: the engine of the pages is another application, which may be missing or too old. */
	private void refuse() {
		stop();
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setGravity(Gravity.CENTER);
		l.setPadding(ui.px(24), ui.px(24), ui.px(24), ui.px(24));
		TextView why = ui.text(Shared.Texts.APP_PAGES_REFUSED, 16, ui.ink, false),
			close = ui.text(Shared.Texts.APP_PAGES_CLOSE, 16, ui.hot, true);
		close.setGravity(Gravity.CENTER);
		close.setMinHeight(ui.px(Ui.TARGET));
		close.setPadding(ui.px(24), 0, ui.px(24), 0);
		ui.press(close, ui.soft, ui.px(Ui.TARGET / 2));
		Ui.tap(
			close,
			new Act() {
				void run() {
					finish();
				}
			}
		);
		l.addView(why);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
		p.topMargin = ui.px(24);
		l.addView(close, p);
		root.removeAllViews();
		root.addView(l, new FrameLayout.LayoutParams(-1, -1));
		why.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
	}

	/** Gives the page its files, and nothing else. */
	final class Files extends WebViewClient {

		@Override
		public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
			String file = AppPage.file(page(), r.getUrl().toString());
			if (file != null) try {
				InputStream in = getAssets().open("pages/" + page() + "/" + file);
				Map<String, String> head = new HashMap<String, String>();
				head.put("Content-Security-Policy", Shared.AppPages.POLICY);
				head.put("X-Content-Type-Options", "nosniff");
				return new WebResourceResponse(AppPage.mime(file), "utf-8", 200, "OK", head, in);
			} catch (IOException e) {
				android.util.Log.w("Clavier", "file of a page", e);
			}
			// An answer, always: without one the engine would ask the network.
			return new WebResourceResponse(
				"text/plain",
				"utf-8",
				404,
				"Not Found",
				Collections.<String, String>emptyMap(),
				new ByteArrayInputStream(new byte[0])
			);
		}

		@Override
		public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
			return true;
		}

		@Override
		public void onPageFinished(WebView v, String url) {
			if (v == web && port == null) join();
		}

		@Override
		public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
			if (v != web) return true;
			stop();
			again = true;
			if (++crashes < Shared.AppPages.CRASHES) begin();
			else refuse();
			return true;
		}
	}

	// ----- What they say to each other -----

	private void join() {
		WebMessagePort[] both = web.createWebMessageChannel();
		port = both[0];
		port.setWebMessageCallback(
			new WebMessagePort.WebMessageCallback() {
				@Override
				public void onMessage(WebMessagePort from, WebMessage m) {
					hear(m.getData());
				}
			}
		);
		web.postWebMessage(new WebMessage("", new WebMessagePort[] { both[1] }), Uri.parse(Shared.AppPages.ORIGIN));
	}

	/** Says something to the page. */
	final void send(String what, JSONObject data) {
		if (port != null) port.postMessage(new WebMessage(AppPage.say(what, data)));
	}

	final void hear(String text) {
		JSONObject m = AppPage.message(text);
		if (m == null) {
			android.util.Log.w("Clavier", "a page said what no page says");
			return;
		}
		try {
			String what = m.getString("do"); // local-state: what a message of a page asks
			if (what.equals("ready")) open();
			else if (what.equals("keep")) Store.write(kept(), m.getJSONObject("state").toString());
			else if (what.equals("close")) finish();
			else if (what.equals("pick")) startActivityForResult(
				new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),
				PICK
			);
			else if (what.equals("save")) {
				saved = m.getString("text");
				startActivityForResult(
					new Intent(Intent.ACTION_CREATE_DOCUMENT)
						.addCategory(Intent.CATEGORY_OPENABLE)
						.setType(m.getString("mime")) // local-state: a field of that message
						.putExtra(Intent.EXTRA_TITLE, m.getString("name")),
					SAVE
				);
			} else takes(what, m);
		} catch (JSONException e) {
			android.util.Log.w("Clavier", "a page said half of something", e);
		} catch (IOException e) {
			android.util.Log.w("Clavier", "what a page keeps", e);
		} catch (android.content.ActivityNotFoundException e) {
			ui.say(Shared.Texts.APP_PAGES_NO_FILES);
		}
	}

	private void open() throws JSONException {
		later.removeCallbacks(slow);
		ready = true;
		JSONObject with = opens();
		if (again && kept().isFile()) try {
			with.put("kept", Store.json(Store.text(kept())));
		} catch (IOException | JSONException e) {
			android.util.Log.w("Clavier", "what a page kept", e);
		}
		send("open", with);
		if (picked != null) send("picked", picked);
		picked = null;
	}

	/** What the page asked to find again; it goes with the page. */
	private File kept() {
		return new File(getCacheDir(), "page-" + page() + ".json");
	}

	@Override
	protected void onActivityResult(int q, int r, Intent d) {
		super.onActivityResult(q, r, d);
		if (r != RESULT_OK || d == null || d.getData() == null) return;
		try {
			if (q == PICK) given(d.getData());
			else if (q == SAVE) save(d.getData());
		} catch (IOException e) {
			ui.say(Shared.Texts.APP_PAGES_FAILED.replace("{why}", String.valueOf(e.getMessage())));
		}
	}

	/** Gives the page a file, now or once it is ready. */
	final void given(Uri u) throws IOException {
		JSONObject file = new JSONObject();
		try {
			file
				.put("name", Given.name(getContentResolver(), u))
				.put("base64", Base64.encodeToString(Given.read(getContentResolver(), u), Base64.NO_WRAP));
		} catch (JSONException e) {
			throw new IllegalStateException("file", e);
		}
		if (ready) send("picked", file);
		else picked = file;
	}

	private void save(Uri u) throws IOException {
		if (saved == null) throw new IOException(Shared.Texts.APP_PAGES_FORGOTTEN);
		OutputStream out = getContentResolver().openOutputStream(u, "wt");
		if (out == null) throw new IOException("fichier inaccessible");
		try {
			out.write(saved.getBytes("UTF-8"));
		} finally {
			out.close();
		}
		saved = null;
		send("saved", new JSONObject());
	}
}

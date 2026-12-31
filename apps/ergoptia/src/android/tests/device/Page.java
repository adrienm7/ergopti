package probe;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.os.Bundle;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.webkit.WebChromeClient;
import android.webkit.WebView;

/** A web page with one field, which says how long its text is: a web engine answers a keyboard in its own way. */
public class Page extends Activity {

	private static final String HTML =
		"<meta name=viewport content='width=device-width'><textarea id=t style='width:100%;height:9em'></textarea>" +
		"<script>t.oninput=function(){document.title='n'+t.value.length};" +
		"function fill(n){t.value='abcdefghi '.repeat(n);t.focus();t.setSelectionRange(n*10,n*10);t.oninput()}</script>";

	private WebView page;
	private BroadcastReceiver answers;
	private String said = "";

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		page = new WebView(this);
		page.getSettings().setJavaScriptEnabled(true);
		page.setWebChromeClient(
			new WebChromeClient() {
				@Override
				public void onReceivedTitle(WebView v, String title) {
					said = title;
				}
			}
		);
		page.setFitsSystemWindows(true);
		setContentView(page);
		getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE);
		page.loadDataWithBaseURL("https://probe.invalid/", HTML, "text/html", "UTF-8", null);
		answers = Answers.on(
			this,
			"probe.PAGE",
			new Answers.Source() {
				public String answer(String what) {
					// « fill-100 » : so many words, the cursor after the last.
					if (what.startsWith("fill-")) {
						page.requestFocus();
						page.evaluateJavascript("fill(" + Integer.parseInt(what.substring(5)) + ")", null);
						getSystemService(InputMethodManager.class).showSoftInput(page, 0);
					}
					return said.startsWith("n") ? said.substring(1) : "";
				}
			}
		);
	}

	@Override
	protected void onDestroy() {
		unregisterReceiver(answers);
		super.onDestroy();
	}
}

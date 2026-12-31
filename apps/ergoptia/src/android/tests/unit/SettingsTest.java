package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The settings, their pages and their backup. */
public class SettingsTest extends Bench {

	void tabs(String n) throws Exception {
		Reglages a = page();
		ViewGroup all = (ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		for (int i = -1; i < Reglages.PAGES.length; i++) {
			if (i < 0 && n.contains("open")) continue;
			a.show(i);
			ShadowLooper.idleMainLooper();
			all.measure(
				View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(all.getHeight(), View.MeasureSpec.EXACTLY)
			);
			all.layout(0, 0, all.getWidth(), all.getHeight());
			shot(all, n + (i + 1));
		}
		a.show(3);
		a.onBackPressed();
		Assert.assertEquals(n.contains("open"), a.isFinishing());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void app() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("theme", "custom").commit();
		tabs("app");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void appOpen() throws Exception {
		tabs("appopen");
	}

	@Test
	public void backup() throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		SharedPreferences p = Store.prefs(c);
		p.edit()
			.putInt("round", 20)
			.putBoolean("bar", false)
			.putString("mine", "a = b\n")
			.putString("back", "image")
			.commit();
		String s = Backup.write(c);
		Assert.assertFalse(s.contains("\"back\""));
		p.edit().putInt("round", 3).putInt("space", 9).commit();
		Backup.read(c, s);
		Assert.assertEquals(20, p.getInt("round", 0));
		Assert.assertFalse(p.getBoolean("bar", true));
		Assert.assertFalse(p.contains("space"));
		Assert.assertEquals("image", p.getString("back", ""));
		p.edit().putInt("round", 4).commit();
		try {
			Backup.read(c, s.replace("\"texts\": {", "\"texts\": {\"layout\":\"nope\","));
			Assert.fail();
		} catch (org.json.JSONException e) {}
		Assert.assertEquals(4, p.getInt("round", 0));
	}

	/** Another application cannot bring the settings down with a page that does not exist. */
	@Test
	public void unknownPage() {
		for (int page : new int[] { 99, -7, Integer.MIN_VALUE })
			Robolectric.buildActivity(Reglages.class, new android.content.Intent().putExtra(Reglages.PAGE, page)).setup();
	}

	/** The picture of the keyboard, once asked for, leaves while the real one is open. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void onePicture() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putBoolean(Reglages.PREVIEW, true).commit();
		Reglages a = page();
		a.show(Reglages.SHAPE);
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("frame");
		f.setAccessible(true);
		View picture = (View) f.get(a),
			root = (View) picture.getParent();
		Assert.assertEquals(View.VISIBLE, picture.getVisibility());
		for (boolean open : new boolean[] { true, false }) {
			root.dispatchApplyWindowInsets(
				new android.view.WindowInsets.Builder().setVisible(android.view.WindowInsets.Type.ime(), open).build()
			);
			Assert.assertEquals(open ? View.GONE : View.VISIBLE, picture.getVisibility());
			a.show(Reglages.SHAPE);
			Assert.assertEquals(open ? View.GONE : View.VISIBLE, picture.getVisibility());
		}
	}

	/** One application has its layout and fewer aids; the others keep theirs, and the settings list both. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void applicationApart() throws Exception {
		start(1170);
		ready();
		android.content.SharedPreferences p = Store.prefs(k);
		p.edit()
			.putString(PerApp.key("org.terminal", PerApp.LAYOUT), "qwerty")
			.putString(PerApp.key("org.terminal", PerApp.TIPS), "off")
			.putString(PerApp.key("org.terminal", PerApp.HOT), "off")
			.putString(PerApp.key("org.terminal", PerApp.CORRECT), "off")
			.commit();
		into("org.terminal");
		Assert.assertEquals("qwerty", ((Layout) g("layout")).id);
		write("bjr★ bonj");
		Assert.assertEquals("", bar());
		k.f.e.clear();
		write("qe bonjuor ");
		eq("qe bonjuor ");
		k.f.e.clear();
		into("org.mail");
		Assert.assertEquals("ergopti", ((Layout) g("layout")).id);
		write("qe bjr★ bonjuor ");
		eq("que bonjour bonjour ");
		Assert.assertEquals("org.mail", PerApp.seen(p).get(0));
		Assert.assertEquals("org.terminal", PerApp.seen(p).get(1));
		Assert.assertFalse("Which applications are used stays here", Backup.write(k).contains("\"apps\""));
		Reglages a = page();
		a.show(Reglages.APPS);
		settle();
		shot(a.getWindow().getDecorView(), "apps");
		View row = says(a.getWindow().getDecorView(), "org.terminal");
		while (!row.isClickable()) row = (View) row.getParent();
		row.performClick();
		settle();
		shot(a.getWindow().getDecorView(), "apps_one");
		press(a.getWindow().getDecorView(), "Remettre comme partout");
		Assert.assertFalse(PerApp.set(p, "org.terminal"));
	}

	private void into(String app) {
		k.i.packageName = app;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
	}

	/** What is written in a card never touches its edge, whatever the lines of the menu are made of. */
	@Test
	public void nothingTouchesTheEdgeOfACard() throws Exception {
		Reglages a = Robolectric.buildActivity(Reglages.class).setup().get();
		android.view.View all = a.getWindow().getDecorView();
		float dp = a.getResources().getDisplayMetrics().density;
		all.measure(
			android.view.View.MeasureSpec.makeMeasureSpec((int) (390 * dp), android.view.View.MeasureSpec.EXACTLY),
			android.view.View.MeasureSpec.makeMeasureSpec((int) (900 * dp), android.view.View.MeasureSpec.EXACTLY)
		);
		all.layout(0, 0, all.getMeasuredWidth(), all.getMeasuredHeight());
		java.util.ArrayList<android.view.View> found = new java.util.ArrayList<android.view.View>();
		all.findViewsWithText(found, "Proposer les captures", android.view.View.FIND_VIEWS_WITH_TEXT);
		all.findViewsWithText(found, "Langues et claviers", android.view.View.FIND_VIEWS_WITH_TEXT);
		Assert.assertEquals(2, found.size());
		for (android.view.View t : found) {
			int left = 0;
			android.view.View v = t;
			while (!v.getClipToOutline()) {
				left += v.getLeft();
				v = (android.view.View) v.getParent();
			}
			Assert.assertTrue(((android.widget.TextView) t).getText() + ": " + left, left >= 16 * dp);
		}
	}
}

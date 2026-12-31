package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The search of GIFs and what its sites answer. */
public class GifsTest extends Bench {

	/** Answers of the sites, in the forms their documentation gives. */
	private static final String GIPHY =
			"{\"data\":[{\"title\":\"Eddy Malou\",\"url\":\"https://giphy.com/gifs/x\",\"images\":{\"original\":{\"url\":\"https://media.giphy.com/o.gif?cid=1\",\"width\":\"480\"},\"fixed_height_small\":{\"url\":\"https://media.giphy.com/s.gif\",\"width\":\"200\"},\"original_still\":{\"url\":\"https://media.giphy.com/still.png\",\"width\":\"220\"}}}]}",
		KLIPY =
			"{\"result\":true,\"data\":{\"data\":[{\"title\":\"chat\",\"file\":{\"hd\":{\"gif\":{\"url\":\"https://static.klipy.com/hd.gif\",\"width\":498}},\"sm\":{\"gif\":{\"url\":\"https://static.klipy.com/sm.gif\",\"width\":220},\"mp4\":{\"url\":\"https://static.klipy.com/sm.mp4\",\"width\":220}}}}],\"has_next\":false}}",
		IMGFLIP =
			"{\"success\":true,\"data\":{\"memes\":[{\"id\":\"1\",\"name\":\"Drake Hotline Bling\",\"url\":\"https://i.imgflip.com/30b1gx.jpg\",\"width\":1200},{\"id\":\"2\",\"name\":\"Distracted Boyfriend\",\"url\":\"https://i.imgflip.com/1ur9b0.jpg\",\"width\":1200}]}}";

	@Test
	public void gifAnswers() throws Exception {
		Web.Item g = Web.parse(GIPHY).get(0);
		Assert.assertEquals("Eddy Malou", g.title);
		Assert.assertEquals("https://media.giphy.com/s.gif", g.preview);
		Assert.assertEquals("https://media.giphy.com/o.gif?cid=1", g.full);
		Web.Item l = Web.parse(KLIPY).get(0);
		Assert.assertEquals("https://static.klipy.com/sm.gif", l.preview);
		Assert.assertEquals("https://static.klipy.com/hd.gif", l.full);
		Assert.assertEquals(2, Web.parse(IMGFLIP).size());
		for (String s : new String[] { "", "[]", "{}", "{\"data\":3}", "{\"data\":{\"x\":1}}" })
			try {
				Web.parse(s);
				Assert.fail(s);
			} catch (java.io.IOException e) {
				Assert.assertNotNull(e);
			}
		Assert.assertEquals("Eddy Malou", Web.asked("Tu connais ? Eddy Malou"));
		Assert.assertEquals("la famille en or", Web.asked("j'adore la famille en or "));
		Assert.assertEquals("", Web.asked("Fini. "));
	}

	/** A key is tried when it is given, with no word of the user; what the site says is told in plain words. */
	@Test
	public void keysAreTried() throws Exception {
		final Reglages a = page();
		Store.prefs(a)
			.edit()
			.putString(Web.KEY + "giphy", "abc")
			.commit();
		final int[] code = { 200 };
		final String[] asked = { "" };
		Web.net = (address, most) -> {
			asked[0] = address;
			if (code[0] == 0) throw new java.io.IOException("no network");
			if (code[0] != 200) throw new Web.Refused(code[0]);
			return GIPHY.getBytes("UTF-8");
		};
		int[] codes = { 200, 401, 403, 429, 503, 0 };
		String[] said = {
			"GIPHY accepte cette clé",
			"GIPHY refuse cette clé : à vérifier sur son site",
			"GIPHY refuse cette clé : à vérifier sur son site",
			"GIPHY accepte cette clé, mais limite les recherches pour l’instant",
			"GIPHY ne répond pas : clé gardée, à essayer plus tard",
			"GIPHY ne répond pas : clé gardée, à essayer plus tard",
		};
		for (int i = 0; i < codes.length; i++) {
			code[0] = codes[i];
			Assert.assertEquals(said[i], GifKeys.tried(a, Web.Source.GIPHY));
		}
		Assert.assertTrue(asked[0], asked[0].contains("/trending?") && asked[0].contains("api_key=abc"));
		GifKeys.check(a, new Ui(a), Web.Source.GIPHY);
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("key")) t.join();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(said[5], ShadowToast.getTextOfLatestToast());
	}

	/** A key taken out is not asked of the site: there is nothing to try. */
	@Test
	public void keyTakenOut() throws Exception {
		Reglages a = page();
		Store.prefs(a)
			.edit()
			.putString(Web.KEY + "giphy", "")
			.commit();
		Web.net = (address, most) -> {
			throw new AssertionError("asked " + address);
		};
		java.lang.reflect.Method key = Reglages.class.getDeclaredMethod("key", Web.Source.class);
		key.setAccessible(true);
		key.invoke(a, Web.Source.GIPHY);
		((android.app.AlertDialog) ShadowDialog.getLatestDialog())
			.getButton(DialogInterface.BUTTON_POSITIVE)
			.performClick();
		ShadowLooper.idleMainLooper();
		for (Thread t : Thread.getAllStackTraces().keySet()) Assert.assertNotEquals("key", t.getName());
		Assert.assertFalse(Web.Source.GIPHY.ready(Store.prefs(a)));
	}

	/** An answer that comes after the one of a newer search changes nothing. */
	@Test
	public void anOlderAnswerIsDropped() throws Exception {
		start(1170);
		ready();
		final java.util.concurrent.CountDownLatch slow = new java.util.concurrent.CountDownLatch(1);
		Web.Net before = Web.net;
		Web.net = (address, most) -> {
			try {
				if (address.contains("q=ancien")) slow.await();
			} catch (InterruptedException e) {
				throw new IOException(e);
			}
			return "{\"data\":[]}".getBytes("UTF-8");
		};
		try {
			Store.prefs(k)
				.edit()
				.putBoolean(Web.ON, true)
				.putString(Web.KEY + "giphy", "secret")
				.putString(Web.SOURCE, "GIPHY")
				.commit();
			ShadowLooper.idleMainLooper();
			after("ancien");
			k.tool(9);
			Gifs page = (Gifs) fr.getChildAt(2);
			TextView state = (TextView) org.robolectric.util.ReflectionHelpers.getField(page, "state");
			state.performClick();
			((PageInput) org.robolectric.util.ReflectionHelpers.getField(page, "search")).set("nouveau");
			Runnable asking = (Runnable) org.robolectric.util.ReflectionHelpers.getField(page, "asking");
			asking.run();
			for (int i = 0; i < 400 && !state.getText().toString().startsWith("Rien"); i++) {
				Thread.sleep(25);
				ShadowLooper.idleMainLooper();
			}
			String said = state.getText().toString();
			Assert.assertTrue(said, said.startsWith("Rien pour « nouveau »"));
			slow.countDown();
			java.util.concurrent.ExecutorService work =
				(java.util.concurrent.ExecutorService) org.robolectric.util.ReflectionHelpers.getField(page, "work");
			work.shutdown();
			Assert.assertTrue(work.awaitTermination(10, java.util.concurrent.TimeUnit.SECONDS));
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(said, state.getText().toString());
		} finally {
			slow.countDown();
			Web.net = before;
		}
	}

	/** Nothing goes on the Internet before the option is on and the page is opened. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void gifs() throws Exception {
		start(1170);
		ready();
		final java.util.List<String> read = java.util.Collections.synchronizedList(new java.util.ArrayList<String>());
		final java.io.ByteArrayOutputStream png = new java.io.ByteArrayOutputStream();
		Bitmap art = Bitmap.createBitmap(220, 160, Bitmap.Config.ARGB_8888);
		art.eraseColor(0xffcc5533);
		art.compress(Bitmap.CompressFormat.PNG, 100, png);
		Web.Net before = Web.net;
		Web.net = new Web.Net() {
			public byte[] read(String a, int most) throws java.io.IOException {
				read.add(a);
				if (a.contains("giphy.com/v1")) return GIPHY.getBytes("UTF-8");
				if (a.contains("get_memes")) return IMGFLIP.getBytes("UTF-8");
				return png.toByteArray();
			}
		};
		try {
			after("Eddy Malou");
			lay();
			Assert.assertTrue(((RectF) g("gifBox")).isEmpty());
			k.tool(9);
			Assert.assertEquals(2, fr.getChildCount());
			Assert.assertTrue(read.isEmpty());

			Store.prefs(k)
				.edit()
				.putBoolean(Web.ON, true)
				.putString(Web.KEY + "giphy", "secret")
				.commit();
			ShadowLooper.idleMainLooper();
			after("le chat ");
			lay();
			shot(fr, "gif_bar");
			Assert.assertFalse(((RectF) g("gifBox")).isEmpty());
			Assert.assertTrue(((RectF) g("gifBox")).right <= ((RectF) g("emojiBox")).centerX());
			Assert.assertTrue(read.isEmpty());
			after("Eddy Malou");
			k.tool(9);
			java.lang.reflect.Field state = Gifs.class.getDeclaredField("state");
			state.setAccessible(true);
			((View) state.get(fr.getChildAt(2))).performClick();
			for (int i = 0; i < 40 && read.size() < 2; i++) {
				Thread.sleep(25);
				settle();
			}
			Assert.assertTrue(read.get(0), read.get(0).contains("giphy") && read.get(0).contains("q=Eddy+Malou"));
			Thread.sleep(200);
			settle();
			shot(fr, "gifs");
			Assert.assertTrue(fr.getChildAt(2) instanceof Gifs);
			k.close();

			// A password is never searched.
			read.clear();
			field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
			k.f.e.append("motdepasse");
			k.tool(9);
			for (int i = 0; i < 40 && read.isEmpty(); i++) Thread.sleep(25);
			for (String a : read) Assert.assertFalse(a, a.contains("motdepasse"));
		} finally {
			Web.net = before;
		}
	}
}

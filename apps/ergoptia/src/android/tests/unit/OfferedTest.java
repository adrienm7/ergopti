package keyboard;

import android.content.*;
import android.graphics.Bitmap;
import android.view.inputmethod.EditorInfo;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** What was copied last stays offered until it is used, refused, replaced or too old, whatever closes the keyboard. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OfferedTest extends Bench {

	private static final String SHOT = "Copier la capture",
		REFUSE = "Ne plus proposer";
	private static final long MINUTE = 60000;

	private final ClipTimes.Clock real = ClipTimes.clock;
	private long now = System.currentTimeMillis();
	private MediaTest.Photos photos;

	@Before
	public void clock() {
		ClipTimes.clock = () -> now;
	}

	@After
	public void realClock() {
		ClipTimes.clock = real;
	}

	private void phone() throws Exception {
		photos = Robolectric.buildContentProvider(MediaTest.Photos.class).create("media").get();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		start(1170);
		ready();
		looked();
	}

	/** Until the thread of the photos has done all it was given. */
	private void looked() throws Exception {
		java.lang.reflect.Field work = Captures.class.getDeclaredField("work");
		work.setAccessible(true);
		((java.util.concurrent.ExecutorService) work.get(f(k, "captures"))).submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
	}

	private void readable(long id) {
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, o);
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			MediaTest.photo(id),
			new ByteArrayInputStream(o.toByteArray())
		);
	}

	private void taken(long id) {
		photos.all.add(0, new Object[] { id, "/Screenshots/" + id + ".png", "image/png", now / 1000 });
	}

	private void close() {
		k.onFinishInputView(false);
	}

	private void open() throws Exception {
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		looked();
	}

	private Tip offer(String label) {
		for (Tip t : v.tips) if (t.label.equals(label)) return t;
		return null;
	}

	private void shot() throws Exception {
		phone();
		readable(1);
		taken(1);
		now += 1000;
		close();
		open();
		Assert.assertNotNull(offer(SHOT));
	}

	/** Seen on a tablet: the screenshot was gone once the keyboard was opened again some minutes later. */
	@Test
	public void reopenedFourMinutesLater() throws Exception {
		shot();
		close();
		now += 4 * MINUTE;
		open();
		Assert.assertNotNull("still offered", offer(SHOT));
		close();
		now += 6 * MINUTE;
		open();
		Assert.assertNull("too old", offer(SHOT));
	}

	@Test
	public void afterTheProcessEnded() throws Exception {
		shot();
		k.onDestroy();
		now += 4 * MINUTE;
		start(1170);
		ready();
		readable(1);
		open();
		Assert.assertNotNull(offer(SHOT));
	}

	@Test
	public void afterARotation() throws Exception {
		shot();
		now += 4 * MINUTE;
		RuntimeEnvironment.setQualifiers("+land");
		k.onConfigurationChanged(k.getResources().getConfiguration());
		open();
		Assert.assertNotNull(offer(SHOT));
	}

	@Test
	public void inAnotherApplication() throws Exception {
		shot();
		close();
		now += 4 * MINUTE;
		k.i = new EditorInfo();
		k.i.packageName = "org.other";
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT;
		open();
		Assert.assertNotNull(offer(SHOT));
	}

	@Test
	public void smallWhileTyping() throws Exception {
		shot();
		Assert.assertFalse(offer(SHOT).small);
		Assert.assertNotNull(offer(REFUSE));
		lay();
		shot(fr, "capture_bar");
		List<?> boxes = (List<?>) g("tipBoxes");
		android.graphics.RectF cross = (android.graphics.RectF) boxes.get(1);
		Assert.assertTrue("wide enough for a finger", cross.width() >= Shared.Tuning.BAR_BUTTON * 3);
		k.value("a");
		Assert.assertTrue(offer(SHOT).small);
		Assert.assertSame("after the words", offer(SHOT), v.tips.get(v.tips.size() - 1));
		Assert.assertNull(offer(REFUSE));
		k.back();
		Assert.assertFalse("the field is empty again", offer(SHOT).small);
	}

	@Test
	public void refused() throws Exception {
		shot();
		offer(REFUSE).run();
		Assert.assertNull(offer(SHOT));
		close();
		open();
		Assert.assertNull(offer(SHOT));
		k.onDestroy();
		start(1170);
		ready();
		readable(1);
		open();
		Assert.assertNull("not even after a new start", offer(SHOT));
	}

	/** A newer one still being written leaves the one before in the bar, and takes its place once it can be read. */
	@Test
	public void oneStillBeingWritten() throws Exception {
		shot();
		now += MINUTE;
		taken(2);
		open();
		Captures c = (Captures) f(k, "captures");
		Assert.assertEquals(MediaTest.photo(1), c.uri);
		readable(2);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		looked();
		Assert.assertEquals(MediaTest.photo(2), c.uri);
		Assert.assertNotNull(offer(SHOT));
	}

	/** One that never can be read is asked for some times, and no more. */
	@Test
	public void oneNeverWritten() throws Exception {
		phone();
		taken(1);
		open();
		for (int i = 0; i < 2 * Shared.Tuning.CLIPS_CAPTURE_TRIES; i++) {
			ShadowLooper.idleMainLooper(Shared.Tuning.CLIPS_CAPTURE_RETRY_MS, java.util.concurrent.TimeUnit.MILLISECONDS);
			looked();
		}
		int asked = photos.asked;
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.MINUTES);
		looked();
		Assert.assertEquals("asked no more", asked, photos.asked);
		Assert.assertNull(offer(SHOT));
	}

	/** The keyboard closed while a picture was read: it is asked for again at the next opening alone. */
	@Test
	public void closedMeanwhile() throws Exception {
		phone();
		taken(1);
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		((Captures) f(k, "captures")).stop();
		looked();
		int asked = photos.asked;
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.MINUTES);
		looked();
		Assert.assertEquals(asked, photos.asked);
	}

	/** The end of a text, its start and a field that is gone: small in each, unless nothing is written there. */
	@Test
	public void aroundTheCursor() throws Exception {
		shot();
		k.value("a");
		lay();
		shot(fr, "capture_small");
		java.lang.reflect.Method said = KeyboardView.class.getDeclaredMethod("spoken", Tip.class);
		said.setAccessible(true);
		Assert.assertEquals("a drawing alone is a button", SHOT, said.invoke(null, offer(SHOT)));
		k.f.setSelection(0, 0);
		k.captured();
		Assert.assertTrue(offer(SHOT).small);
		k.f = null;
		k.captured();
		Assert.assertTrue(offer(SHOT).small);
	}

	/** The page opens all the same when the capture was deleted meanwhile. */
	@Test
	public void deletedMeanwhile() throws Exception {
		shot();
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(MediaTest.photo(1), () -> {
			throw new IllegalStateException("deleted");
		});
		k.clips();
		looked();
		Assert.assertEquals(0, ((Clips) f(k, "clips")).all.size());
	}

	@Test
	public void thePermissionTakenBack() throws Exception {
		shot();
		close();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).denyPermissions(Captures.PERMISSION);
		open();
		Assert.assertNull(offer(SHOT));
	}

	/** One thing at a time: the last one, a screenshot or a copy. */
	@Test
	public void aCopyTakesItsPlace() throws Exception {
		shot();
		now += MINUTE;
		((Clips) f(k, "clips")).add("un texte");
		k.captured();
		Assert.assertNull(offer(SHOT));
		Assert.assertNotNull(offer("un texte"));
		now += 4 * MINUTE;
		k.onDestroy();
		start(1170);
		ready();
		open();
		Assert.assertNotNull("a copied text too, after a new start", offer("un texte"));
		k.value("a");
		Assert.assertTrue(offer("un texte").small);
		offer("un texte").run();
		k.back();
		close();
		open();
		Assert.assertNull("used", offer("un texte"));
	}

	/** The page of the clipboard has it first, once, and it stays offered. */
	@Test
	public void onThePageOfTheClipboard() throws Exception {
		shot();
		Clips c = (Clips) f(k, "clips");
		for (int i = 0; i < 2; i++) {
			readable(1);
			k.clips();
			looked();
			Assert.assertEquals(1, c.all.size());
			Assert.assertTrue(c.all.get(0).picture.startsWith("capture-"));
			org.robolectric.util.ReflectionHelpers.callInstanceMethod(Clavier.class, k, "closeList");
			open();
			Assert.assertNotNull(offer(SHOT));
		}
		readable(1);
		offer(SHOT).run();
		looked();
		Assert.assertEquals("used, it is kept once", 1, c.all.size());
	}

	@Test
	public void theSharedCases() throws Exception {
		phone();
		File file = new File(System.getProperty("ergopti.touch"), "offered.cases.json");
		JSONArray cases = new JSONObject(new String(Files.readAllBytes(file.toPath()), "UTF-8")).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 10);
		SharedPreferences p = Store.prefs(k);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject one = cases.getJSONObject(i);
			long at = now - (long) (one.getDouble("age") * MINUTE);
			p.edit().putInt(Offered.MINUTES, one.getInt("keeps")).putLong(Offered.UNTIL, 0).commit();
			if (one.optBoolean("closed")) Offered.close(p, at);
			Offered.Form form = Offered.form(
				Offered.lives(p, at, one.optBoolean("sensitive")),
				one.optBoolean("begun"),
				one.optBoolean("empty", true)
			);
			Assert.assertEquals(one.toString(), one.getString("shown"), form.name().toLowerCase(Locale.ROOT));
		}
	}
}

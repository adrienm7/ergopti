package keyboard;

import android.media.AudioManager;
import android.text.InputType;
import android.view.MotionEvent;
import java.io.File;
import java.nio.file.Files;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** What stands in the place of the letters when a finger asks for the keyboard. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OpensTest extends Bench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT;

	private void with(String panel) throws Exception {
		start(1170);
		ready();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		android.content.pm.ResolveInfo i = new android.content.pm.ResolveInfo();
		Shadows.shadowOf(k.getPackageManager()).addResolveInfoForIntent(
			new android.content.Intent(android.speech.RecognitionService.SERVICE_INTERFACE),
			i
		);
		Store.prefs(k).edit().putString(Opens.WITH, panel).putString("dictation", Dictee.SYSTEM).commit();
		k.onFinishInputView(true);
		later();
	}

	private void later() {
		android.os.SystemClock.setCurrentTimeMillis(android.os.SystemClock.uptimeMillis() + 60000);
	}

	private void open(int type) {
		k.i.inputType = type;
		k.i.packageName = "org.other";
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
	}

	private boolean listens() throws Exception {
		return ((Dictee) f(k, "dictee")).on();
	}

	@Test
	public void theSharedCases() throws Exception {
		File file = new File(System.getProperty("ergopti.touch"), "opening.cases.json");
		JSONArray cases = new JSONObject(new String(Files.readAllBytes(file.toPath()), "UTF-8")).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 15);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject one = cases.getJSONObject(i);
			Opens.Moment m = new Opens.Moment();
			m.untouched = one.optBoolean("untouched");
			m.other = one.optBoolean("other");
			m.keyboard = one.optBoolean("keyboard");
			m.again = one.optBoolean("again");
			m.busy = one.optBoolean("busy");
			m.refused = one.optBoolean("refused");
			String opens = Opens.panel(one.getString("chosen"), one.optString("last", Opens.LETTERS), m);
			Assert.assertEquals(one.toString(), one.getString("opens"), opens);
		}
	}

	/** The touch is told before the keyboard comes, or just after; without one, the letters stay. */
	@Test
	public void onlyWhenTouched() throws Exception {
		with(Opens.EMOJIS);
		open(TEXT);
		Assert.assertNull("opened by the application", f(k, "list"));
		later();
		k.onUpdateEditorToolType(MotionEvent.TOOL_TYPE_FINGER);
		Assert.assertNull("the cursor was moved, long after", f(k, "list"));
		k.onFinishInputView(true);
		later();
		k.onUpdateEditorToolType(MotionEvent.TOOL_TYPE_FINGER);
		open(TEXT);
		Assert.assertTrue(f(k, "list") instanceof Emojis);
		k.onFinishInputView(true);
		later();
		open(TEXT);
		k.onViewClicked(false);
		Assert.assertTrue(f(k, "list") instanceof Emojis);
		k.close();
		k.onViewClicked(false);
		Assert.assertNull("closed by the user, it stays so", f(k, "list"));
	}

	/** Something typed before Android tells of the touch: the letters stay. */
	@Test
	public void typedAlready() throws Exception {
		with(Opens.EMOJIS);
		open(TEXT);
		k.value("a");
		k.onViewClicked(false);
		Assert.assertNull(f(k, "list"));
	}

	@Test
	public void backInTheSameField() throws Exception {
		with(Opens.CLIPS);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertTrue(f(k, "list") instanceof ClipPage);
		k.onFinishInputView(true);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertNull(f(k, "list"));
		k.onViewClicked(false);
		open(TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		Assert.assertTrue("another field", f(k, "list") instanceof ClipPage);
	}

	@Test
	public void neverInOtherFields() throws Exception {
		with(Opens.EMOJIS);
		int[] types = {
			TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
			InputType.TYPE_CLASS_NUMBER,
			TEXT | InputType.TYPE_TEXT_VARIATION_URI,
			TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,
		};
		for (int type : types) {
			later();
			k.onViewClicked(false);
			open(type);
			Assert.assertNull("type " + type, f(k, "list"));
			k.onFinishInputView(true);
		}
		k.i.packageName = k.getPackageName();
		k.i.inputType = TEXT;
		k.onViewClicked(false);
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertNull("the search of our settings", f(k, "list"));
	}

	/** The voice is written, and the first key stops it at once: neither a word nor the letter is lost. */
	@Test
	public void listensUntilAKey() throws Exception {
		with(Opens.DICTATION);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertTrue(listens());
		k.value("a");
		Assert.assertFalse("before a word was heard", listens());
		eq("a");
		k.voice();
		k.heard("bonjour", false);
		k.value("b");
		Assert.assertFalse(listens());
		String text = k.f.e.toString();
		Assert.assertTrue(text, text.contains("onjour") && text.endsWith("b"));
		k.voice();
		k.back();
		Assert.assertFalse(listens());
		k.voice();
		k.enter();
		Assert.assertFalse(listens());
	}

	@Test
	public void notDuringACall() throws Exception {
		with(Opens.DICTATION);
		AudioManager a = (AudioManager) k.getSystemService(android.content.Context.AUDIO_SERVICE);
		a.setMode(AudioManager.MODE_IN_COMMUNICATION);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertFalse(listens());
	}

	@Test
	public void notWhileAnotherListens() throws Exception {
		with(Opens.DICTATION);
		AudioManager a = (AudioManager) k.getSystemService(android.content.Context.AUDIO_SERVICE);
		ShadowAudioManager shadow = Shadows.shadowOf(a);
		shadow.setActiveRecordingConfigurations(
			java.util.Collections.singletonList(
				shadow.createActiveRecordingConfiguration(1, android.media.MediaRecorder.AudioSource.MIC, "org.recorder")
			),
			false
		);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertFalse(listens());
	}

	@Test
	public void notWithoutTheMicrophone() throws Exception {
		with(Opens.DICTATION);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).denyPermissions(Dictee.PERMISSION);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertFalse(listens());
		Assert.assertNull(
			"nothing is asked over the text",
			Shadows.shadowOf(RuntimeEnvironment.getApplication()).getNextStartedActivity()
		);
	}

	/** The application begins the same field again, as some do at each word: a page that was closed stays so. */
	@Test
	public void theSameFieldBegunAgain() throws Exception {
		with(Opens.EMOJIS);
		k.onViewClicked(false);
		open(TEXT);
		k.close();
		k.onStartInputView(k.i, true);
		k.onViewClicked(false);
		Assert.assertNull(f(k, "list"));
	}

	/** One application has its own choice, and the last panel is the one a button opened. */
	@Test
	public void oneApplicationAndTheLast() throws Exception {
		with(Opens.LETTERS);
		k.emojis();
		k.close();
		k.onFinishInputView(true);
		later();
		Store.prefs(k).edit().putString(PerApp.key("org.other", PerApp.OPEN), "last").commit();
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertTrue(f(k, "list") instanceof Emojis);
	}

	/** Held, a button of a panel offers to begin there; a tap opens it once the finger leaves. */
	@Test
	public void aButtonHeld() throws Exception {
		with(Opens.LETTERS);
		open(TEXT);
		k.starts(Opens.CLIPS);
		Assert.assertEquals(Shared.Texts.OPENING_ALWAYS, v.tips.get(0).label);
		v.tips.get(1).run();
		Assert.assertEquals(Opens.LETTERS, Store.prefs(k).getString(Opens.WITH, ""));
		k.starts(Opens.CLIPS);
		v.tips.get(0).run();
		Assert.assertEquals(Opens.CLIPS, Store.prefs(k).getString(Opens.WITH, ""));
		Assert.assertEquals(Shared.Texts.OPENING_CHOSEN, v.tips.get(0).label);
	}

	private android.graphics.RectF button(int tool) throws Exception {
		v.shownTools = true;
		lay();
		shot(fr, "opens");
		int at = ((java.util.List<?>) g("tools")).indexOf(tool);
		return (android.graphics.RectF) ((java.util.List<?>) g("toolBoxes")).get(at);
	}

	/** The microphone listens once the finger leaves, and a second tap ends it instead of beginning again. */
	@Test
	public void theMicrophoneOfTheBar() throws Exception {
		with(Opens.LETTERS);
		Store.prefs(k)
			.edit()
			.putBoolean("tool" + KeyboardView.VOICE_TOOL, true)
			.commit();
		open(TEXT);
		press(MotionEvent.ACTION_DOWN, button(KeyboardView.VOICE_TOOL));
		Assert.assertFalse(listens());
		press(MotionEvent.ACTION_UP, button(KeyboardView.VOICE_TOOL));
		Assert.assertTrue(listens());
		android.graphics.RectF again = button(KeyboardView.VOICE_TOOL);
		press(MotionEvent.ACTION_DOWN, again);
		press(MotionEvent.ACTION_UP, again);
		Assert.assertEquals("it only waits for the last words", true, ended());
	}

	@Test
	public void theEmojisHeld() throws Exception {
		with(Opens.LETTERS);
		open(TEXT);
		android.graphics.RectF r = button(KeyboardView.EMOJI_TOOL);
		press(MotionEvent.ACTION_DOWN, r);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		press(MotionEvent.ACTION_UP, r);
		Assert.assertNull("held, it opens nothing", f(k, "list"));
		Assert.assertEquals(Shared.Texts.OPENING_ALWAYS, v.tips.get(0).label);
		k.value("a");
		Assert.assertNotEquals(
			"the next key is an answer",
			Shared.Texts.OPENING_ALWAYS,
			v.tips.isEmpty() ? "" : v.tips.get(0).label
		);
	}

	private boolean ended() throws Exception {
		java.lang.reflect.Field e = Dictee.class.getDeclaredField("ends");
		e.setAccessible(true);
		return e.getBoolean(f(k, "dictee"));
	}

	/** What a screen reader says of the field is not dictated: the microphone waits, and a key comes first. */
	@Test
	public void afterTheScreenReader() throws Exception {
		with(Opens.DICTATION);
		android.view.accessibility.AccessibilityManager a =
			(android.view.accessibility.AccessibilityManager) k.getSystemService(
				android.content.Context.ACCESSIBILITY_SERVICE
			);
		Shadows.shadowOf(a).setTouchExplorationEnabled(true);
		k.onViewClicked(false);
		open(TEXT);
		Assert.assertFalse(listens());
		ShadowLooper.idleMainLooper(Shared.Tuning.OPENING_READ_MS + 100, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertTrue(listens());
		// A page the user opened meanwhile stays, and the microphone they touched themselves goes on.
		for (Runnable first : new Runnable[] { k::emojis, k::voice }) {
			k.onFinishInputView(true);
			later();
			k.onViewClicked(false);
			open(TEXT);
			first.run();
			Object page = f(k, "list");
			boolean on = listens();
			ShadowLooper.idleMainLooper(Shared.Tuning.OPENING_READ_MS + 100, java.util.concurrent.TimeUnit.MILLISECONDS);
			Assert.assertSame(page, f(k, "list"));
			Assert.assertEquals(on, listens());
			k.close();
		}
		k.onFinishInputView(true);
		later();
		k.onViewClicked(false);
		open(TEXT);
		k.value("a");
		ShadowLooper.idleMainLooper(Shared.Tuning.OPENING_READ_MS + 100, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertFalse("a key came first", listens());
	}

	@Test
	public void messagesFirst() throws Exception {
		start(1170);
		for (String app : new String[] { "org.notes", "org.chat" }) {
			android.content.pm.PackageInfo i = new android.content.pm.PackageInfo();
			i.packageName = app;
			i.applicationInfo = new android.content.pm.ApplicationInfo();
			i.applicationInfo.packageName = app;
			i.applicationInfo.category = app.equals("org.chat")
				? android.content.pm.ApplicationInfo.CATEGORY_SOCIAL
				: android.content.pm.ApplicationInfo.CATEGORY_UNDEFINED;
			Shadows.shadowOf(k.getPackageManager()).installPackage(i);
		}
		Assert.assertEquals(
			java.util.Arrays.asList("org.chat", "org.notes", "org.gone"),
			ClipApps.social(k, java.util.Arrays.asList("org.notes", "org.chat", "org.gone"))
		);
	}

	/** The settings: the choice of one application, and the microphone asked once with the choice of the dictation. */
	@Test
	public void theMicrophoneIsAskedWithTheChoice() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString(Opens.WITH, Opens.DICTATION).commit();
		Reglages page = page();
		page.show(Reglages.TYPING);
		Assert.assertArrayEquals(
			new String[] { Dictee.PERMISSION },
			Shadows.shadowOf(page).getLastRequestedPermission().requestedPermissions
		);
		page.show(Reglages.TYPING);
		allow(page);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		allow(page);
		page.show(Reglages.TYPING);
		Assert.assertNull("nothing left to allow", says(page.getWindow().getDecorView(), "À autoriser"));
		((KeyboardView.Host) page).starts(Opens.EMOJIS);
	}

	/** Touches the row of the microphone. */
	private void allow(Reglages page) {
		android.view.View row = says(page.getWindow().getDecorView(), "À autoriser");
		while (!row.hasOnClickListeners()) row = (android.view.View) row.getParent();
		row.performClick();
	}
}

package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Vibrator;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.TextView;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowDialog;
import org.robolectric.shadows.ShadowMediaMetadataRetriever;
import org.robolectric.shadows.ShadowToast;
import org.robolectric.shadows.ShadowVibrator;
import org.robolectric.shadows.util.DataSource;

/** The styles, the choice of each event, the user's own vibrations and the file of a style, as a finger uses them. */
public class FeelRowsTest extends Options {

	private void on() {
		open(1170);
		motor().setHasAmplitudeControl(true);
	}

	private ShadowVibrator motor() {
		return Shadows.shadowOf((Vibrator) k.getSystemService(Context.VIBRATOR_SERVICE));
	}

	/** The line of the page, or of the window in front, that begins so. */
	private View line(View root, String begins) {
		for (View w : pressed(root)) if (words(w).startsWith(begins)) return w;
		throw new AssertionError("no " + begins);
	}

	/** The window in front: one that is closed leaves the one behind. */
	private AlertDialog front() {
		AlertDialog last = null;
		for (Dialog d : ShadowDialog.getShownDialogs())
			if (d.isShowing() && d instanceof AlertDialog) last = (AlertDialog) d;
		return last;
	}

	private View window() {
		return front().getWindow().getDecorView();
	}

	private void press(String begins) {
		line(window(), begins).performClick();
		settle(a);
	}

	private void close() {
		front().getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle(a);
	}

	private Map<String, Object> family() {
		return FeelStyle.now(p);
	}

	/** Every setting a ready-made style says is one that is known, and one press brings back what was there. */
	@Test
	public void styles() throws Exception {
		on();
		p.edit().putInt(Feel.VOLUME, 35).putString(Feel.PATTERNS, "{\"own_1\":\"33,0,50|Le mien\"}").commit();
		Map<String, Object> before = family();
		for (int i = 0; i < Shared.Feedback.STYLES_ID.length; i++) {
			for (Map.Entry<String, Object> e : FeelStyle.ready(i).entrySet()) {
				Assert.assertTrue(e.toString(), Known.takes(e.getKey(), e.getValue()));
				if (e.getKey().equals(Feel.FELT)) for (String v : Choices.read((String) e.getValue()).values())
					Assert.assertTrue(v, Rhythm.ready(v) != null || v.equals(Choices.NONE));
				if (e.getKey().equals(Feel.HEARD)) for (String v : Choices.read((String) e.getValue()).values())
					Assert.assertTrue(v, Sounds.exists(k, v));
			}
			press(Reglages.TYPING, Shared.Feedback.STYLES_NAME[i]);
			Map<String, Object> now = family();
			Assert.assertEquals("the own ones stay", before.get(Feel.PATTERNS), now.remove(Feel.PATTERNS));
			Assert.assertEquals(FeelStyle.ready(i), now);
			says(a.getWindow().getDecorView(), "Annuler").performClick();
			settle(a);
			Assert.assertEquals(before, family());
		}
	}

	/** A style only suggests its theme: the colors change when that line is pressed, those seen now alone, and come back. */
	@Test
	public void theThemeOfAStyle() throws Exception {
		on();
		int terminal = Arrays.asList(Shared.Feedback.STYLES_ID).indexOf("terminal");
		String offered = Shared.Texts.FEEDBACK_THEME.replace("{name}", Palette.named("terminal"));
		View root = a.getWindow().getDecorView();
		p.edit().putString("theme", "paper").putInt("cHot", 0xff123456).commit();
		press(Reglages.TYPING, Shared.Feedback.STYLES_NAME[terminal]);
		Assert.assertEquals("never changed unasked", "paper", p.getString("theme", ""));
		line(root, offered).performClick();
		settle(a);
		Assert.assertEquals("terminal", p.getString("theme", ""));
		Assert.assertFalse("with its own accent", p.contains("cHot"));
		Assert.assertNull("worn already", says(root, offered));
		says(root, "Annuler").performClick();
		settle(a);
		Assert.assertEquals("paper", p.getString("theme", ""));
		Assert.assertEquals(0xff123456, p.getInt("cHot", 0));
		p.edit().remove("cHot").commit();
		line(root, offered).performClick();
		settle(a);
		says(root, "Annuler").performClick();
		settle(a);
		Assert.assertFalse(p.contains("cHot"));
		press(Reglages.TYPING, Shared.Feedback.STYLES_NAME[0]);
		Assert.assertNull("a style without a theme", says(root, offered));
		press(Reglages.TYPING, Shared.Feedback.STYLES_NAME[terminal]);
		Assert.assertNotNull(says(root, offered));
		says(root, "Annuler").performClick();
		settle(a);
		Assert.assertNull("the style was taken back", says(root, offered));
	}

	/** At night the theme of the night gives way, and that of the day stays. */
	@Test
	@Config(qualifiers = "+night")
	public void theThemeOfAStyleAtNight() throws Exception {
		on();
		p.edit().putString("theme", "paper").putInt("cHot", 0xff123456).commit();
		Assert.assertEquals("no theme of the night yet", "theme", Palette.worn(k));
		p.edit().putString(Palette.NIGHT, "ocean").commit();
		int terminal = Arrays.asList(Shared.Feedback.STYLES_ID).indexOf("terminal");
		press(Reglages.TYPING, Shared.Feedback.STYLES_NAME[terminal]);
		line(
			a.getWindow().getDecorView(),
			Shared.Texts.FEEDBACK_THEME.replace("{name}", Palette.named("terminal"))
		).performClick();
		settle(a);
		Assert.assertEquals("terminal", p.getString(Palette.NIGHT, ""));
		Assert.assertEquals("paper", p.getString("theme", ""));
		Assert.assertEquals(0xff123456, p.getInt("cHot", 0));
		says(a.getWindow().getDecorView(), "Annuler").performClick();
		settle(a);
		Assert.assertEquals("ocean", p.getString(Palette.NIGHT, ""));
	}

	/** An event is found in its group, felt as soon as it is chosen, and heard. */
	@Test
	public void oneEvent() throws Exception {
		on();
		String name = Shared.Feedback.EVENTS_NAME[Shared.Happens.CORRECTION_MADE];
		press(Reglages.TYPING, "Mots et corrections");
		View root = a.getWindow().getDecorView();
		Assert.assertTrue(words(line(root, name)).contains("Vibration : Comme le groupe. Son : Comme le groupe"));
		line(root, name).performClick();
		settle(a);
		press("Vibration");
		press("Très long");
		Assert.assertEquals(320, motor().getPattern()[0]);
		Assert.assertEquals("very_long", Choices.read(p.getString(Feel.FELT, "")).get("correction_made"));
		close();
		press("Son");
		press("Étincelles");
		close();
		Assert.assertEquals("sparkle", Choices.read(p.getString(Feel.HEARD, "")).get("correction_made"));
		motor().getPattern()[0] = 0;
		press(Shared.Texts.FEEDBACK_TRY_NOW);
		Assert.assertEquals("tried as the keyboard gives it", 320, motor().getPattern()[0]);
		close();
		Assert.assertTrue(words(line(root, name)).contains("Vibration : Très long. Son : Étincelles"));
	}

	/** The main sound can be heard before it is chosen. */
	@Test
	public void theSoundOfTheKeys() throws Exception {
		on();
		p.edit().putBoolean(Feel.SOUND, true).commit();
		press(Reglages.TYPING, "Sons");
		find(window(), TextView.class, "Écouter : Piano").performClick();
		settle(a);
		Assert.assertEquals("not chosen yet", Shared.Defaults.SOUND_SET, p.getString(Feel.SET, Shared.Defaults.SOUND_SET));
		press("Piano");
		Assert.assertEquals("piano", p.getString(Feel.SET, ""));
	}

	private int shown() {
		int all = 0;
		for (String name : Shared.Feedback.VOICES_NAME) {
			View listens = find(window(), TextView.class, "Écouter : " + name);
			// The line holds what stands beside its name, which holds the button.
			View line = (View) listens.getParent().getParent().getParent();
			if (line.getVisibility() == View.VISIBLE) all++;
		}
		return all;
	}

	/** Among many sounds, one is found by its name or its family, by a mark, or at random. */
	@Test
	public void manySounds() throws Exception {
		on();
		p.edit().putBoolean(Feel.SOUND, true).commit();
		press(Reglages.TYPING, "Toutes les touches");
		press("Son");
		Assert.assertEquals("for an event, the signals too", Shared.Feedback.VOICES_ID.length, shown());
		EditText search = find(window(), EditText.class, Shared.Texts.FEEDBACK_SEARCH);
		search.setText("cèlesta");
		Assert.assertEquals(1, shown());
		search.setText("percussions");
		int family = 0;
		for (String f : Shared.Feedback.VOICES_FAMILY) if (f.equals("percussion")) family++;
		Assert.assertEquals("a whole family", family, shown());
		press(Shared.Texts.FEEDBACK_CHANCE);
		String chosen = Choices.read(p.getString(Feel.HEARD, "")).get(Choices.ALL);
		Assert.assertEquals(
			"one of those that are shown",
			"percussion",
			Shared.Feedback.VOICES_FAMILY[Arrays.asList(Shared.Feedback.VOICES_ID).indexOf(chosen)]
		);
		search.setText("rien de tel");
		Assert.assertEquals(0, shown());
		press(Shared.Texts.FEEDBACK_CHANCE);
		Assert.assertEquals("nothing to choose from", chosen, Choices.read(p.getString(Feel.HEARD, "")).get(Choices.ALL));
		search.setText("");
		View heart = find(window(), View.class, "Favori : Piano");
		heart.performClick();
		Assert.assertTrue(heart.isSelected());
		find(window(), View.class, "Favori : Harpe").performClick();
		find(window(), View.class, "Favori : Harpe").performClick();
		Assert.assertEquals("piano", p.getString(VoiceList.LIKED, ""));
		Assert.assertTrue(Known.takes(VoiceList.LIKED, "piano,harp"));
		press(Shared.Texts.FEEDBACK_FAVORITES);
		Assert.assertEquals(1, shown());
		press(Shared.Texts.FEEDBACK_EVERY_SOUND);
		Assert.assertEquals(Shared.Feedback.VOICES_ID.length, shown());
	}

	private void finger(View w, int action, long at) {
		MotionEvent e = MotionEvent.obtain(0, at, action, 5, 5, 0);
		w.dispatchTouchEvent(e);
		e.recycle();
	}

	/** A vibration is made by tapping it, changed with buttons alone, tried, named, kept, then deleted. */
	@Test
	public void myOwn() throws Exception {
		on();
		press(Reglages.TYPING, "Créer une vibration");
		View pad = says(window(), Shared.Texts.FEEDBACK_RECORD);
		finger(pad, MotionEvent.ACTION_DOWN, 1000);
		finger(pad, MotionEvent.ACTION_UP, 1100);
		finger(pad, MotionEvent.ACTION_DOWN, 1200);
		finger(pad, MotionEvent.ACTION_UP, 1230);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertArrayEquals(new long[] { 100, 100, 30 }, motor().getPattern());
		find(window(), TextView.class, "Plus : Durée").performClick();
		find(window(), TextView.class, "Moins : Force").performLongClick();
		press("Ajouter un trait");
		press("Retirer le trait 2");
		press(Shared.Texts.FEEDBACK_TRY_NOW);
		Assert.assertArrayEquals(new long[] { 105, 100, 30 }, motor().getPattern());
		EditText name = find(window(), EditText.class, Shared.Texts.FEEDBACK_NAME);
		name.setText("  ");
		close();
		Assert.assertTrue("a name is asked", front() != null);
		name.setText("Porte | 1");
		close();
		Map<String, String> own = Choices.read(p.getString(Feel.PATTERNS, ""));
		Assert.assertEquals("{own_1=105,100,20;30,0,70|Porte   1}", own.toString());
		Assert.assertTrue(Known.takes(Feel.PATTERNS, p.getString(Feel.PATTERNS, "")));
		press(Reglages.TYPING, "Porte");
		press(Shared.Texts.FEEDBACK_DELETE);
		Assert.assertEquals("{}", p.getString(Feel.PATTERNS, ""));
		says(a.getWindow().getDecorView(), "Annuler").performClick();
		settle(a);
		Assert.assertEquals(own, Choices.read(p.getString(Feel.PATTERNS, "")));
	}

	/** TalkBack gives clicks, and no finger: the rhythm is that of the clicks. */
	@Test
	public void aRhythmWithAScreenReader() throws Exception {
		on();
		press(Reglages.TYPING, "Créer une vibration");
		View pad = says(window(), Shared.Texts.FEEDBACK_RECORD);
		pad.performClick();
		org.robolectric.shadows.ShadowLooper.idleMainLooper(200, java.util.concurrent.TimeUnit.MILLISECONDS);
		pad.performClick();
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertArrayEquals(new long[] { 25, 175, 25 }, motor().getPattern());
	}

	/** A file of settings brings no choice nor vibration that the keyboard could not read. */
	@Test
	public void onlyWhatReads() {
		Assert.assertTrue(Known.takes(Feel.FELT, "{\"letter\":\"tick\"}"));
		Assert.assertTrue(Known.takes(Feel.PATTERNS, "{\"own_1\":\"25,0,70|N\"}"));
		for (Object bad : new Object[] { 3, "", "[]", "{\"letter\":3}" }) {
			Assert.assertFalse(String.valueOf(bad), Known.takes(Feel.HEARD, bad));
			Assert.assertFalse(String.valueOf(bad), Known.takes(Feel.PATTERNS, bad));
		}
		Assert.assertFalse(Known.takes(Feel.PATTERNS, "{\"tick\":\"25,0,70|N\"}"));
		Assert.assertFalse(Known.takes(Feel.PATTERNS, "{\"own_1\":\"25,0,170|N\"}"));
		Map<String, String> all = new HashMap<String, String>();
		for (int i = 0; i <= Shared.Feedback.LIMITS_PATTERNS; i++) all.put(FeelStyle.OWN + i, "25,0,70|N");
		Assert.assertFalse("too many", Known.takes(Feel.PATTERNS, Choices.write(all)));
	}

	private String bring(int request, byte[] file) {
		Uri u = Uri.parse("content://files/" + request);
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(u, new ByteArrayInputStream(file));
		ShadowToast.reset();
		a.onActivityResult(request, Activity.RESULT_OK, new Intent().setData(u));
		settle(a);
		return String.valueOf(ShadowToast.getTextOfLatestToast());
	}

	/** A style goes to another phone with the vibrations it uses, beside those that are there. */
	@Test
	public void aStyleAsAFile() throws Exception {
		on();
		p.edit()
			.putInt(Feel.VOLUME, 35)
			.putString(Feel.PATTERNS, "{\"own_1\":\"33,0,50|Le mien\"}")
			.putString(Feel.FELT, "{\"enter\":\"own_1\"}")
			.commit();
		press(Reglages.TYPING, "Enregistrer ce style");
		Intent asked = Shadows.shadowOf(a).getNextStartedActivityForResult().intent;
		Assert.assertEquals(Shared.Texts.FEEDBACK_FILE, asked.getStringExtra(Intent.EXTRA_TITLE));
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		Uri u = Uri.parse("content://files/out");
		Shadows.shadowOf(k.getContentResolver()).registerOutputStream(u, o);
		a.onActivityResult(FeelRows.SAVE, Activity.RESULT_OK, new Intent().setData(u));
		String file = o.toString("UTF-8");
		Assert.assertFalse("nothing but the style", file.contains(PerApp.SEEN));
		// The other phone has another vibration of the same name.
		p.edit()
			.remove(Feel.VOLUME)
			.putString(Feel.PATTERNS, "{\"own_1\":\"44,0,50|Un autre\"}")
			.remove(Feel.FELT)
			.commit();
		bring(FeelRows.OPEN, o.toByteArray());
		Assert.assertEquals(35, p.getInt(Feel.VOLUME, 0));
		Assert.assertEquals("own_2", Choices.read(p.getString(Feel.FELT, "")).get("enter"));
		Assert.assertEquals("33,0,50|Le mien", Choices.read(p.getString(Feel.PATTERNS, "")).get("own_2"));
		bring(FeelRows.OPEN, o.toByteArray());
		Assert.assertEquals("the same one once", 2, Choices.read(p.getString(Feel.PATTERNS, "")).size());
		Map<String, ?> now = new HashMap<>(p.getAll());
		for (String bad : new String[] {
			"",
			"[]",
			"{\"kind\":\"keyboard-style\",\"format\":2,\"settings\":{},\"patterns\":{}}",
			file.replace("35", "350"),
			file.replace("\"" + Feel.VOLUME + "\"", "\"layout\""),
			file.replace("33,0,50", "9999,0,50"),
		}) {
			String said = bring(FeelRows.OPEN, bad.getBytes("UTF-8"));
			Assert.assertTrue(bad + ": " + said, said.contains(Shared.Texts.FEEDBACK_WRONG_FILE));
			Assert.assertEquals(now, p.getAll());
		}
	}

	/** A sound that is none, or too heavy, is refused, and the keys keep theirs. */
	@Test
	public void aSoundOfMyOwn() throws Exception {
		on();
		p.edit().putBoolean(Feel.SOUND, true).commit();
		press(Reglages.TYPING, "Choisir mon son");
		Assert.assertEquals("audio/*", Shadows.shadowOf(a).getNextStartedActivityForResult().intent.getType());
		Assert.assertTrue(
			bring(FeelRows.SOUND, new byte[Shared.Feedback.LIMITS_SOUND_BYTES + 1]).contains(Shared.Texts.FEEDBACK_HEAVY)
		);
		Assert.assertTrue(bring(FeelRows.SOUND, new byte[100]).contains(Shared.Texts.FEEDBACK_NO_SOUND));
		Assert.assertFalse(Sounds.exists(k, Feel.OWN));
		Assert.assertEquals(Shared.Defaults.SOUND_SET, p.getString(Feel.SET, Shared.Defaults.SOUND_SET));
		String tried = new java.io.File(k.getCacheDir(), Sounds.own(k).getName()).getPath();
		ShadowMediaMetadataRetriever.addException(DataSource.toDataSource(tried), new RuntimeException("no media"));
		Assert.assertTrue(bring(FeelRows.SOUND, new byte[100]).contains(Shared.Texts.FEEDBACK_NO_SOUND));
		ShadowMediaMetadataRetriever.reset();
		ShadowMediaMetadataRetriever.addMetadata(tried, MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO, "yes");
		ShadowMediaMetadataRetriever.addMetadata(
			tried,
			MediaMetadataRetriever.METADATA_KEY_DURATION,
			String.valueOf(Shared.Feedback.LIMITS_SOUND_MS + 1)
		);
		Assert.assertTrue(bring(FeelRows.SOUND, new byte[100]).contains(Shared.Texts.FEEDBACK_LONG));
		ShadowMediaMetadataRetriever.addMetadata(tried, MediaMetadataRetriever.METADATA_KEY_DURATION, "120");
		bring(FeelRows.SOUND, new byte[100]);
		Assert.assertTrue(Sounds.exists(k, Feel.OWN));
		Assert.assertEquals("a good one is worn at once", Feel.OWN, p.getString(Feel.SET, ""));
		Assert.assertEquals("one file for every key", Sounds.key(Feel.OWN, "enter"), Sounds.key(Feel.OWN, "letter"));
		// It is now in the lists, for the keys and for each event, and the button changes it.
		press(Reglages.TYPING, "Changer mon son");
		press(Reglages.TYPING, "Toutes les touches");
		press("Son");
		press(Shared.Feedback.SOUNDS_OWN_NAME);
		Assert.assertEquals("{\"all\":\"" + Feel.OWN + "\"}", p.getString(Feel.HEARD, ""));
	}

	/** What says nothing is not kept, and a group that is opened again shuts. */
	@Test
	public void asUsualKeepsNothing() throws Exception {
		on();
		press(Reglages.TYPING, "Mots et corrections");
		View root = a.getWindow().getDecorView();
		line(root, "Tout le groupe").performClick();
		settle(a);
		press("Vibration");
		press("Long");
		Assert.assertEquals("{\"group_words\":\"long\"}", p.getString(Feel.FELT, ""));
		press("Comme d’habitude");
		Assert.assertEquals("{}", p.getString(Feel.FELT, ""));
		press("Comme les touches");
		Assert.assertEquals("{\"group_words\":\"main\"}", p.getString(Feel.FELT, ""));
		close();
		close();
		View first = line(root, "Tout le groupe");
		line(root, "Mots et corrections").performClick();
		Assert.assertEquals(View.GONE, ((View) first.getParent()).getVisibility());
		line(root, "Mots et corrections").performClick();
		Assert.assertEquals("the same lines", View.VISIBLE, ((View) first.getParent()).getVisibility());
	}

	/** A device without a motor says so, and a vibration takes no more strokes nor time than it may. */
	@Test
	public void whatCannotBe() throws Exception {
		on();
		motor().setHasVibrator(false);
		a.show(Reglages.TYPING);
		says(a.getWindow().getDecorView(), Shared.Texts.FEEDBACK_NO_MOTOR);
		motor().setHasVibrator(true);
		press(Reglages.TYPING, "Créer une vibration");
		for (int i = 0; i < Rhythm.MOST_STROKES + 2; i++) press(Shared.Texts.FEEDBACK_ADD);
		says(window(), "Trait " + Rhythm.MOST_STROKES);
		for (View w : pressed(window()))
			Assert.assertFalse(words(w), words(w).contains("trait " + (Rhythm.MOST_STROKES + 1)));
		View pad = says(window(), Shared.Texts.FEEDBACK_RECORD);
		finger(pad, MotionEvent.ACTION_DOWN, 1000);
		finger(pad, MotionEvent.ACTION_CANCEL, 1100);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		says(window(), "Trait " + Rhythm.MOST_STROKES);
		// Every one of them as long as it goes is too much for one vibration.
		for (int round = 0; round < 3; round++) for (View w : pressed(window()))
			if ("Plus : Durée".contentEquals(String.valueOf(w.getContentDescription()))) w.performLongClick();
		ShadowToast.reset();
		close();
		Assert.assertTrue(String.valueOf(ShadowToast.getTextOfLatestToast()).contains("secondes"));
		front().getButton(DialogInterface.BUTTON_NEGATIVE).performClick();
		settle(a);
		Map<String, String> all = new HashMap<String, String>();
		for (int i = 0; i < Shared.Feedback.LIMITS_PATTERNS; i++) all.put(FeelStyle.OWN + i, "25,0,70|N" + i);
		p.edit().putString(Feel.PATTERNS, Choices.write(all)).commit();
		ShadowToast.reset();
		press(Reglages.TYPING, "Créer une vibration");
		Assert.assertTrue(ShadowToast.getTextOfLatestToast().contains(String.valueOf(Shared.Feedback.LIMITS_PATTERNS)));
	}

	/** What the page looks like, to look at. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void pictures() throws Exception {
		on();
		p.edit().putBoolean(Feel.SOUND, true).putString(Feel.PATTERNS, "{\"own_1\":\"33,60,50;90,0,90|Le mien\"}").commit();
		press(Reglages.TYPING, "Mots et corrections");
		View s = line(a.getWindow().getDecorView(), "Mots et corrections");
		while (!(s instanceof android.widget.ScrollView)) s = (View) s.getParent();
		shot(((ViewGroup) s).getChildAt(0), "feel-page");
		press(Reglages.TYPING, "Créer une vibration");
		shot(window(), "feel-editor");
		close();
		press(Reglages.TYPING, "Toutes les touches");
		press("Vibration");
		shot(window(), "feel-patterns");
	}

	/** With both switches off the page says that nothing is felt nor heard, and with one of them on it does not. */
	@Test
	public void bothOff() throws Exception {
		on();
		for (boolean sound : new boolean[] { false, true }) {
			p.edit().putBoolean(Feel.VIBRATE, false).putBoolean(Feel.SOUND, sound).commit();
			a.show(Reglages.TYPING);
			settle(a);
			boolean said = false;
			for (TextView t : texts(a.getWindow().getDecorView()))
				said |= Shared.Texts.FEEDBACK_OFF.contentEquals(t.getText());
			Assert.assertEquals(!sound, said);
		}
	}

	private static java.util.List<TextView> texts(View v) {
		java.util.List<TextView> all = new java.util.ArrayList<TextView>();
		if (v instanceof TextView) all.add((TextView) v);
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all.addAll(
			texts(((ViewGroup) v).getChildAt(i))
		);
		return all;
	}

	/** A choice whose vibration or sound is gone says that it follows its group, as it does. */
	@Test
	public void choicesThatAreGone() throws Exception {
		on();
		String name = Shared.Feedback.EVENTS_NAME[Shared.Happens.CORRECTION_MADE];
		for (String gone : new String[] { "gone", Feel.OWN }) {
			String text = "{\"correction_made\":\"" + gone + "\"}";
			p.edit().putString(Feel.FELT, text).putString(Feel.HEARD, text).commit();
			press(Reglages.TYPING, "Mots et corrections");
			String said = words(line(a.getWindow().getDecorView(), name));
			Assert.assertTrue(said, said.contains("Vibration : Comme le groupe. Son : Comme le groupe"));
		}
	}

	/** The last stroke of a vibration may have a pause, which the next one then keeps. */
	@Test
	public void aPauseIsKept() throws Exception {
		on();
		p.edit().putString(Feel.PATTERNS, "{\"own_1\":\"100,150,70|Porte\"}").commit();
		press(Reglages.TYPING, "Porte");
		finger(says(window(), Shared.Texts.FEEDBACK_RECORD), MotionEvent.ACTION_MOVE, 1000);
		press(Shared.Texts.FEEDBACK_ADD);
		press(Shared.Texts.FEEDBACK_TRY_NOW);
		Assert.assertArrayEquals(new long[] { 100, 150, 100 }, motor().getPattern());
	}

	/** The one that is chosen is never drawn again at random. */
	@Test
	@Config(sdk = 26)
	public void anotherAtRandom() throws Exception {
		on();
		p.edit().putBoolean(Feel.SOUND, true).commit();
		press(Reglages.TYPING, "Toutes les touches");
		press("Son");
		find(window(), EditText.class, Shared.Texts.FEEDBACK_SEARCH).setText("marimb");
		press(Shared.Texts.FEEDBACK_CHANCE);
		Assert.assertEquals("marimba", Choices.read(p.getString(Feel.HEARD, "")).get(Choices.ALL));
		p.edit().remove(Feel.HEARD).commit();
		press(Shared.Texts.FEEDBACK_CHANCE);
		Assert.assertNull("it was the only one", Choices.read(p.getString(Feel.HEARD, "{}")).get(Choices.ALL));
	}

	/** A place that gives no file is said, as a wrong one. */
	@Test
	public void aPlaceWithoutAFile() throws Exception {
		on();
		Uri u = Uri.parse("content://org.test/closed");
		org.robolectric.Robolectric.buildContentProvider(PagesEdgesTest.Closed.class).create("org.test");
		ShadowToast.reset();
		a.onActivityResult(FeelRows.SAVE, Activity.RESULT_OK, new Intent().setData(u));
		settle(a);
		Assert.assertTrue(String.valueOf(ShadowToast.getTextOfLatestToast()).contains(Shared.Texts.FEEDBACK_WRONG_FILE));
	}

	/** A style without vibration nor choice is written and read; one that brings too many is refused whole. */
	@Test
	public void theEdgesOfAStyle() throws Exception {
		on();
		p.edit().remove(Feel.PATTERNS).remove(Feel.FELT).commit();
		String plain = FeelStyle.write(p);
		Map<String, Object> read = FeelStyle.read(p, plain);
		Assert.assertEquals("{}", read.get(Feel.PATTERNS));
		Assert.assertFalse(read.containsKey(Feel.FELT));
		Assert.assertThrows(java.io.IOException.class, () -> FeelStyle.read(p, plain.replace("keyboard-style", "other")));
		p.edit().putString(Feel.FELT, "{\"enter\":\"tick\"}").commit();
		Assert.assertEquals(
			"a ready-made one keeps its name",
			"{\"enter\":\"tick\"}",
			FeelStyle.read(p, FeelStyle.write(p)).get(Feel.FELT)
		);
		Map<String, String> all = new HashMap<String, String>();
		for (int i = 1; i <= Shared.Feedback.LIMITS_PATTERNS; i++) all.put(FeelStyle.OWN + i, "25,0,70|N" + i);
		p.edit().putString(Feel.PATTERNS, "{\"own_1\":\"33,0,50|Le mien\"}").commit();
		String mine = FeelStyle.write(p);
		p.edit().putString(Feel.PATTERNS, Choices.write(all)).commit();
		java.io.IOException e = Assert.assertThrows(java.io.IOException.class, () -> FeelStyle.read(p, mine));
		Assert.assertTrue(e.getMessage(), e.getMessage().contains(String.valueOf(Shared.Feedback.LIMITS_PATTERNS)));
	}

	/** A film without sound lasts, but is no sound. */
	@Test
	public void aFilmIsNoSound() throws Exception {
		on();
		String tried = new java.io.File(k.getCacheDir(), Sounds.own(k).getName()).getPath();
		ShadowMediaMetadataRetriever.reset();
		ShadowMediaMetadataRetriever.addMetadata(tried, MediaMetadataRetriever.METADATA_KEY_DURATION, "120");
		Assert.assertTrue(bring(FeelRows.SOUND, new byte[100]).contains(Shared.Texts.FEEDBACK_NO_SOUND));
	}
}

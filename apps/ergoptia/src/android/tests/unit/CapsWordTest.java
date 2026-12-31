package keyboard;

import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;

/** CapsWord and the actions of the computers that the keys and gestures can run. */
public class CapsWordTest extends Bench {

	private void quiet() {
		Store.prefs(k)
			.edit()
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("caps", false)
			.commit();
	}

	/** Shift typed by hand, then ★. */
	private void shiftStar() {
		v.shift = 1;
		v.byHand = true;
		k.value(Hotstrings.MAGIC);
	}

	@Test
	public void shiftThenStarWritesTheWordInCapitals() throws Exception {
		start(1080);
		quiet();
		k.f.e.clear();
		shiftStar();
		Assert.assertTrue(v.capsWord);
		write("abc-d2");
		eq("ABC-D2");
		// A space ends it, as on the computers, and passes as it is.
		write(" ef");
		eq("ABC-D2 ef");
		Assert.assertFalse(v.capsWord);
		shiftStar();
		write("gh,ij");
		eq("ABC-D2 efGH,ij");
	}

	@Test
	public void theSecondTimeEndsItAndTheSettingTurnsItOff() throws Exception {
		start(1080);
		quiet();
		k.f.e.clear();
		shiftStar();
		shiftStar();
		write("ab");
		eq("ab");
		k.act("capsword");
		write("cd");
		eq("abCD");
		k.act("capsword");
		Store.prefs(k).edit().putBoolean(Clavier.CAPS_WORD, false).commit();
		k.f.e.clear();
		shiftStar();
		Assert.assertFalse(v.capsWord);
		Assert.assertFalse(k.f.e.toString().isEmpty());
	}

	@Test
	public void theDelimitersAreThoseOfTheComputers() {
		for (String end : new String[] { " ", "\u00a0", "\u202f", "\t", "\n", ",", ";", "." }) {
			CapsWord c = new CapsWord();
			c.toggle();
			Assert.assertEquals(end, end, c.apply(end));
			Assert.assertFalse(end, c.on());
		}
		CapsWord c = new CapsWord();
		c.toggle();
		for (String keeps : new String[] { "-", "_", "'", "1", "é" }) c.apply(keeps);
		Assert.assertTrue(c.on());
		Assert.assertEquals("É", c.apply("é"));
	}

	/** The delimiters and the pause that are the computers' until the user changes them there, on their own cases. */
	@Test
	public void everyCaseOfTheComputers() throws Exception {
		org.json.JSONObject file = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.corpus"), "caps_word", "auto_off_vectors.json")
				),
				"UTF-8"
			)
		);
		org.json.JSONArray texts = file.getJSONArray("text");
		int used = 0;
		for (int i = 0; i < texts.length(); i++) {
			org.json.JSONObject t = texts.getJSONObject(i);
			if (t.getJSONArray("terminators").length() != 8) continue;
			CapsWord c = new CapsWord();
			c.toggle();
			c.apply(t.getString("text"));
			Assert.assertEquals(t.toString(), !t.getBoolean("expected"), c.on());
			used++;
		}
		Assert.assertTrue("the shipped delimiters have their cases", used > 10);
		org.json.JSONArray pauses = file.getJSONArray("idle");
		int waited = 0;
		for (int i = 0; i < pauses.length(); i++) {
			org.json.JSONObject t = pauses.getJSONObject(i);
			if (t.getInt("idle") != Shared.CapsWord.IDLE_SECONDS) continue;
			CapsWord c = new CapsWord();
			c.toggle();
			android.os.SystemClock.setCurrentTimeMillis(
				android.os.SystemClock.uptimeMillis() + t.getLong("now") - t.getLong("last")
			);
			Assert.assertEquals(t.toString(), !t.getBoolean("expected"), c.on());
			waited++;
		}
		Assert.assertEquals(2, waited);
	}

	@Test
	public void deletionsUpToAnEndOfTheLine() throws Exception {
		start(1080);
		quiet();
		k.f.e.clear();
		k.f.e.append("un\ndeux trois\nquatre");
		Selection.setSelection(k.f.e, "un\ndeux ".length());
		k.act("deleteend");
		eq("un\ndeux \nquatre");
		k.act("deletestart");
		eq("un\n\nquatre");
		Assert.assertEquals(0, Actions.toLineStart(null));
		Assert.assertEquals(3, Actions.toLineStart("a\nbcd"));
		Assert.assertEquals(2, Actions.toLineEnd("bc\nd"));
		Assert.assertEquals("mot", Actions.query("", " mot "));
		Assert.assertEquals("choisi", Actions.query("choisi", "mot"));
		Assert.assertNull(Actions.query(null, " "));
	}

	@Test
	public void searchAndSettingsOpenTheirApplication() throws Exception {
		start(1080);
		quiet();
		after("ergopti");
		k.act("search");
		Intent i = Shadows.shadowOf(k).getNextStartedActivity();
		Assert.assertEquals(Intent.ACTION_WEB_SEARCH, i.getAction());
		Assert.assertEquals("ergopti", i.getStringExtra(android.app.SearchManager.QUERY));
		k.act("systemsettings");
		Assert.assertEquals(
			android.provider.Settings.ACTION_SETTINGS,
			Shadows.shadowOf(k).getNextStartedActivity().getAction()
		);
	}

	@Test
	public void theMediaKeysReachTheSound() throws Exception {
		start(1080);
		AudioManager a = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		int before = a.getStreamVolume(AudioManager.STREAM_MUSIC);
		k.act("volumedown");
		Assert.assertTrue(a.getStreamVolume(AudioManager.STREAM_MUSIC) <= before);
		for (String id : Actions.IDS) Assert.assertTrue(id, java.util.Arrays.asList(Gestes.IDS).contains(id));
		Assert.assertEquals(Gestes.IDS.length, Gestes.NAMES.length);
		Assert.assertEquals(Bottom.TEXT, Gestes.IDS[Gestes.IDS.length - 1]);
		k.act("playpause");
	}
}

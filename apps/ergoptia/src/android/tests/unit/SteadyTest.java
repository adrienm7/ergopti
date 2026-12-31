package keyboard;

import android.os.SystemClock;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowTextToSpeech;

/** A hand that shakes, and a finger that looks for its key: what is written, felt and said. */
public class SteadyTest extends Bench {

	private void wait(int ms) {
		SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + ms);
	}

	private void open(Object... settings) throws Exception {
		start(1080);
		android.content.SharedPreferences.Editor e = Store.prefs(k).edit().putBoolean("caps", false);
		for (int i = 0; i < settings.length; i += 2) if (settings[i + 1] instanceof Boolean) e.putBoolean(
			(String) settings[i],
			(Boolean) settings[i + 1]
		);
		else e.putInt((String) settings[i], (Integer) settings[i + 1]);
		e.commit();
		ready();
		v.rebuild();
		lay();
	}

	private String letter(String code) throws Exception {
		return ((Layout) g("layout")).at(code, 0);
	}

	/** Puts a finger on each of these keys in turn, so long on each, and lifts it from the last one. */
	private void go(int ms, String... codes) throws Exception {
		float[] p = null;
		for (String code : codes) {
			boolean first = p == null;
			p = code.isEmpty() ? at(Board.SPACE, null) : at(Board.CHAR, code);
			ev(first ? 0 : 2, p[0], p[1]);
			wait(ms);
		}
		ev(1, p[0], p[1]);
		lay();
	}

	@Test
	public void bothPhonesReplayTheSameCases() throws Exception {
		JSONArray cases = ExtrasTest.shared("steady_vectors.json", "cases");
		Assert.assertTrue(cases.length() > 5);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject one = cases.getJSONObject(i);
			Steady steady = new Steady(one.getInt("gap"), one.getInt("least"));
			JSONArray touches = one.getJSONArray("touches");
			for (int j = 0; j < touches.length(); j++) {
				JSONArray t = touches.getJSONArray(j);
				long down = t.getLong(1),
					up = t.getLong(2);
				boolean writes = steady.lands(t.getString(0), down) && steady.lifts(t.getString(0), up, up - down);
				Assert.assertEquals(one.getString("name") + ", " + down, t.getBoolean(3), writes);
			}
		}
	}

	@Test
	public void aTremorWritesItsLetterOnce() throws Exception {
		String a = letterOf("KeyF");
		go(40, "KeyF");
		wait(60);
		go(40, "KeyF");
		eq(a + a);
		open(Steady.GAP, 300);
		go(40, "KeyF");
		wait(60);
		go(40, "KeyF");
		wait(60);
		go(40, "KeyF");
		eq(a);
		wait(300);
		go(40, "KeyF");
		eq(a + a);
	}

	private String letterOf(String code) throws Exception {
		open();
		return letter(code);
	}

	@Test
	public void aBrushedKeyWritesNothing() throws Exception {
		open(Steady.LEAST, 200);
		go(100, "KeyF");
		eq("");
		go(250, "KeyF");
		eq(letter("KeyF"));
	}

	/** The finger lands anywhere: only the key it leaves is written, and a slide opens no other letter. */
	@Test
	public void theKeyTheFingerLiftsFromIsWritten() throws Exception {
		open(KeyboardView.LIFT_KEY, true);
		go(50, "KeyF", "KeyG", "KeyH");
		eq(letter("KeyH"));
		go(50, "KeyF", "");
		eq(letter("KeyH") + " ");
	}

	@Test
	public void eachKeyUnderTheFingerIsSaid() throws Exception {
		open(KeyboardView.LIFT_KEY, true, KeyboardView.SPEAKS, true);
		final List<String> said = new ArrayList<String>();
		final KeyboardView.Host real = v.host;
		v.host = (KeyboardView.Host) java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { KeyboardView.Host.class },
			(self, m, with) -> {
				if (m.getName().equals("says")) {
					said.add((String) with[0]);
					return null;
				}
				return m.invoke(real, with);
			}
		);
		go(50, "KeyF", "KeyG", "KeyG", "KeyH");
		Assert.assertEquals(Arrays.asList(letter("KeyF"), letter("KeyG"), letter("KeyH")), said);
	}

	private void hold(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	/** What a press opened is used however short it was: an erased letter, a capital, an accent of the list. */
	@Test
	public void whatAPressOpenedCounts() throws Exception {
		open(Steady.LEAST, 1000, "momentary", true);
		String a = letter("KeyF");
		go(1100, "KeyF");
		go(1100, "KeyF");
		eq(a + a);
		float[] p = at(Board.BACK, null);
		ev(0, p[0], p[1]);
		ev(1, p[0], p[1]);
		lay();
		eq(a);
		p = at(Board.SHIFT, null);
		ev(0, p[0], p[1]);
		ev(1, p[0], p[1]);
		Assert.assertTrue("the next letter is a capital", (int) g("shift") > 0);
		p = at(Board.CHAR, "KeyF");
		ev(0, p[0], p[1]);
		hold(Shared.Defaults.HOLD + 50);
		ev(2, p[0], p[1] - 1);
		ev(1, p[0], p[1] - 1);
		lay();
		Assert.assertEquals("the sign of the list is written", 2, k.f.e.length());
	}

	/** What a finger that looks for its key goes over without taking it: a key that writes nothing, and no key at all. */
	@Test
	public void onlyWhatWritesIsTaken() throws Exception {
		open(KeyboardView.LIFT_KEY, true, KeyboardView.SPEAKS, true);
		v.drawable = true;
		String a = letter("KeyF");
		float[] f = at(Board.CHAR, "KeyF"),
			shift = at(Board.SHIFT, null);
		ev(0, f[0], f[1]);
		ev(2, shift[0], shift[1]);
		ev(2, f[0], -500);
		ev(1, f[0], -500);
		lay();
		eq(a);
		// A key that writes nothing looks for no other.
		ev(0, shift[0], shift[1]);
		ev(2, f[0], f[1]);
		ev(1, f[0], f[1]);
		lay();
		eq(a);
		go(50, "");
		// The word may be corrected; the space is there.
		Assert.assertTrue(k.f.e.toString().endsWith(a + " "));
		int before = k.f.e.length();
		// Once its signs are open, the finger chooses among them.
		ev(0, f[0], f[1]);
		hold(Shared.Defaults.HOLD + 50);
		ev(2, f[0], f[1] - 1);
		ev(1, f[0], f[1] - 1);
		lay();
		Assert.assertEquals(before + 1, k.f.e.length());
	}

	/** Big letters have their own slide: the finger draws there, and looks for nothing. */
	@Test
	public void bigLettersKeepTheirSlide() throws Exception {
		open(KeyboardView.LIFT_KEY, true);
		Layout l = (Layout) g("layout");
		Assert.assertNull(l.big);
		Store.choose(k, "board-morse-one");
		start(1080);
		ready();
		Assert.assertNotNull(((Layout) g("layout")).big);
		Board.Key any = ((Board) g("board")).keys.get(0);
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == Board.CHAR) any = q;
		float[] p = at(any.kind, any.code);
		ev(0, p[0], p[1]);
		for (Object f : ((java.util.Map<?, ?>) g("fingers")).values())
			Assert.assertFalse(org.robolectric.util.ReflectionHelpers.<Boolean>getField(f, "seeks"));
		ev(1, p[0], p[1]);
	}

	/** The keys under the finger are said by the voice of the phone, never where what is typed is secret. */
	@Test
	@Config(shadows = SpeechTest.Mouth.class)
	public void theVoiceSaysTheKeys() throws Exception {
		open(KeyboardView.LIFT_KEY, true, KeyboardView.SPEAKS, true);
		ShadowTextToSpeech.addLanguageAvailability(Locale.forLanguageTag("fr-FR"));
		go(50, "KeyF");
		SpeechTest.mouth().getOnInitListener().onInit(android.speech.tts.TextToSpeech.SUCCESS);
		Assert.assertEquals(letter("KeyF"), SpeechTest.mouth().getLastSpokenText());
		go(50, "KeyG");
		Assert.assertEquals("the key before is no longer said", letter("KeyG"), SpeechTest.mouth().getLastSpokenText());
		go(50, "KeyH");
		Assert.assertEquals(letter("KeyH"), SpeechTest.mouth().getLastSpokenText());
		// The voice had ended by itself.
		ShadowTextToSpeech.getLastTextToSpeechInstance().stop();
		go(50, "KeyF");
		Assert.assertEquals(letter("KeyF"), SpeechTest.mouth().getLastSpokenText());
		go(50, "KeyH");
		v.discreet(true);
		org.robolectric.util.ReflectionHelpers.setField(v, "loud", true);
		go(50, "KeyG");
		Assert.assertEquals("a secret letter", letter("KeyH"), SpeechTest.mouth().getLastSpokenText());
		v.discreet(false);
		org.robolectric.util.ReflectionHelpers.setField(k, "secret", true);
		go(50, "KeyG");
		Assert.assertEquals("a secret field", letter("KeyH"), SpeechTest.mouth().getLastSpokenText());
	}

	/** A page that shows keys says nothing by itself. */
	@Test
	public void theTrainingSaysNothing() {
		KeyboardView.Host page = org.robolectric.Robolectric.buildActivity(Practice.class).setup().get();
		page.says("a");
		Assert.assertNull(ShadowTextToSpeech.getLastTextToSpeechInstance());
	}

	/** The arrows that share a key are put side by side, and those that stand apart stay where they are. */
	@Test
	public void onlyArrowsThatShareAKeyArePutSideBySide() {
		Board b = new Board();
		Board.Key up = new Board.Key(Board.ARROW_UP, "", 5, 3, 2),
			down = new Board.Key(Board.ARROW_DOWN, "", 5, 3.5f, 2),
			aside = new Board.Key(Board.ARROW_DOWN, "", 8, 3.5f, 2),
			far = new Board.Key(Board.ARROW_DOWN, "", 5, 0, 2);
		up.h = down.h = aside.h = far.h = .5f;
		b.keys.addAll(Arrays.asList(up, down, aside, far));
		b.parted(100, 100, 24);
		Assert.assertEquals("high enough already", .5f, up.h, 0);
		b.parted(100, 60, 48);
		Assert.assertEquals(1, up.h, 0);
		Assert.assertEquals(1, down.h, 0);
		Assert.assertEquals(6, down.x, 0);
		Assert.assertEquals(.5f, aside.h, 0);
		Assert.assertEquals(.5f, far.h, 0);
	}
}

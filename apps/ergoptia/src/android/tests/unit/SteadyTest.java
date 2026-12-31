package keyboard;

import android.os.SystemClock;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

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
}

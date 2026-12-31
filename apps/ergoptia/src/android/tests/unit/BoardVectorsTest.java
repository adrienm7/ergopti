package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.RectF;
import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/**
 * The cases of the boards of big keys that both phones answer (board_vectors.json, which says how each line reads): what
 * a finger did, which key it meant, and what each way to write makes of it. BoardVectorsTests.swift replays the same.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class BoardVectorsTest {

	private static final Path FILE = Paths.get(System.getProperty("ergopti.touch"), "board_vectors.json");
	/** A letter of a big key counts up to this far from it, and a slide goes this share of a key. */
	private static final float REACH = 26,
		SLIDE = .28f;
	private static final float CENTER = 100,
		REST = 30;

	private final Context app = RuntimeEnvironment.getApplication();
	private final StringBuilder said = new StringBuilder();

	private static JSONObject vectors() throws Exception {
		return new JSONObject(new String(Files.readAllBytes(FILE), StandardCharsets.UTF_8));
	}

	private void same(String group, int least) throws Exception {
		JSONArray cases = vectors().getJSONArray(group);
		Assert.assertTrue(group, cases.length() >= least);
		for (int i = 0; i < cases.length(); i++) {
			JSONArray c = cases.getJSONArray(i);
			Assert.assertEquals(group + ": " + c.getString(0), c.getString(1), answer(group, c.getString(0)));
		}
	}

	/** What Android answers to one case. */
	String answer(String group, String asked) throws Exception {
		String[] f = asked.split(" \\| ", -1);
		if (group.equals("strokes")) return stroke(f);
		if (group.equals("turns")) return turns(f);
		if (group.equals("touches")) return touch(f);
		if (group.equals("sides")) return sides(f);
		if (group.equals("neighbours")) return neighbours(f);
		if (group.equals("ways")) return way(f);
		if (group.equals("loops")) return loops(f);
		if (group.equals("scans")) return scan(f);
		if (group.equals("guesses")) return guess(f);
		throw new AssertionError(group);
	}

	/** Two digits, a half always going up: each language rounds it its own way. */
	private static String number(double v) {
		String s = String.format(Locale.ROOT, "%.2f", Math.floor(v * 100 + .5) / 100);
		return s.equals("-0.00") ? "0.00" : s;
	}

	/** « x y, x y… ». */
	private static float[][] points(String s) {
		String[] all = s.split(", ");
		float[][] r = new float[all.length][];
		for (int i = 0; i < all.length; i++) {
			String[] p = all[i].split(" ");
			r[i] = new float[] { Float.parseFloat(p[0]), Float.parseFloat(p[1]) };
		}
		return r;
	}

	private static Stroke follow(float[][] points, float least) {
		Stroke s = new Stroke(points[0][0], points[0][1], least);
		for (int i = 1; i < points.length; i++) s.to(points[i][0], points[i][1]);
		return s;
	}

	private static String kind(Stroke s) {
		int k = s.kind();
		return k == Stroke.TAP ? "tap" : k == Stroke.SLIDE ? "slide" : k == Stroke.CIRCLE ? "circle" : "back";
	}

	private String stroke(String[] f) {
		Stroke s = follow(points(f[1]), Float.parseFloat(f[0]));
		String kind = kind(s);
		return kind.equals("slide") || kind.equals("back") ? kind + " " + number(s.side()) : kind;
	}

	private String turns(String[] f) {
		SharedPreferences p = app.getSharedPreferences("turns", 0);
		p.edit()
			.clear()
			.putString(Turns.KEY + "right", f[0])
			.commit();
		Turns t = new Turns();
		t.of(p, false);
		for (String step : f[1].split(", ")) {
			String[] s = step.split(" ");
			if (s[0].equals("settle")) t.settle();
			else if (s[0].equals("drop")) t.drop();
			else t.slid(Integer.parseInt(s[0]), Double.parseDouble(s[1]));
		}
		t.save(p);
		StringBuilder b = new StringBuilder(p.getString(Turns.KEY + "right", "")).append(" |");
		for (int i = 0; i < Stroke.SIDES; i++) b.append(' ').append(number(t.of(i)));
		return b.toString();
	}

	/** A board on the screen: « name width row hand ». */
	private final class Shown {

		final Layout layout;
		final Big big;
		final Board board;
		final float unit, high;

		Shown(String s) {
			String[] f = s.split(" ");
			layout = Store.layout(app, f[0]);
			big = layout.big;
			float width = Float.parseFloat(f[1]);
			unit = big.column(width, 1);
			high = Float.parseFloat(f[2]);
			board = big.board(big.halves() ? width / unit - big.columns() : 0, f[3].equals("left"));
		}

		RectF area(Board.Key k) {
			return new RectF(k.x * unit, k.y * high, (k.x + k.w) * unit, (k.y + k.h) * high);
		}

		Board.Key at(float x, float y) {
			Board.Key near = null;
			float least = REACH;
			for (Board.Key k : board.keys) {
				float away = big.away(k, area(k), unit, high, x, y);
				if (away < least || (near == null && away == least)) {
					least = away;
					near = k;
				}
			}
			return near;
		}
	}

	private String touch(String[] f) {
		Shown s = new Shown(f[0]);
		float[][] points = points(f[2]);
		Board.Key k = s.at(points[0][0], points[0][1]);
		if (k == null) return "nothing";
		int number = s.board.keys.indexOf(k);
		if (k.kind != Board.CHAR) return String.valueOf(number);
		Stroke stroke = follow(points, SLIDE * Math.min(s.unit, s.high));
		String v = s.big.value(s.layout, k, stroke, Integer.parseInt(f[1]));
		float[] at = new float[2];
		s.big.fell(k, stroke, at);
		return (
			number +
			" " +
			(v == null ? "nothing" : v.replace('\u0002', '+').replace('\u0003', '*')) +
			" " +
			number(at[0]) +
			" " +
			number(at[1])
		);
	}

	/** Where the letters of a key are written, from the middle, then clockwise. */
	private String sides(String[] f) {
		Shown s = new Shown(f[0]);
		Board.Key k = s.board.keys.get(Integer.parseInt(f[1]));
		StringBuilder b = new StringBuilder();
		float[] at = new float[2];
		s.big.middle(k, s.area(k), s.unit, s.high, at);
		b.append(number(at[0])).append(' ').append(number(at[1]));
		for (int i = 0; i < Big.SIDES.length; i++) {
			String v = s.layout.at(s.big.side(k, i), 0);
			if (v == null) continue;
			s.big.spot(k, i, s.area(k), s.unit, s.high, at);
			b.append(", ").append(v).append(' ').append(number(at[0])).append(' ').append(number(at[1]));
			if (s.big.isSeldom(s.big.side(k, i))) b.append(" seldom");
		}
		return b.toString();
	}

	/** The engine keeps what a key is to itself. */
	private static Object field(KeyNeighbours.Key k, String name) throws Exception {
		java.lang.reflect.Field f = KeyNeighbours.Key.class.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(k);
	}

	private String neighbours(String[] f) throws Exception {
		Shown s = new Shown(f[0]);
		StringBuilder b = new StringBuilder();
		for (KeyNeighbours.Key k : s.big.neighbours(s.layout, s.board)) {
			if (b.length() > 0) b.append(", ");
			b.append(field(k, "letter"));
			for (String side : new String[] { "left", "top" }) b.append(' ').append(number((Float) field(k, side)));
		}
		return b.toString();
	}

	private final Way.Host host = new Way.Host() {
		public void wrote(String text) {
			said.append(text);
		}

		public void waits() {}

		public void refused() {
			said.append('✗');
		}
	};

	/** « 500 » waits, « < » takes back, « ! » is another key, « ? » another field; the others are signals. */
	private String way(String[] f) {
		SharedPreferences.Editor p = Store.prefs(app).edit().clear();
		for (String set : f[1].split(" ")) {
			String[] one = set.split("=");
			if (one.length < 2) continue;
			if (one[1].equals("true")) p.putBoolean(one[0], true);
			else p.putInt(one[0], Integer.parseInt(one[1]));
		}
		p.commit();
		Map<Character, Float> likely = new HashMap<Character, Float>();
		Way w = Way.of(f[0], app, likely, null, host);
		List<String> all = new ArrayList<String>();
		for (String step : f[2].split(" / ")) {
			said.setLength(0);
			if (step.matches("\\d+ ms")) ShadowLooper.idleMainLooper(
				Integer.parseInt(step.split(" ")[0]),
				TimeUnit.MILLISECONDS
			);
			else if (step.equals("<")) said.append(w.back() ? "" : "←");
			else if (step.equals("!")) w.end();
			else if (step.equals("?")) w.clear();
			else if (step.equals("v") || step.equals("^")) w.touched(step.equals("v"));
			else if (step.startsWith("likely ")) {
				likely.clear();
				for (String one : step.substring(7).split(" ")) likely.put(one.charAt(0), Float.parseFloat(one.substring(1)));
			} else if (step.indexOf(' ') > 0) {
				// What a finger drew: the set, then its points.
				StringBuilder drawn = new StringBuilder(step.substring(0, 1));
				for (float[] at : points(step.substring(2))) drawn.append((char) at[0]).append((char) at[1]);
				w.takes(step.substring(0, 1));
				w.takes(drawn.toString());
			} else w.takes(step);
			for (String offer : w.offers()) said.append(" [").append(offer).append(']');
			all.add(said.toString());
		}
		return String.join(" / ", all);
	}

	private String loops(String[] f) {
		float[][] points = points(f[0]);
		Loop l = new Loop(CENTER, CENTER, REST, points[0][0], points[0][1]);
		StringBuilder b = new StringBuilder();
		for (int i = 1; i < points.length; i++) for (int loop : l.to(points[i][0], points[i][1]))
			b.append(loop == Loop.NONE ? "?" : Loops.text(Way.value("@"), loop)).append(' ');
		return b + "| " + (l.now() == Loop.NONE ? "-" : Loops.text(Way.value("@"), l.now())) + (l.ends() ? " ends" : "");
	}

	/** « p » presses, « 1000 » waits; the numbers lit after each step. */
	private String scan(String[] f) {
		Store.prefs(app).edit().clear().commit();
		final List<List<Integer>> rows = new ArrayList<List<Integer>>();
		int count = 0;
		for (String size : f[0].split(" ")) {
			List<Integer> row = new ArrayList<Integer>();
			for (int i = 0; i < Integer.parseInt(size); i++) row.add(count++);
			rows.add(row);
		}
		Scan scan = new Scan(
			Store.prefs(app),
			new Scan.Host() {
				public List<List<Integer>> rows() {
					return rows;
				}

				public void press(int what) {
					said.append(what).append('!');
				}

				public void lit() {}
			}
		);
		StringBuilder b = new StringBuilder();
		for (String step : f[1].split(" ")) {
			said.setLength(0);
			if (step.equals("p")) scan.press();
			else ShadowLooper.idleMainLooper(Integer.parseInt(step), TimeUnit.MILLISECONDS);
			b.append(b.length() == 0 ? "" : " / ").append(said);
			for (int i = 0; i < count; i++) if (scan.lights(i)) b.append(' ').append(i);
		}
		return b.toString();
	}

	/** The words known, the text before, then the keys: « +abc » is a group, « = » a text of another key. */
	private String guess(String[] f) throws Exception {
		Letters letters = Store.letters(app);
		Rules rules = new Rules(Store.asset(app, "words/context.toml"));
		UserWords user = new UserWords(letters, rules);
		for (String word : f[0].split(" ")) if (!word.isEmpty()) user.keep(word);
		final KeySearch search = f[0].isEmpty()
			? null
			: new KeySearch(letters, rules, Collections.<Vocabulary>emptyList(), user);
		final StringBuilder text = new StringBuilder(f[1]);
		Guess g = new Guess(
			new Guess.Host() {
				public String before() {
					return text.toString();
				}

				public KeySearch search() {
					return search;
				}

				public List<KeySearch.Found> found(String before, int count) {
					return search.words(new ergopti.dictionary.Context("", ergopti.dictionary.Context.START, ""), count);
				}

				public void write(int remove, String with) {
					text.setLength(text.length() - remove);
					text.append(with);
				}
			}
		);
		StringBuilder b = new StringBuilder();
		long now = 0;
		for (String key : f[2].split(" ")) {
			now += 100;
			if (key.equals("<")) {
				if (!g.back()) text.setLength(text.length() - 1);
			} else if (key.startsWith("=")) text.append(key.substring(1).replace('_', ' '));
			else if (key.matches("\\d+")) now += Integer.parseInt(key);
			else if (!g.takes(key.replace('+', '\u0002'), now)) text.append(key);
			b.append(b.length() == 0 ? "" : " / ").append(text);
			if (!g.words().isEmpty()) b.append(" [").append(String.join(" ", g.words())).append(']');
		}
		return b.toString();
	}

	@Test
	public void strokes() throws Exception {
		same("strokes", 15);
	}

	@Test
	public void turns() throws Exception {
		same("turns", 6);
	}

	@Test
	public void touches() throws Exception {
		same("touches", 150);
	}

	@Test
	public void sides() throws Exception {
		same("sides", 20);
	}

	@Test
	public void neighbours() throws Exception {
		same("neighbours", 5);
	}

	@Test
	public void ways() throws Exception {
		same("ways", 25);
	}

	@Test
	public void loops() throws Exception {
		same("loops", 10);
	}

	@Test
	public void scans() throws Exception {
		same("scans", 5);
	}

	@Test
	public void guesses() throws Exception {
		same("guesses", 10);
	}
}

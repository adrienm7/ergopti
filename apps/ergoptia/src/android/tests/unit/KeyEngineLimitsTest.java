package keyboard;

import ergopti.taphold.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * What must hold for any hands and any settings of the keys with two roles, however fast they are struck: a key pressed is
 * released, none is pressed twice, and nothing stays held once the hands are off. The shared vectors say what each key
 * writes; here every combination nobody wrote a vector for.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class KeyEngineLimitsTest {

	private static final int HANDS = 6000,
		STEPS = 40;

	/** A keyboard with capitals by Shift, one sign by AltGr, one text in two strokes, one it cannot write. */
	private static class Us implements Host {

		boolean caps;

		public String keyText(String key) {
			return key.equals("space")
				? " "
				: key.equals("KeyA")
					? "a"
					: key.equals("KeyB")
						? "ß"
						: key.equals("KeyC")
							? ","
							: key.equals("KeyD")
								? ""
								: null;
		}

		public List<Step> planText(String text) {
			if (text.equals("A")) return Collections.singletonList(new Step("KeyA", Collections.singletonList("shift")));
			if (text.equals(" ;")) return Arrays.asList(
				new Step("space", Collections.<String>emptyList()),
				new Step("Semicolon", Collections.singletonList("altgr"))
			);
			return null;
		}

		public String oneShotResult(String text) {
			return text.equals(",") ? " ;" : null;
		}

		public boolean capsLocked() {
			return caps;
		}

		public boolean layerMaps(String layer, String key) {
			return key.equals("KeyA") || key.equals("alt_gr");
		}
	}

	/** What is down, as the application that receives the events sees it. */
	private static void receive(String where, Set<String> down, List<Event> events) {
		for (Event e : events) {
			if (e.type == Event.Type.DOWN) Assert.assertTrue(where + ": pressed twice " + e.what, down.add(e.what));
			if (e.type == Event.Type.UP) Assert.assertTrue(
				where + ": released though it was up " + e.what,
				down.remove(e.what)
			);
			if (e.type == Event.Type.REPEAT) Assert.assertTrue(
				where + ": repeated though it was up " + e.what,
				down.contains(e.what)
			);
		}
	}

	private static <T> T one(Random r, List<T> all) {
		return all.get(r.nextInt(all.size()));
	}

	private static final List<String> TAPS = Arrays.asList(
		null,
		"enter",
		"tab",
		"backspace",
		"escape",
		"delete",
		"space",
		"caps_lock",
		"one_shot_shift",
		"none",
		"copy",
		"alt_tab_monitor",
		"backspace",
		"one_shot_shift"
	);
	private static final List<String> HOLDS = Arrays.asList("ctrl", "shift", "alt", "alt_gr", "win", "ctrl+shift", "nav");

	private static Binding binding(Random r) {
		int kind = r.nextInt(3);
		Map<Integer, String> taps = new HashMap<>(),
			holds = new HashMap<>();
		if (r.nextInt(3) == 0) for (int n = 2; n <= 3; n++) {
			String tap = one(r, TAPS);
			if (tap != null && r.nextBoolean()) taps.put(n, tap);
			if (r.nextInt(3) == 0) holds.put(n, one(r, HOLDS));
		}
		return new Binding(
			one(r, TAPS),
			kind == 0 ? one(r, HOLDS.subList(0, 6)) : null,
			kind == 1 ? "nav" : null,
			100 + r.nextInt(200),
			taps,
			holds
		);
	}

	/** The keys that answer to one another, and what they answer. */
	private static final List<String> THUMBS = Arrays.asList(
		"left_alt",
		"right_ctrl",
		"caps_lock",
		"left_ctrl",
		"left_shift"
	);

	private static Binding thumb(Random r) {
		int kind = r.nextInt(6);
		return new Binding(
			one(r, Arrays.asList("tab", "backspace", "one_shot_shift")),
			kind == 0 ? "shift" : null,
			kind == 1 ? "nav" : null,
			200
		);
	}

	@Test
	public void nothingStaysHeld() {
		for (int seed = 0; seed < HANDS; seed++) {
			Random r = new Random(seed);
			Map<String, Binding> all = new HashMap<>();
			List<String> keys = new ArrayList<>(Arrays.asList("KeyA", "KeyB", "KeyC", "KeyD"));
			boolean thumbs = r.nextBoolean();
			for (int i = 0; i < 4; i++) {
				String id = one(r, thumbs ? THUMBS : TapHoldData.IDS);
				all.put(id, thumbs ? thumb(r) : binding(r));
				keys.add(id);
			}
			keys.add(one(r, TapHoldData.IDS));
			Us host = new Us();
			TapHold t = new TapHold(host, all, r.nextBoolean() ? TapHoldData.LONE_TAP_MAX_MS : 0, r.nextBoolean() ? 0 : 300);
			Set<String> down = new HashSet<>();
			List<String> hand = new ArrayList<>();
			StringBuilder where = new StringBuilder("hands " + seed);
			long at = 0;
			for (int i = 0; i < STEPS; i++) {
				at += r.nextInt(r.nextInt(4) == 0 ? 400 : 60);
				String key = one(r, keys);
				boolean pressed = hand.contains(key);
				Event.Type what = !pressed ? Event.Type.DOWN : r.nextInt(4) == 0 ? Event.Type.REPEAT : Event.Type.UP;
				where.append(" ").append(what).append(" ").append(key).append(" ").append(at);
				host.caps = r.nextInt(8) == 0;
				long due = t.due();
				// A phone that was busy may not have woken the engine in time.
				List<Event> now = r.nextInt(10) == 0 ? Collections.<Event>emptyList() : t.tick(at);
				Assert.assertTrue(where + ": time decided before it was due", now.isEmpty() || (due >= 0 && due <= at));
				receive(where.toString(), down, now);
				receive(where.toString(), down, t.process(what, key, at));
				if (what == Event.Type.DOWN) hand.add(key);
				if (what == Event.Type.UP) hand.remove(key);
				Assert.assertEquals(where.toString(), hand.contains(key), t.pressed(key));
				if (r.nextInt(20) == 0) t.activity();
			}
			if (r.nextInt(3) == 0) {
				// The keyboard goes away with the keys down.
				receive(where + " all", down, t.releaseAll());
				down.removeAll(hand);
			} else {
				for (String key : hand) receive(where + " UP " + key, down, t.process(Event.Type.UP, key, (at += 30)));
				receive(where + " end", down, t.tick((at += 20000)));
				receive(where + " end", down, t.tick((at += 20000)));
			}
			Assert.assertEquals(where.toString(), Collections.emptySet(), down);
			Assert.assertNull(where.toString(), t.layer());
			Assert.assertEquals(where.toString(), -1, t.due());
		}
	}

	// ----- The home row -----

	/** The row as an application receives it: what it writes, and the modifiers it holds. */
	private static final class Row implements HomeRow.Host {

		final Set<String> down = new HashSet<>(),
			modifiers = new HashSet<>();
		String where;
		boolean layer, held;

		public void key(String key, boolean pressed) {
			if (pressed) Assert.assertTrue(where + ": pressed twice " + key, down.add(key));
			else Assert.assertTrue(where + ": released though it was up " + key, down.remove(key));
		}

		public void modifier(String modifier, boolean pressed, boolean unused) {
			if (pressed) Assert.assertTrue(where + ": held twice " + modifier, modifiers.add(modifier));
			else Assert.assertTrue(where + ": let go though it was up " + modifier, modifiers.remove(modifier));
		}

		public boolean layerActive() {
			return layer;
		}

		public boolean modifierHeld() {
			return held;
		}

		public void trace(String reason) {
			Assert.assertNotNull(where, reason);
		}
	}

	private static HomeRow.Settings settings(Random r) {
		HomeRow.Settings s = new HomeRow.Settings();
		String[] row = { "KeyA ctrl left", "KeyS shift left", "KeyD ctrl left", "KeyJ ctrl right", "KeyK shift right" };
		for (String k : row) {
			String[] f = k.split(" ");
			s.keys.put(f[0], f[1]);
			// A key in the middle belongs to neither hand.
			if (r.nextInt(6) > 0) s.hands.put(f[0], f[2]);
			if (r.nextInt(3) > 0) s.oneShot.add(f[0]);
			s.flow.add(f[0]);
		}
		for (String k : new String[] { "KeyF left", "KeyG left", "KeyH right" }) {
			s.hands.put(k.split(" ")[0], k.split(" ")[1]);
			s.flow.add(k.split(" ")[0]);
		}
		s.modifiers.add("left_shift");
		s.escape = "escape";
		s.tapHold = r.nextInt(8) > 0;
		s.oppositeHand = r.nextBoolean();
		s.holdMs = 100 + r.nextInt(150);
		s.priorIdleMs = r.nextBoolean() ? 0 : 60;
		s.quickTapMs = r.nextBoolean() ? 0 : 120;
		s.loneTapMs = r.nextBoolean() ? 0 : 300;
		return s;
	}

	@Test
	public void theRowLetsEverythingGo() {
		List<String> keys = Arrays.asList(
			"KeyA",
			"KeyS",
			"KeyD",
			"KeyJ",
			"KeyK",
			"KeyF",
			"KeyG",
			"KeyH",
			"space",
			"left_shift",
			"escape"
		);
		for (int seed = 0; seed < HANDS; seed++) {
			Random r = new Random(seed);
			Row host = new Row();
			HomeRow row = new HomeRow(settings(r), host);
			Set<String> hand = new HashSet<>();
			StringBuilder where = new StringBuilder("hands " + seed);
			long at = 0;
			for (int i = 0; i < STEPS; i++) {
				at += r.nextInt(r.nextInt(4) == 0 ? 400 : 60);
				String key = one(r, keys);
				boolean pressed = hand.contains(key);
				Event.Type what = !pressed ? Event.Type.DOWN : r.nextInt(4) == 0 ? Event.Type.REPEAT : Event.Type.UP;
				host.where = where.append(" ").append(what).append(" ").append(key).append(" ").append(at).toString();
				if (row.deadline() >= 0 && row.deadline() <= at) row.tick(at);
				if (!row.event(what, key, at) && what != Event.Type.REPEAT) host.key(key, what == Event.Type.DOWN);
				if (what == Event.Type.DOWN) hand.add(key);
				if (what == Event.Type.UP) hand.remove(key);
				Assert.assertEquals(host.where, hand, row.down());
				if (r.nextInt(12) == 0) {
					host.layer = !host.layer;
					where.append(" layer ").append(host.layer);
				}
				if (r.nextInt(12) == 0) host.held = !host.held;
				if (r.nextInt(15) == 0) row.pointer();
				if (r.nextInt(25) == 0) {
					row.typeWaiting(at);
					where.append(" waiting");
				}
				if (r.nextInt(40) == 0) {
					row.releaseAll(at);
					where.append(" all");
					Assert.assertEquals(host.where, "", row.armed());
				}
			}
			host.where = where + " end";
			if (r.nextBoolean()) for (String key : new ArrayList<>(hand)) {
				if (!row.event(Event.Type.UP, key, (at += 30))) host.key(key, false);
			}
			else row.reconcile(at + 30);
			Assert.assertEquals(host.where, Collections.emptySet(), host.down);
			Assert.assertEquals(host.where, Collections.emptySet(), row.down());
			row.releaseAll(at + 60);
			Assert.assertEquals(host.where, Collections.emptySet(), host.modifiers);
			Assert.assertEquals(host.where, -1, row.deadline());
			// A key released though it never went down belongs to who sent it.
			Assert.assertFalse(host.where, row.event(Event.Type.UP, "KeyA", at + 90));
		}
	}

	/** The clock of a machine never goes back: an engine told so would decide at random. */
	@Test
	public void theClockGoesForward() {
		TapHold t = new TapHold(new Us(), Collections.<String, Binding>emptyMap(), 0, 0);
		t.tick(10);
		try {
			t.tick(9);
			Assert.fail("back");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("the clock went back from 10 to 9", e.getMessage());
		}
	}

	private static String said(List<Event> events) {
		List<String> l = new ArrayList<>();
		for (Event e : events) l.add(e.toString());
		return String.join(", ", l);
	}

	private static TapHold with(Us host, String... keys) {
		Map<String, Binding> all = new HashMap<>();
		for (String k : keys) {
			String[] f = k.split(" ", -1);
			all.put(f[0], new Binding(f[1], f[2].isEmpty() ? null : f[2], f[3].isEmpty() ? null : f[3], 200));
		}
		return new TapHold(host, all, 0, 1000);
	}

	/** Some keyboards tell a repeat as another press: a key with two roles is not taken twice for it. */
	@Test
	public void aPressToldTwice() {
		Binding dance = new Binding(
			"enter",
			"ctrl",
			null,
			200,
			Collections.singletonMap(2, "escape"),
			Collections.<Integer, String>emptyMap()
		);
		TapHold[] all = {
			with(new Us(), "caps_lock enter ctrl "),
			new TapHold(new Us(), Collections.singletonMap("caps_lock", dance), 0, 0),
		};
		for (TapHold t : all) {
			Assert.assertTrue(t.handles("caps_lock"));
			Assert.assertFalse(t.handles("tab"));
			Assert.assertEquals("down left_ctrl", said(t.process(Event.Type.DOWN, "caps_lock", 0)));
			Assert.assertEquals("", said(t.process(Event.Type.DOWN, "caps_lock", 10)));
			Assert.assertEquals("up left_ctrl", said(t.process(Event.Type.UP, "caps_lock", 1000)));
		}
		TapHold t = with(new Us(), "left_alt backspace  nav");
		t.process(Event.Type.DOWN, "left_alt", 0);
		Assert.assertEquals("layer_key nav KeyA down", said(t.process(Event.Type.DOWN, "KeyA", 10)));
		Assert.assertEquals("", said(t.process(Event.Type.DOWN, "KeyA", 20)));
		Assert.assertEquals("layer_key nav KeyA repeat", said(t.process(Event.Type.REPEAT, "KeyA", 30)));
		Assert.assertEquals("layer_key nav KeyA up", said(t.process(Event.Type.UP, "KeyA", 40)));
	}

	/** The one-shot Shift is shown while it waits, and no longer. */
	@Test
	public void theOneShotEnds() {
		TapHold t = with(new Us(), "tab one_shot_shift  ");
		Assert.assertFalse(t.armed(0));
		Assert.assertEquals("one_shot_shift 1000", said(t.process(Event.Type.DOWN, "tab", 0)));
		t.process(Event.Type.UP, "tab", 20);
		Assert.assertTrue(t.armed(1000));
		Assert.assertFalse(t.armed(1001));
		Assert.assertEquals("too late, it is a small letter", "down KeyA", said(t.process(Event.Type.DOWN, "KeyA", 1100)));
		t.process(Event.Type.UP, "KeyA", 1200);
		t.process(Event.Type.DOWN, "tab", 1300);
		t.process(Event.Type.UP, "tab", 1320);
		Assert.assertEquals("down left_shift, down KeyA", said(t.process(Event.Type.DOWN, "KeyA", 1400)));
		// The same key told down again keeps its capital: nothing new leaves.
		Assert.assertEquals("", said(t.process(Event.Type.DOWN, "KeyA", 1420)));
		Assert.assertFalse(t.armed(1430));
	}

	/** A key that writes several words gets a capital for each, after any space, even one that does not break the line. */
	@Test
	public void theOneShotAndSeveralWords() {
		String[][] all = {
			{ "le chat", "Le Chat" },
			{ "le\u00a0chat", "Le\u00a0Chat" },
			{ "LE", "Le" },
		};
		for (String[] x : all) {
			TapHold t = with(
				new Us() {
					@Override
					public String keyText(String key) {
						return x[0];
					}
				},
				"tab one_shot_shift  "
			);
			t.process(Event.Type.DOWN, "tab", 0);
			t.process(Event.Type.UP, "tab", 20);
			Assert.assertEquals("text " + x[1], said(t.process(Event.Type.DOWN, "KeyA", 40)));
		}
	}

	/** A capital written by the Shift of its own key keeps the key; any other stroke writes the text. */
	@Test
	public void theStrokeOfACapital() {
		Object[][] all = {
			{ "KeyA", new String[] { "shift" }, "down left_shift, down KeyA" },
			{ "KeyB", new String[] { "shift" }, "down left_shift, down KeyB, up KeyB, up left_shift" },
			{ "KeyA", new String[] { "altgr" }, "down alt_gr, down KeyA, up KeyA, up alt_gr" },
			{ "KeyA", new String[] {}, "down KeyA, up KeyA" },
			{
				"KeyA",
				new String[] { "shift", "altgr" },
				"down left_shift, down alt_gr, down KeyA, up KeyA, up alt_gr, up left_shift",
			},
			{ null, new String[] {}, "" },
		};
		for (Object[] x : all) {
			TapHold t = with(
				new Us() {
					@Override
					public List<Step> planText(String text) {
						return x[0] == null
							? Collections.<Step>emptyList()
							: Collections.singletonList(new Step((String) x[0], Arrays.asList((String[]) x[1])));
					}
				},
				"tab one_shot_shift  "
			);
			t.process(Event.Type.DOWN, "tab", 0);
			t.process(Event.Type.UP, "tab", 20);
			Assert.assertEquals(x[2], said(t.process(Event.Type.DOWN, "KeyA", 40)));
		}
		TapHold t = with(
			new Us() {
				@Override
				public List<Step> planText(String text) {
					return Collections.singletonList(new Step("KeyA", Collections.singletonList("hyper")));
				}
			},
			"tab one_shot_shift  "
		);
		t.process(Event.Type.DOWN, "tab", 0);
		try {
			t.process(Event.Type.DOWN, "KeyA", 40);
			Assert.fail("a level of no keyboard");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("level hyper", e.getMessage());
		}
	}

	/** On a layout whose space bar writes a letter, a tap of the bar takes the capital too. */
	@Test
	public void aTapTakesTheCapital() {
		TapHold t = with(
			new Us() {
				@Override
				public String keyText(String key) {
					return "a";
				}

				@Override
				public List<Step> planText(String text) {
					return Collections.singletonList(new Step("space", Collections.singletonList("shift")));
				}
			},
			"tab one_shot_shift  ",
			"right_ctrl space  "
		);
		t.process(Event.Type.DOWN, "tab", 0);
		t.process(Event.Type.UP, "tab", 20);
		Assert.assertEquals(
			"down left_shift, down space, up space, up left_shift",
			said(t.process(Event.Type.DOWN, "right_ctrl", 100))
		);
	}

	/** A modifier of the home row ends with the keyboard; its key still goes up afterwards. */
	@Test
	public void aModifierOfTheRow() {
		TapHold t = with(new Us(), "caps_lock enter ctrl ");
		Assert.assertEquals("down left_shift", said(t.modifier("left_shift", true, 0)));
		Assert.assertEquals("up left_shift", said(t.releaseAll()));
		Assert.assertEquals(
			"told again, which changes nothing",
			"up left_shift",
			said(t.modifier("left_shift", false, 10))
		);
		// Two keys hold the same one: it goes up with the last.
		t.modifier("left_ctrl", true, 20);
		Assert.assertEquals("", said(t.process(Event.Type.DOWN, "caps_lock", 30)));
		Assert.assertEquals("", said(t.modifier("left_ctrl", false, 40)));
		Assert.assertEquals("up left_ctrl", said(t.process(Event.Type.UP, "caps_lock", 1000)));
	}

	/** A key was down before the keyboard came, and goes up while a letter of the row waits. */
	@Test
	public void aKeyFromBefore() {
		HomeRow.Settings s = settings(new Random(1));
		s.tapHold = true;
		Row host = new Row();
		host.where = "before";
		HomeRow row = new HomeRow(s, host);
		Assert.assertTrue(row.event(Event.Type.DOWN, "KeyA", 0));
		host.down.add("KeyF");
		Assert.assertTrue("it waits its turn", row.event(Event.Type.UP, "KeyF", 10));
		Assert.assertEquals(Collections.singleton("KeyF"), host.down);
		row.event(Event.Type.UP, "KeyA", 20);
		Assert.assertEquals("written, then released", Collections.emptySet(), host.down);
	}

	private static Map<Integer, String> second(String what) {
		return Collections.singletonMap(2, what);
	}

	/** Copy, then cut: the first tap runs at once, as the second one replaces what it did; other pairs wait. */
	@Test
	public void aTapThatNeedNotWait() {
		String[][] all = {
			{ "copy", "cut", "action copy", "action cut" },
			{ "copy", "escape", "", "down escape, up escape" },
		};
		for (String[] x : all) {
			TapHold t = new TapHold(
				new Us(),
				Collections.singletonMap(
					"enter",
					new Binding(x[0], null, null, 200, second(x[1]), Collections.<Integer, String>emptyMap())
				),
				0,
				0
			);
			t.process(Event.Type.DOWN, "enter", 0);
			Assert.assertEquals(x[2], said(t.process(Event.Type.UP, "enter", 60)));
			Assert.assertEquals(x[3], said(t.process(Event.Type.DOWN, "enter", 120)));
			t.process(Event.Type.UP, "enter", 180);
			// Alone, and nobody woke the engine before the next press.
			t.process(Event.Type.DOWN, "enter", 1000);
			String alone = said(t.process(Event.Type.UP, "enter", 1060)) + said(t.process(Event.Type.DOWN, "enter", 3000));
			Assert.assertEquals("action copy", alone);
		}
	}

	/** A key whose taps are only its later ones is still one with several roles. */
	@Test
	public void onlySeveralTaps() {
		TapHold t = new TapHold(
			new Us(),
			Collections.singletonMap(
				"escape",
				new Binding(null, null, null, 200, second("copy"), Collections.<Integer, String>emptyMap())
			),
			0,
			0
		);
		Assert.assertTrue(t.handles("escape"));
		t.process(Event.Type.DOWN, "escape", 0);
		t.process(Event.Type.UP, "escape", 50);
		Assert.assertEquals("action copy", said(t.process(Event.Type.DOWN, "escape", 100)));
	}

	/** Backspace under the left thumb, let go while the other thumb key is down, was no tap. */
	@Test
	public void aThumbUnderAnother() {
		TapHold t = new TapHold(
			new Us(),
			Collections.singletonMap(
				"left_alt",
				new Binding("backspace", null, "nav", 200, second("copy"), Collections.<Integer, String>emptyMap())
			),
			0,
			0
		);
		t.process(Event.Type.DOWN, "caps_lock", 0);
		t.process(Event.Type.DOWN, "left_alt", 20);
		Assert.assertEquals(
			"the layer came and went, nothing was erased",
			"layer nav true, layer nav false",
			said(t.process(Event.Type.UP, "left_alt", 90))
		);
	}

	/** Past the most taps counted, the next one is a first again. */
	@Test
	public void moreTapsThanCounted() {
		TapDance.Shape shape = new TapDance.Shape();
		shape.taps = Collections.singleton(5);
		shape.holds = new HashMap<>();
		shape.early = new HashSet<>(Arrays.asList(1, 2, 3));
		shape.termMs = 200;
		shape.most = 3;
		TapDance d = new TapDance(shape);
		StringBuilder counts = new StringBuilder();
		for (int i = 0; i < 5; i++) {
			d.down(i * 100);
			for (TapDance.Decision x : d.up(i * 100 + 50)) counts.append(x.count);
		}
		Assert.assertEquals("12312", counts.toString());
	}

	/** A tap that waited is written before the hold of the next press, unless it was written already. */
	@Test
	public void aHoldAfterATap() {
		for (int how = 0; how < 3; how++) {
			TapDance.Shape shape = new TapDance.Shape();
			shape.taps = Collections.singleton(3);
			shape.holds = new HashMap<>();
			shape.holds.put(1, "ctrl");
			shape.holds.put(2, "ctrl");
			shape.atOnce = how == 2;
			shape.early = how == 1 ? new HashSet<>(Arrays.asList(1, 2)) : Collections.<Integer>emptySet();
			shape.termMs = 200;
			shape.most = 3;
			TapDance d = new TapDance(shape);
			StringBuilder all = new StringBuilder();
			d.down(0);
			for (TapDance.Decision x : d.up(60)) all.append(x.kind).append(x.count).append(' ');
			d.down(120);
			for (TapDance.Decision x : d.tick(400)) all.append(x.kind).append(x.count).append(' ');
			Assert.assertEquals("TAP1 HOLD2 ", all.toString());
		}
	}

	/** Woken for nothing, the row does nothing. */
	@Test
	public void wokenForNothing() {
		Row host = new Row();
		HomeRow row = new HomeRow(settings(new Random(1)), host);
		row.tick(10);
		Assert.assertEquals(-1, row.deadline());
		Assert.assertEquals(Collections.emptySet(), host.down);
	}

	/** No hold lasts so long, or so little. */
	@Test
	public void aThresholdOutOfReach() {
		for (int ms : new int[] { 0, TapHoldData.MAX_ACTIVATION_MS + 1 })
			try {
				new TapHold(new Us(), Collections.singletonMap("tab", new Binding(null, "ctrl", null, ms)), 0, 0);
				Assert.fail("" + ms);
			} catch (IllegalArgumentException e) {
				Assert.assertEquals("binding tab: " + ms + " ms", e.getMessage());
			}
	}
}

package keyboard;

import static org.junit.Assert.*;

import android.app.Activity;
import android.content.*;
import android.graphics.*;
import android.view.*;
import android.view.accessibility.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;

/** The training, the search, the screen reader and the places of the keyboard, when the finger or the page left meanwhile. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ScreenEdgesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	/** Presses the button that says this; whether there is one. */
	private boolean pushed(View w, String text) {
		TextView t = says(w, text);
		if (t == null) return false;
		View b = t;
		while (!b.isClickable()) b = (View) b.getParent();
		b.performClick();
		return true;
	}

	// ----- The training -----

	@SuppressWarnings("unchecked")
	private static List<String> words(Practice p) {
		return (List<String>) ReflectionHelpers.getField(p, "words");
	}

	/** Each stage ends and leads to the next one, the last one to the first; the other hand begins again, and the page closes. */
	@Test
	public void theStagesOfTheTraining() {
		for (String board : BigBench.BOARDS) {
			Store.choose(c, board);
			Practice p = Robolectric.buildActivity(Practice.class).setup().get();
			View root = p.getWindow().getDecorView();
			assertFalse(board, words(p).isEmpty());
			String hand = "hand" + Mode.now(prefs(), Posture.UPRIGHT).key;
			assertTrue(pushed(root, "Passer à la main gauche"));
			assertEquals(1, prefs().getInt(hand, 0));
			assertTrue(pushed(root, "Passer à la main droite"));
			assertEquals(2, prefs().getInt(hand, 0));
			boolean again = false;
			for (int turn = 0; turn < 6 && !again; turn++) {
				List<String> first = new ArrayList<>(words(p));
				for (String w : first)
					for (char x : w.toCharArray()) {
						ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(200));
						p.value("" + x);
					}
				again = pushed(root, "Recommencer");
				if (!again) {
					String next = null;
					for (String name : Shared.Practice.STAGES_NAME)
						if (says(root, "Suite : " + Hotstrings.lower(name)) != null) next = name;
					assertNotNull(board, next);
					assertTrue(pushed(root, "Suite : " + Hotstrings.lower(next)));
					assertNotNull(says(root, next));
				}
			}
			assertTrue(board, again);
			assertTrue("it begins again", (int) (Integer) ReflectionHelpers.getField(p, "stage") == 0);
			assertTrue(pushed(root, "Fermer"));
			assertTrue(p.isFinishing());
		}
	}

	/** A letter drawn is left behind with the page. */
	@Test
	public void theTrainingLeft() {
		for (String[] board : new String[][] {
			{ "board-braille", "" },
			{ "board-pen", "" },
			{ "board-thumb-fr", "" },
		}) {
			boolean there = false;
			for (Store.Item i : Store.items(c)) there |= i.id.equals(board[0]);
			if (!there) continue;
			Store.choose(c, board[0]);
			org.robolectric.android.controller.ActivityController<Practice> a = Robolectric.buildActivity(
				Practice.class
			).setup();
			a.pause().resume().pause();
			assertFalse(a.get().isFinishing());
		}
		List<String> ways = new ArrayList<>();
		for (Store.Item i : Store.items(c))
			if (Rows.isBig(i)) {
				Store.choose(c, i.id);
				Big big = Store.layout(c).big;
				if (big == null || big.way == null || !big.teaches()) continue;
				ways.add(i.id);
				org.robolectric.android.controller.ActivityController<Practice> a = Robolectric.buildActivity(
					Practice.class
				).setup();
				Practice p = a.get();
				Way way = ReflectionHelpers.getField(p, "way");
				assertNotNull(way);
				for (String w : words(p)) for (char x : w.toCharArray()) assertNotNull(i.id + x, way.how("" + x));
				a.pause();
				assertFalse("nothing waits", way.back());
			}
		assertFalse(ways.isEmpty());
	}

	// ----- The emojis and the pictures -----

	/** The key that erases stops with its page; an emoji without tones opens no list of them. */
	@Test
	public void thePageOfEmojisLeaves() throws Exception {
		start(1170);
		ready();
		Robolectric.buildActivity(Activity.class).setup().get().setContentView(fr);
		for (int i = 0; i < 9; i++) type("a");
		Emojis p = picker();
		View erase = named(p, "Effacer dans le texte");
		erase.setPressed(true);
		assertTrue(erase.performLongClick());
		k.close();
		int left = k.f.e.length();
		ShadowLooper.idleMainLooper(2, TimeUnit.SECONDS);
		assertEquals("nothing more is erased", left, k.f.e.length());
		p = picker();
		int[] seen = new int[2];
		for (EmojiRows.Cell x : cells(p)) {
			boolean tones = x.performLongClick();
			seen[tones ? 1 : 0]++;
			ShadowLooper.idleMainLooper();
			if (tones) break;
		}
		assertTrue(Arrays.toString(seen), seen[0] > 0);
	}

	// ----- The search of the settings -----

	/** What was read for a search that began again is left aside, and what is found says where it stands. */
	@Test
	public void aSearchThatBeginsAgain() throws Exception {
		Activity a = Robolectric.buildActivity(Reglages.class).setup().get();
		LinearLayout l = new LinearLayout(a);
		Ui ui = new Ui(a);
		ui.begin(l);
		int[] read = new int[1];
		SearchBox box = new SearchBox(
			ui,
			(SearchBox.Host) java.lang.reflect.Proxy.newProxyInstance(
				getClass().getClassLoader(),
				new Class<?>[] { SearchBox.Host.class },
				(self, m, args) -> {
					if (m.getName().equals("title")) return "Page";
					if (m.getName().equals("icon")) return Icons.SEARCH;
					if (m.getReturnType() != boolean.class) return null;
					Finder.Listener on = ((Finder) args[0]).reading(1, "Page");
					on.line("Bordure", "", "", null);
					on.section = "Couleurs";
					on.line("Bordeaux", "", "", null);
					read[0]++;
					return false;
				}
			)
		);
		a.setContentView(l);
		EditText field = ReflectionHelpers.getField(box, "field");
		ReflectionHelpers.callInstanceMethod(box, "read");
		ReflectionHelpers.callInstanceMethod(box, "read");
		ShadowLooper.idleMainLooper();
		assertEquals("the first one is left aside", 1, read[0]);
		field.setText("bord");
		ShadowLooper.idleMainLooper();
		assertNotNull(says(l, "Bordure"));
		assertNotNull(says(l, "Page › Couleurs"));
		assertNotNull(says(l, "Page"));
		field.requestFocus();
		field.clearFocus();
		ShadowLooper.idleMainLooper();
		assertEquals("bord", "" + field.getText());
	}

	// ----- The screen reader -----

	/** A key held while the keys change opens nothing; one that is still there opens what it holds. */
	@Test
	public void aKeyThatLeavesUnderTheFinger() {
		Shadows.shadowOf((AccessibilityManager) c.getSystemService(Context.ACCESSIBILITY_SERVICE)).setEnabled(true);
		View v = new View(c);
		FrameLayout f = new FrameLayout(c);
		f.addView(v);
		v.layout(0, 0, 200, 100);
		Activity a = Robolectric.buildActivity(Activity.class).setup().get();
		a.setContentView(f);
		ShadowLooper.idleMainLooper();
		v.layout(0, 0, 200, 100);
		List<Spoken.Part> parts = new ArrayList<>();
		int[] held = new int[1];
		Spoken s = new Spoken(v, () -> parts);
		for (int i = 0; i < 2; i++) {
			parts.add(new Spoken.Part("k" + i, new Rect(i * 100, 0, i * 100 + 100, 100), () -> {}));
			parts.get(i).hold = () -> held[0]++;
		}
		Spoken.Part last = parts.get(1);
		for (int how = 0; how < 3; how++) {
			parts.set(1, last);
			last.hold = () -> held[0]++;
			s.hover(150, 50, false);
			if (how == 0) parts.remove(1);
			if (how == 1) last.hold = null;
			ShadowLooper.idleMainLooper(3, TimeUnit.SECONDS);
			assertEquals(how == 2 ? 1 : 0, held[0]);
			s.hover(-5, 50, true);
			if (how == 0) parts.add(last);
		}
		// Asked of a part that is no longer there, nothing is told.
		assertFalse(s.performAction(7, AccessibilityNodeInfo.ACTION_CLICK, null));
	}

	/** Headphones of any kind keep a password between the phone and its user. */
	@Test
	public void whoHearsAPassword() {
		android.media.AudioManager m = (android.media.AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
		int[][] all = {
			{ android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, 0 },
			{ android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES, 1 },
			{ android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET, 1 },
			{ android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, 0 },
			{ android.media.AudioDeviceInfo.TYPE_USB_HEADSET, 1 },
			{ android.media.AudioDeviceInfo.TYPE_HDMI, 0 },
		};
		for (int[] one : all) {
			Shadows.shadowOf(m).setOutputDevices(
				Collections.singletonList(AudioDeviceInfoBuilder.newBuilder().setType(one[0]).build())
			);
			assertEquals("" + one[0], one[1] == 1, Spoken.alone(c));
		}
		prefs().edit().putBoolean(Spoken.SECRET, true).commit();
		assertTrue(Spoken.alone(c));
	}

	// ----- What Android opens -----

	/** A phone without the application asked for says so. */
	@Test
	public void nobodyOpensIt() throws Exception {
		start(1170);
		Shadows.shadowOf((android.app.Application) c).checkActivities(true);
		k.act("systemsettings");
		assertEquals("Aucune application ne peut le faire", "" + ShadowToast.getTextOfLatestToast());
	}

	// ----- Stickers -----

	/** A subject low and wide, or tall and narrow, is large enough one way: the picture is not made larger. */
	@Test
	public void theShapeOfASubject() throws Exception {
		int[][] all = {
			{ 190, 10, 210, 390 },
			{ 10, 190, 390, 210 },
			{ 180, 180, 220, 220 },
			{ 10, 10, 390, 390 },
		};
		for (int[] r : all) {
			Bitmap b = Bitmap.createBitmap(400, 400, Bitmap.Config.ARGB_8888);
			b.eraseColor(0xfff4f4f4);
			Paint ink = new Paint();
			ink.setColor(0xff3355aa);
			new Canvas(b).drawRect(r[0], r[1], r[2], r[3], ink);
			byte[] s = Sticker.of(b);
			assertTrue(Sticker.is(s));
			Bitmap made = BitmapFactory.decodeByteArray(s, 0, s.length);
			assertEquals("the middle is the subject", 0xff, Color.alpha(made.getPixel(256, 256)));
			assertEquals("the corner is empty", 0, Color.alpha(made.getPixel(1, 1)));
		}
	}
}

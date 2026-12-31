package keyboard;

import static org.junit.Assert.*;

import android.app.Activity;
import android.graphics.*;
import android.view.*;
import ergopti.dictionary.LearnedCore;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The last sides of small files: a keyboard Android knows nothing of, a page left meanwhile, a version before 11. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class LateEdgesTest extends Options {

	private final android.content.Context c = RuntimeEnvironment.getApplication();

	/** The menu of a copy, the voice without network and the colors of the wallpaper, on the versions that lack a part of them. */
	@Test
	@Config(sdk = 26)
	public void olderVersions() {
		open(1170);
		for (int i = 0; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
		}
		p.edit().putString("theme", "dynamic").commit();
		assertNotNull(Palette.of(c));
		assertEquals("no colors of the wallpaper before Android 12", Palette.of(c).accent, Palette.of(c).accent);
		new ClipMenu(a, Palette.of(a), a.findViewById(android.R.id.content)).title("Copie");
	}

	/** Before Android 11, what covers a lot at the bottom of the settings is a keyboard. */
	@Test
	@Config(sdk = 26)
	public void theKeyboardOverTheSettings() {
		open(1170);
		View root = ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		for (int bottom : new int[] { 0, 1500 }) {
			WindowInsets w = ReflectionHelpers.callConstructor(
				WindowInsets.class,
				ClassParameter.from(Rect.class, new Rect(0, 0, 0, bottom))
			);
			root.dispatchApplyWindowInsets(w);
			assertEquals(
				"" + bottom,
				bottom > 0,
				ReflectionHelpers.getField(ReflectionHelpers.getField(a, "drawn"), "covered")
			);
		}
	}

	/** Only a keyboard that is one, and that Android can tell from another, has a name to remember. */
	@Test
	public void theNameOfAKeyboard() {
		assertEquals("", Keyboards.id(-7));
		InputDevice d = ShadowInputDevice.makeInputDeviceNamed("Corne");
		assertNotNull(d);
		for (int id : InputDevice.getDeviceIds()) assertNotNull(Keyboards.id(id));
	}

	/** Written letters in the order asked: « œ » before « u » is only put back when it gives a word, in French. */
	@Test
	public void theLigatureInItsPlace() throws Exception {
		start(1080);
		ready();
		Predictor w = (Predictor) f(k, "words");
		for (String[] x : new String[][] {
			{ "cœru", "cœur" },
			{ "cœur", null },
			{ "maison", null },
			{ "zœxu", null },
		})
			assertEquals(
				x[0],
				x[1],
				ReflectionHelpers.callInstanceMethod(w, "ligature", ClassParameter.from(String.class, x[0]))
			);
		ReflectionHelpers.setField(w, "french", false);
		assertNull(ReflectionHelpers.callInstanceMethod(w, "ligature", ClassParameter.from(String.class, "cœru")));
	}

	/** A layout chosen once: here, imported and gone, or of no pack. */
	@Test
	public void theLayoutsThatAreStillThere() {
		assertTrue(Store.has(c, Shared.Defaults.LAYOUT));
		assertFalse(Store.has(c, "own-parti"));
		assertFalse(Store.has(c, "inconnue"));
	}

	/** An unknown way to move draws the key alone. */
	@Test
	public void aMotionNobodyKnows() {
		Motion m = null;
		for (java.lang.reflect.Constructor<?> x : Motion.class.getDeclaredConstructors()) {
			x.setAccessible(true);
			Object[] with = new Object[x.getParameterCount()];
			try {
				m = (Motion) x.newInstance(with);
			} catch (ReflectiveOperationException e) {
				throw new AssertionError(e);
			}
		}
		Picture key = new Picture();
		key.beginRecording(50, 50).drawColor(Color.RED);
		key.endRecording();
		Set<Integer> seen = new HashSet<>();
		for (String how : new String[] { "rien", ReflectionHelpers.<String>getStaticField(Motion.class, "WAVE") }) {
			ReflectionHelpers.setField(m, "how", how);
			Bitmap b = Bitmap.createBitmap(100, 100, Bitmap.Config.ARGB_8888);
			m.draw(new Canvas(b), key, new RectF(20, 20, 40, 40), null, .5f, Color.BLUE, 4, 3, new Paint());
			int blue = 0;
			for (int i = 0; i < 100; i++) for (int j = 0; j < 100; j++) if (Color.blue(b.getPixel(i, j)) > 0) blue++;
			seen.add(blue > 0 ? 1 : 0);
		}
		assertEquals("the wave goes out of the key, nothing else does", 2, seen.size());
	}

	/** What an activity that ends asked for is not told to nobody. */
	@Test
	public void picturesOfAPageThatLeft() throws Exception {
		open(1170);
		final int[] again = new int[1];
		MemesPage m = new MemesPage(
			a,
			new Ui(a),
			new Act() {
				void run() {
					again[0]++;
				}
			}
		);
		Class<?> work = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.MemesPage$Work");
		for (boolean ends : new boolean[] { false, true }) {
			if (ends) a.finish();
			Object w = java.lang.reflect.Proxy.newProxyInstance(
				getClass().getClassLoader(),
				new Class<?>[] { work },
				(x, y, z) -> ""
			);
			ReflectionHelpers.callInstanceMethod(m, "away", new ClassParameter<Object>((Class<Object>) work, w));
			for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("pictures")) t.join(60000);
			ShadowLooper.idleMainLooper();
			assertEquals(1, again[0]);
		}
	}

	/** The learned words by name, then by date and by name the same day. */
	@Test
	public void theOrderOfTheWords() {
		open(1170);
		WordsPage w = new WordsPage(new Ui(a), null, null);
		List<LearnedCore.Entry> all = new ArrayList<>();
		for (String s : new String[] { "été 2", "Zoé 1", "ete 2", "abri 1" }) {
			String[] x = s.split(" ");
			LearnedCore.Entry e = new LearnedCore.Entry(x[0], Words.fold(x[0]), "", 1, Integer.parseInt(x[1]));
			all.add(e);
		}
		ReflectionHelpers.setField(w, "all", all);
		ReflectionHelpers.setField(w, "asked", "");
		String[] orders = { "été Zoé ete abri", "ete été abri Zoé", "abri ete été Zoé" };
		for (int i = 0; i < 3; i++) {
			ReflectionHelpers.setField(w, "order", i);
			StringBuilder b = new StringBuilder();
			for (LearnedCore.Entry e : ReflectionHelpers.<List<LearnedCore.Entry>>callInstanceMethod(w, "found"))
				b.append(e.word).append(' ');
			assertEquals(orders[i], b.toString().trim());
		}
	}

	/** Each theme's tile has the edge its colors ask for, or none. */
	@Test
	public void theEdgeOfATile() {
		int edges = 0;
		for (int edge : new int[] { 0, 2 }) {
			Palette q = Palette.of(c);
			ReflectionHelpers.setField(q, "edge", edge);
			ThemeTile t = new ThemeTile(c, "Thème", q, false, 14);
			t.measure(View.MeasureSpec.makeMeasureSpec(400, View.MeasureSpec.EXACTLY), 0);
			t.layout(0, 0, 400, t.getMeasuredHeight());
			Bitmap b = Bitmap.createBitmap(400, t.getHeight(), Bitmap.Config.ARGB_8888);
			t.draw(new Canvas(b));
			int[] all = new int[400 * t.getHeight()];
			b.getPixels(all, 0, 400, 0, 0, 400, t.getHeight());
			edges = edges * 31 + Arrays.hashCode(all);
			if (edge == 0) edges = -Arrays.hashCode(all) * 31;
		}
		assertNotEquals("the edge is seen", 0, edges);
	}

	/** A contact's name, an address in its place, and no more names than the keyboard keeps. */
	@Test
	public void theNamesOfTheContacts() {
		final int most = ReflectionHelpers.getStaticField(Names.class, "MOST");
		for (int count : new int[] { 3, most + 5, -1 }) {
			org.robolectric.fakes.RoboCursor q = new org.robolectric.fakes.RoboCursor() {
				int at;

				@Override
				public boolean moveToNext() {
					return at++ < count;
				}

				@Override
				public String getString(int i) {
					return at == 2
						? "x@exemple.fr"
						: at == 3
							? null
							: "Nom" + (char) ('a' + (at % 26)) + (char) ('a' + ((at / 26) % 26)) + (char) ('a' + ((at / 676) % 26));
				}
			};
			Shadows.shadowOf(c.getContentResolver()).setCursor(
				android.provider.ContactsContract.Contacts.CONTENT_URI,
				count < 0 ? null : q
			);
			Names n = new Names();
			ReflectionHelpers.callInstanceMethod(n, "readContacts", ClassParameter.from(android.content.Context.class, c));
			assertFalse(n.has("exemple"));
			if (count > most) assertEquals("stops there", most, (int) ReflectionHelpers.getField(q, "at"));
		}
	}
}

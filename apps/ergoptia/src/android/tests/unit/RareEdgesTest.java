package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** Answers that come once in a while: a right taken back, a signal letter by letter, a word sent away, a keyboard on Android 8. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class RareEdgesTest extends Bench {

	private static ClassParameter<?> s(String x) {
		return ClassParameter.from(String.class, x);
	}

	private <T> T call(String name, ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(Clavier.class, k, name, with);
	}

	private void put(String name, Object x) {
		ReflectionHelpers.setField(Clavier.class, k, name, x);
	}

	private Object of(String name) {
		return ReflectionHelpers.getField(k, name);
	}

	private void open() throws Exception {
		start(1080);
		ready();
	}

	private void text(String t) {
		k.f.e.clear();
		k.f.e.append(t);
		android.text.Selection.setSelection(k.f.e, t.length());
		call("changing");
	}

	// ----- The keyboard -----

	/** On Android 8 the line of the gestures is alone, and a physical keyboard does not call the keys. */
	@Test
	@Config(sdk = 26)
	public void onAndroid8() throws Exception {
		open();
		assertEquals(7, (int) call("under", ClassParameter.from(int.class, 7)));
		k.shown = false;
		put("called", false);
		call("typed");
		assertEquals("only from Android 9 on", false, of("called"));
	}

	/** Once the window holds the keyboard, it tells Android how high it is. */
	@Test
	public void theHeightItTells() throws Exception {
		open();
		k.setInputView(fr);
		lay();
		android.inputmethodservice.InputMethodService.Insets o = new android.inputmethodservice.InputMethodService.Insets();
		o.contentTopInsets = o.visibleTopInsets = -1;
		k.onComputeInsets(o);
		assertNotNull(of("stage"));
		assertTrue(o.contentTopInsets >= 0);
	}

	/** A sign over a selection that is no more replaces nothing. */
	@Test
	public void aSelectionThatIsNoMore() throws Exception {
		open();
		text("bonjour");
		put("chosen", true);
		assertEquals(false, call("wraps", s("(")));
		eq("bonjour");
	}

	/** The application changed its text by itself after a correction: Backspace removes a letter, and gives nothing back. */
	@Test
	public void theTextChangedByItself() throws Exception {
		open();
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = "bonjour ";
		e.restore = "bjr ";
		for (String now : new String[] { "bonjour ", "autre" }) {
			text(now);
			put("last", e);
			put("lastAt", SystemClock.uptimeMillis());
			k.back();
			eq(now.equals("autre") ? "autr" : "bjr ");
		}
	}

	/** Each key that acts has a drawing of its own, wherever the user puts it. */
	@Test
	public void theDrawingOfEachKey() {
		Set<String> all = new HashSet<>();
		int[] kinds = {
			Board.SHIFT,
			Board.BACK,
			Board.ALT,
			Board.GLOBE,
			Board.HANDS,
			Board.CAPS,
			Board.CUT,
			Board.LEFT,
			Board.RIGHT,
		};
		for (int kind : kinds)
			assertTrue(
				"" + kind,
				all.add(ReflectionHelpers.callStaticMethod(KeyboardView.class, "icon", ClassParameter.from(int.class, kind)))
			);
		assertFalse(all.contains(null));
	}

	/** Corrected twice: a word sent away, or a correction already refused, is left as it stands. */
	@Test
	public void whatWasRefusedStaysSo() throws Exception {
		open();
		Learned l = call("learned");
		String[] words = { "etait", "probleme", "tres", "deja", "apres", "meme", "etre", "voila" };
		int changed = 0;
		for (String w : words)
			for (boolean away : new boolean[] { false, true }) {
				((Collection<?>) of("refused")).clear();
				((Collection<?>) of("ended")).clear();
				text("");
				for (char c : ("il " + w).toCharArray()) k.value("" + c);
				String good = null;
				if (away) {
					// What it would have been is sent away, then refused as typed.
					ReflectionHelpers.<Set<String>>getField(k, "refused").add(w);
				}
				k.value(" ");
				good = k.f.e.toString();
				if (away) assertEquals(w, "il " + w + " ", good);
				else if (!good.equals("il " + w + " ")) {
					changed++;
					k.back();
					k.back();
					assertTrue(good, k.f.e.toString().startsWith("il " + w));
					assertTrue("taken back, it is refused", ReflectionHelpers.<Set<String>>getField(k, "refused").contains(w));
				}
			}
		assertTrue("" + changed, changed > 3);
	}

	// ----- Pictures and copies -----

	/** What leads to a text, or was closed meanwhile, is no picture to keep. */
	@Test
	public void noPictureToKeep() throws Exception {
		open();
		Uri text = Uri.parse("content://texts/1"),
			closed = Uri.parse("content://shut/1");
		ShadowContentResolver.registerProviderInternal(
			"texts",
			new ContentProvider() {
				public boolean onCreate() {
					return true;
				}

				public android.database.Cursor query(Uri u, String[] a, String b, String[] c, String d) {
					return null;
				}

				public String getType(Uri u) {
					return "text/plain";
				}

				public Uri insert(Uri u, ContentValues v) {
					return null;
				}

				public int delete(Uri u, String a, String[] b) {
					return 0;
				}

				public int update(Uri u, ContentValues v, String a, String[] b) {
					return 0;
				}
			}
		);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(closed, () -> {
			throw new SecurityException("shut");
		});
		ClipPictures p = null;
		for (Object from : new Object[] { of("clips"), k })
			for (
				Class<?> x = from.getClass();
				x != null;
				x = x.getSuperclass()
			) for (java.lang.reflect.Field f : x.getDeclaredFields())
				if (f.getType() == ClipPictures.class) {
					f.setAccessible(true);
					p = (ClipPictures) f.get(from);
				}
		assertEquals(false, ReflectionHelpers.callInstanceMethod(p, "picture", ClassParameter.from(Uri.class, text)));
		final int[] kept = new int[1];
		for (String how : new String[] { "keep", "seal" })
			for (java.lang.reflect.Method m : ClipPictures.class.getDeclaredMethods()) {
				if (!m.getName().equals(how)) continue;
				m.setAccessible(true);
				m.invoke(
					p,
					closed,
					true,
					new Clips.Clip(),
					1L,
					new ArrayList<Clips.Clip>(),
					(ClipPictures.Done) (a, b, c) -> kept[0]++
				);
			}
		ShadowLooper.idleMainLooper();
		assertEquals(0, kept[0]);
	}

	/** A copy may carry words of its own for other applications: only the mark of a secret hides it. */
	@Test
	public void theMarkOfASecret() throws Exception {
		open();
		Clips clips = (Clips) of("clips");
		ClipboardManager m = (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
		for (int i = 0; i < 3; i++) {
			ClipData d = ClipData.newPlainText("", "texte " + i);
			if (i > 0) {
				PersistableBundle b = new PersistableBundle();
				b.putBoolean(i == 1 ? "autre" : ReflectionHelpers.<String>getStaticField(Clips.class, "SENSITIVE"), true);
				d.getDescription().setExtras(b);
			}
			m.setPrimaryClip(d);
			clips.onPrimaryClipChanged();
			settle();
			boolean secret = false;
			for (Clips.Clip x : clips.all) if (x.text.equals("texte " + i)) secret = x.sensitive;
			assertEquals("" + i, i == 2, secret);
		}
	}

	// ----- Learning a board -----

	/** What each kind of board teaches, and the hand it is turned to, back and forth. */
	@Test
	public void whatEachBoardTeaches() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-wheel", "board-braille", "board-morse", "board-nine" }) {
			if (!Store.has(RuntimeEnvironment.getApplication(), id)) continue;
			Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("layout", id).commit();
			Practice p = Robolectric.buildActivity(Practice.class).setup().get();
			String[] all = ReflectionHelpers.callInstanceMethod(p, "letters");
			assertFalse(id, all[0].isEmpty());
			for (int i = 0; i < all[0].length(); i++) assertTrue(
				id + all[0].charAt(i),
				ReflectionHelpers.<Boolean>callInstanceMethod(
					p,
					"writes",
					ClassParameter.from(char.class, all[0].charAt(i)),
					ClassParameter.from(boolean.class, ReflectionHelpers.<Integer>getField(p, "stage") == 0)
				)
			);
			assertFalse(
				id,
				ReflectionHelpers.<Boolean>callInstanceMethod(
					p,
					"writes",
					ClassParameter.from(char.class, '\u4e00'),
					ClassParameter.from(boolean.class, true)
				)
			);
		}
	}

	// ----- Words -----

	/** The apostrophe that joins two words follows a letter. */
	@Test
	public void theApostropheBeforeAWord() throws Exception {
		Dictated d = new Dictated("fr-FR");
		for (String[] x : new String[][] {
			{ "l’", "true" },
			{ "1’", "false" },
			{ "’", "false" },
			{ "a.", "false" },
			{ "", "false" },
			{ "bonjour ", "false" },
		})
			assertEquals(
				x[0],
				x[1],
				"" + ReflectionHelpers.callInstanceMethod(d, "bare", s(x[0]), ClassParameter.from(int.class, x[0].length()))
			);
	}

	/** The signs a held key offers, without the dead ones nor the spaces. */
	@Test
	public void theSignsOfAHeldKey() {
		assertEquals(
			"é è",
			ReflectionHelpers.callStaticMethod(
				HeldPage.class,
				"written",
				ClassParameter.from(List.class, Arrays.asList("é", " ", "\u0001^", "è"))
			)
		);
		assertEquals(0, new PageInput(new View(RuntimeEnvironment.getApplication()), () -> {}).getCursorCapsMode(-1));
	}
}

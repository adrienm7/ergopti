package keyboard;

import static org.junit.Assert.*;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.provider.MediaStore;
import android.view.View;
import android.view.textservice.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The settings with a value nobody chose there, a right refused, or a page drawn again under the search. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OptionEdgesTest extends Options {

	private final Context c = RuntimeEnvironment.getApplication();

	private static void told(View w, String text) {
		assertTrue(words(w) + " without " + text, words(w).contains(text));
	}

	private View root() {
		return a.findViewById(android.R.id.content);
	}

	private Object call(String name, ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(Reglages.class, a, name, with);
	}

	private void turn(int i) {
		call("show", ClassParameter.from(int.class, i));
		settle(a);
	}

	private Object f(String name) {
		return ReflectionHelpers.getField(a, name);
	}

	/** Without a request the page stays; a line that left the page is not brought in sight. */
	@Test
	public void nothingToOpen() {
		open(1170);
		turn(Reglages.ROW);
		int page = (int) f("page");
		call("choose", ClassParameter.from(Intent.class, null));
		assertEquals(page, f("page"));
		ScrollView scroll = (ScrollView) f("scroll");
		int at = scroll.getScrollY();
		View gone = new View(a);
		call("point", ClassParameter.from(View.class, gone));
		assertEquals(at, scroll.getScrollY());
		assertNull(gone.getBackground());
	}

	/** Whichever keyboard one was looking at, another page is about the one of this screen. */
	@Test
	public void theKeyboardOfThisScreen() {
		open(1170);
		for (Mode m : Mode.values()) {
			turn(Reglages.SHAPE);
			ReflectionHelpers.setField(a, "mode", m);
			turn(Reglages.SIZE);
			assertEquals("the sizes keep the one looked at", m, f("mode"));
			turn(Reglages.LAYOUTS);
			assertEquals(Mode.now(p, Posture.UPRIGHT), f("mode"));
		}
	}

	/** The column of the left edge: kept from a former choice, or as the letters have it; none on a whole keyboard. */
	@Test
	public void theColumnOfTheEdge() {
		open(1170);
		LinearLayout body = (LinearLayout) f("body");
		Mode m = (Mode) f("mode");
		Set<String> seen = new TreeSet<>();
		for (String[] x : new String[][] {
			{ "compact", Bottom.SIDE, "lines" },
			{ "compact", Bottom.SIDE_CLIPS, "lines" },
			{ "compact", Board.AS_KEYBOARD, "switch" },
			{ "compact", "", "switch" },
			{ "corne", Bottom.SIDE, "none" },
		}) {
			p.edit()
				.putString("shape" + m.key, x[0])
				.putString("edge" + m.key, x[1])
				.commit();
			body.removeAllViews();
			((Ui) f("ui")).begin(body);
			call("side");
			settle(a);
			assertEquals(Arrays.toString(x), m.compact(p), body.getChildCount() > 0);
			seen.add(x[2] + body.getChildCount());
		}
		// The keys of the column are lines of their own, under the switch.
		assertEquals(seen.toString(), 3, seen.size());
	}

	/** Screenshots: the right is asked when the switch goes on, never when it goes off; a right taken back is told. */
	@Test
	public void theRightToThePictures() {
		// The switch is on only while Android still gives the right.
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		open(1170);
		for (boolean on : new boolean[] { true, false }) {
			p.edit().putBoolean("captures", on).commit();
			if (on) Shadows.shadowOf(k.getApplication()).grantPermissions(Captures.PERMISSION);
			else Shadows.shadowOf(k.getApplication()).denyPermissions(Captures.PERMISSION);
			LinearLayout body = (LinearLayout) f("body");
			body.removeAllViews();
			((Ui) f("ui")).begin(body);
			call("captures");
			Switch s = inside(body);
			s.setChecked(on);
			ReflectionHelpers.setField(Activity.class, a, "mHasCurrentPermissionsRequest", false);
			s.setChecked(!on);
			assertEquals(!on, p.getBoolean("captures", on));
			assertEquals("asked only for on", !on, ReflectionHelpers.<Boolean>getField(a, "mHasCurrentPermissionsRequest"));
		}
	}

	/** Back in sight, the menu is read again: the keyboard may have been turned on meanwhile. Another page is left alone. */
	@Test
	public void backInSight() {
		open(1170);
		LinearLayout menu = (LinearLayout) f("menu");
		for (int page : new int[] { Reglages.MENU, Reglages.ROW }) {
			turn(page);
			ReflectionHelpers.setField(a, "seen", false);
			menu.removeAllViews();
			a.onWindowFocusChanged(true);
			assertEquals(page == Reglages.MENU, menu.getChildCount() > 0);
			menu.removeAllViews();
			a.onWindowFocusChanged(true);
			assertEquals("already seen", 0, menu.getChildCount());
			a.onWindowFocusChanged(false);
			assertEquals(0, menu.getChildCount());
		}
	}

	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void backInSightOnAnOpenPhone() {
		open(1680);
		assertEquals("wide, no page is the menu alone", Reglages.LAYOUTS, f("page"));
		turn(Reglages.ROW);
		LinearLayout menu = (LinearLayout) f("menu");
		ReflectionHelpers.setField(a, "seen", false);
		menu.removeAllViews();
		a.onWindowFocusChanged(true);
		assertTrue(menu.getChildCount() > 0);
	}

	/** The spell checker of Android, when it has none and when it has another. */
	@Test
	public void theSpellCheckerOfAndroid() {
		assertEquals("À choisir", Speller.chosen(null, "nous"));
		SpellCheckerInfo other = checker("eux");
		assertEquals("À choisir", Speller.chosen(other, "nous"));
		assertEquals("Choisi", Speller.chosen(other, "eux"));
	}

	private static SpellCheckerInfo checker(String app) {
		android.content.pm.ResolveInfo r = new android.content.pm.ResolveInfo();
		r.serviceInfo = new android.content.pm.ServiceInfo();
		r.serviceInfo.packageName = app;
		r.serviceInfo.name = "x";
		SpellCheckerInfo i = org.robolectric.shadow.api.Shadow.newInstanceOf(SpellCheckerInfo.class);
		ReflectionHelpers.setField(i, "mService", r);
		return i;
	}

	/** The width set by hand of one key asks for keys that differ; an order that changes does not. */
	@Test
	public void theWidthsOfTheRow() {
		open(1170);
		for (boolean even : new boolean[] { true, false }) {
			String key = ((Mode) f("mode")).key;
			p.edit()
				.putBoolean("even" + key, even)
				.commit();
			turn(Reglages.ROW);
			View more = described(root(), "plus large");
			assertNotNull(words(root()), more);
			more.performClick();
			settle(a);
			assertFalse(p.getBoolean("even" + key, true));
		}
	}

	private static View described(View v, String part) {
		CharSequence s = v.getContentDescription();
		if (s != null && Words.fold(s.toString()).contains(Words.fold(part)) && v.hasOnClickListeners()) return v;
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			View w = described(((android.view.ViewGroup) v).getChildAt(i), part);
			if (w != null) return w;
		}
		return null;
	}

	/** An application whose layout is of the last ones used, another, or none. */
	@Test
	public void theLayoutOfAnApplication() {
		open(1170);
		LinearLayout body = (LinearLayout) f("body");
		for (String own : new String[] { "azerty", "board-wheel", PerApp.SAME }) {
			p.edit().putString("last", "azerty,bepo").putString(PerApp.key("com.exemple", PerApp.LAYOUT), own).commit();
			body.removeAllViews();
			((Ui) f("ui")).begin(body);
			call("app", ClassParameter.from(String.class, "com.exemple"));
			told(body, own.equals(PerApp.SAME) ? "Comme partout" : Store.layout(c, own).name);
		}
	}

	/** Fonts of emojis: the application's name is told as such, a colored file that is no font is refused and leaves nothing. */
	@Test
	public void theFontsOfTheEmojis() throws Exception {
		open(1170);
		for (String id : new String[] { EmojiStyle.PHONE, EmojiStyle.APPLICATION, EmojiStyle.OWN }) {
			if (id.equals(EmojiStyle.OWN)) assertTrue(
				(
					(File) ReflectionHelpers.callStaticMethod(EmojiStyle.class, "own", ClassParameter.from(Context.class, a))
				).createNewFile()
			);
			p.edit().putString(EmojiStyle.STYLE, id).commit();
			LinearLayout body = (LinearLayout) f("body");
			body.removeAllViews();
			Ui ui = (Ui) f("ui");
			ui.begin(body);
			new EmojiStyles(ui, null, null);
			String said = ReflectionHelpers.getStaticField(
				EmojiStyles.class,
				id.equals(EmojiStyle.PHONE) ? "SAID_PHONE" : id.equals(EmojiStyle.APPLICATION) ? "SAID_APPLICATION" : "SAID_OWN"
			);
			told(body, said);
		}
		EmojiStyle.changed = null;
	}
}

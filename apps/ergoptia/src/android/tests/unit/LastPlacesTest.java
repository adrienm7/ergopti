package keyboard;

import static org.junit.Assert.*;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;

/** What a list, a cell and a small screen do at their last place: a row not full, a finger that turns back, an old Android. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class LastPlacesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- A copy under a finger -----

	/** What a cell asks for. */
	private static final class Told implements ClipCell.Host {

		final List<String> all = new ArrayList<>();

		public void take(Clips.Clip k) {
			all.add("take");
		}

		public int place(Clips.Clip k) {
			return 0;
		}

		public void actions(Clips.Clip k, View near) {
			all.add("actions");
		}

		public void pin(Clips.Clip k) {
			all.add("pin");
		}

		public void delete(Clips.Clip k) {
			all.add("delete");
		}
	}

	private static void touch(View w, int action, float x, float y) {
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, x, y, 0);
		w.onTouchEvent(e);
		e.recycle();
	}

	/** Only a finger that goes sideways and far moves a copy; a gesture Android takes back changes nothing. */
	@Test
	public void aFingerOnACopy() {
		Told told = new Told();
		ClipCell cell = new ClipCell(c, Palette.of(c), new Clips(c, null), new ClipApps(c), ClipCell.LINES, 8, told);
		android.widget.FrameLayout f = new android.widget.FrameLayout(c);
		f.addView(cell, 300, 100);
		Clips.Clip k = new Clips.Clip();
		char[] long_ = new char[900];
		Arrays.fill(long_, 'a');
		k.text = new String(long_);
		cell.show(k);
		assertTrue("a long text is cut", cell.getContentDescription().length() < 600);
		f.measure(View.MeasureSpec.makeMeasureSpec(300, 1 << 30), View.MeasureSpec.makeMeasureSpec(100, 1 << 30));
		f.layout(0, 0, 300, 100);
		float[][][] moves = {
			{ { 150, 90 } },
			{ { 152, 50 } },
			{ { 250, 200 } },
			{
				{ 230, 50 },
				{ 160, 50 },
			},
			{
				{ 230, 50 },
				{ 290, 50 },
			},
			{
				{ 70, 50 },
				{ 10, 50 },
			},
		};
		String[] asked = { "[]", "[]", "[]", "[]", "[pin]", "[delete]" };
		for (int i = 0; i < moves.length; i++) for (int end : new int[] {
			MotionEvent.ACTION_UP,
			MotionEvent.ACTION_CANCEL,
		}) {
			told.all.clear();
			touch(cell, MotionEvent.ACTION_DOWN, 150, 50);
			float[] last = null;
			for (float[] to : moves[i]) touch(cell, MotionEvent.ACTION_MOVE, (last = to)[0], to[1]);
			if (i > 2) assertEquals("it follows the finger", last[0] - 150, cell.getTranslationX(), .01);
			else assertEquals(0, cell.getTranslationX(), 0);
			touch(cell, end, last[0], last[1]);
			told.all.remove("take");
			assertEquals("move " + i + " end " + end, end == MotionEvent.ACTION_UP ? asked[i] : "[]", told.all.toString());
			cell.animate().cancel();
			cell.setTranslationX(0);
		}
		touch(cell, MotionEvent.ACTION_OUTSIDE, 0, 0);
		assertEquals(0, cell.getTranslationX(), 0);
	}

	// ----- Lists -----

	/** A title and a layout are two kinds of lines, and each serves again for its own kind alone. */
	@Test
	public void theLinesOfTheLayouts() {
		Groups.Group g = new Groups.Group("Titre");
		for (String s : new String[] { "un", "deux" }) {
			Store.Item t = new Store.Item();
			t.id = t.name = s;
			t.lang = s.equals("un") ? "fr" : "";
			t.source = "Personnelle";
			g.items.add(t);
		}
		Rows r = new Rows(c, "un", Palette.of(c), 8, null);
		r.show(java.util.Collections.singletonList(g));
		assertEquals(3, r.getCount());
		assertEquals(2, r.getViewTypeCount());
		assertFalse(r.areAllItemsEnabled() || r.isEnabled(1));
		assertEquals("Titre", r.getItem(0));
		View title = r.getView(0, null, null),
			line = r.getView(1, null, null);
		assertSame(title, r.getView(0, title, null));
		assertEquals("un, Français, choisie", String.valueOf(line.getContentDescription()));
		assertTrue(line.isSelected());
		assertSame(line, r.getView(2, line, null));
		assertEquals("deux, Personnelle", String.valueOf(line.getContentDescription()));
		assertFalse(line.isSelected());
	}

	/** The title of a day opens each day once, whatever the order, and the pinned ones come under theirs. */
	@Test
	public void theDaysOfTheCopies() {
		long day = 24 * 3600 * 1000L,
			now = 1_760_000_000_000L;
		List<Clips.Clip> l = new ArrayList<>();
		long[] when = { now, now + 1000, now - day, now - day + 1, now + 2 * day };
		for (int i = 0; i < when.length + 2; i++) {
			Clips.Clip k = new Clips.Clip();
			k.text = "" + i;
			k.pinned = i < 2;
			k.at = i < 2 ? now : when[i - 2];
			l.add(k);
		}
		ClipRows r = new ClipRows(c, Palette.of(c), new Clips(c, null), new ClipApps(c), ClipCell.DAYS, 200, 8, new Told());
		r.show(l);
		assertEquals("four titles and seven copies", 11, r.getCount());
		for (int i = 0; i < r.getCount(); i++) assertNotNull(r.getItem(i));
	}

	// ----- What a theme and a mode change -----

	/** The keys of a preview have an edge only where the theme draws one. */
	@Test
	public void theEdgeOfAPreview() {
		int[] seen = new int[2];
		for (int edge = 0; edge < 2; edge++) {
			prefs()
				.edit()
				.putString(Palette.EDGE, edge == 0 ? "none" : Shared.Choices.EDGE_ID[0])
				.putInt(Palette.EDGE_WIDTH, 4)
				.commit();
			Page page = new Page(c, Palette.of(c), 600) {
				int height() {
					return 0;
				}

				void entered() {}
			};
			for (boolean tab : new boolean[] { false, true }) {
				Page.Picture p = page.new Picture(Icons.PIN, "Épingler", 0xff808080);
				p.tab = tab;
				p.layout(0, 0, 80, 80);
				p.setPressed(true);
				Bitmap pressed = AccessTest.drawn(p);
				p.setPressed(false);
				Bitmap rest = AccessTest.drawn(p);
				assertFalse("the finger is seen", pressed.sameAs(rest));
				if (!tab) for (int y = 0; y < 80; y++) seen[edge] = 31 * seen[edge] + rest.getPixel(1, y);
				p.setSelected(true);
				assertFalse("the choice is seen", AccessTest.drawn(p).sameAs(rest));
			}
		}
		assertNotEquals("an edge is seen", seen[0], seen[1]);
	}

	/** A wide screen without a choice of its own follows that of the narrow one, once there is one. */
	@Test
	public void theLastColumnOfAWideScreen() {
		SharedPreferences p = prefs();
		p.edit()
			.putBoolean("dead" + Mode.SPLIT.key, true)
			.putString("shape" + Mode.SPLIT.key, "full")
			.commit();
		assertEquals("show", Mode.SPLIT.last(p));
		p.edit()
			.putString("last" + Mode.NARROW.key, "A")
			.commit();
		assertEquals("A", Mode.SPLIT.last(p));
		assertEquals("A", Mode.NARROW.last(p));
		p.edit()
			.putString("last" + Mode.SPLIT.key, "B")
			.commit();
		assertEquals("B", Mode.SPLIT.last(p));
	}

	/** One thing asked of the copies is enough for the filter to be one. */
	@Test
	public void aFilterThatAsksSomething() {
		assertTrue(new ClipFilter().empty());
		for (int i = 0; i < 4; i++) {
			ClipFilter f = new ClipFilter();
			if (i == 0) f.typed("a");
			if (i == 1) f.app = "org.web";
			if (i == 2) f.group = "Travail";
			if (i == 3) f.days(0, 1);
			assertFalse("" + i, f.empty());
		}
	}

	// ----- The oldest Android -----

	/** Before Android 9 a title cannot say that it is one: the pages open all the same. */
	@Test
	@Config(sdk = 26)
	public void titlesOnAnOldAndroid() throws Exception {
		Store.choose(c, "board-thumb-fr");
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		assertFalse(p.isFinishing());
		start(1170);
		((Clips) f(k, "clips")).add("un texte");
		prefs().edit().putString("clipStyle", "days").commit();
		k.clips();
		settle();
		fr.draw(new Canvas(Bitmap.createBitmap(300, 300, Bitmap.Config.ARGB_8888)));
		assertEquals(3, fr.getChildCount());
	}
}

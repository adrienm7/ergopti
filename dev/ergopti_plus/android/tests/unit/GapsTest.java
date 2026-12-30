package keyboard;

import android.graphics.Rect;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ListView;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;

/** One distance everywhere in what takes the place of the keys: around it, between its rows, its buttons and its cards. */
public class GapsTest extends Bench {

	private static final Object[][] SCREENS = {
		{ "w360dp-h740dp-port-480dpi", 1080, "narrow" },
		{ "w411dp-h914dp-port-420dpi", 1080, "phone" },
		{ "w914dp-h411dp-land-420dpi", 2400, "side" },
		{ "w840dp-h900dp-xhdpi", 1680, "unfolded" },
	};

	private Rect in(ViewGroup page, View v) {
		Rect r = new Rect(0, 0, v.getWidth(), v.getHeight());
		page.offsetDescendantRectToMyCoords(v, r);
		// What is drawn: a chip leaves a part of what it takes to the finger alone.
		if (v.getBackground() instanceof android.graphics.drawable.InsetDrawable) {
			Rect p = new Rect();
			v.getBackground().getPadding(p);
			r.top += p.top;
			r.bottom -= p.bottom;
		}
		return r;
	}

	/** The parts of a row that are seen, from left to right. */
	private static List<View> parts(View row) {
		List<View> l = new ArrayList<View>();
		if (row instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) row).getChildCount(); i++) {
			View v = ((ViewGroup) row).getChildAt(i);
			if (v.getVisibility() == View.VISIBLE && v.getWidth() > 0) l.add(v);
		}
		return l;
	}

	private void even(String said, Page page) {
		int gap = page.gap,
			high = page.getHeight(),
			wide = page.getWidth();
		List<View> rows = parts(page);
		Rect last = null;
		for (View row : rows) {
			View line = row instanceof android.widget.HorizontalScrollView ? ((ViewGroup) row).getChildAt(0) : row;
			boolean flat = row instanceof android.widget.FrameLayout && !(row instanceof android.widget.HorizontalScrollView);
			List<View> parts = flat || (page instanceof Emojis && line != row) ? new ArrayList<View>() : parts(line);
			Rect all = in(page, row);
			if (!parts.isEmpty()) {
				Rect first = in(page, parts.get(0));
				Assert.assertEquals(said + ": left of a row", gap, first.left, 1);
				all.top = first.top;
				all.bottom = first.bottom;
				for (int i = 1; i < parts.size(); i++) Assert.assertEquals(
					said + ": between two of a row",
					gap,
					in(page, parts.get(i)).left - in(page, parts.get(i - 1)).right,
					1
				);
				if (line == row) Assert.assertEquals(
					said + ": right of a row",
					wide - gap,
					in(page, parts.get(parts.size() - 1)).right,
					1
				);
			} else Assert.assertTrue(said + ": the sides", all.left == gap && all.right == wide - gap);
			Assert.assertEquals(said + ": above a row", gap, last == null ? all.top : all.top - last.bottom, 1);
			last = all;
		}
		Assert.assertEquals(said + ": below", gap, high - last.bottom, 1);
	}

	/** The cards of a list, from one to the next and to the edges of the page. */
	private void cards(String said, Page page, ListView list) {
		Rect above = null;
		for (int i = 0; i < list.getChildCount(); i++) {
			List<View> cells = parts(list.getChildAt(i));
			if (cells.isEmpty()) continue;
			Rect first = in(page, cells.get(0));
			Assert.assertEquals(said + ": left of the cards", page.gap, first.left, 1);
			for (int c = 1; c < cells.size(); c++) Assert.assertEquals(
				said + ": between cards",
				page.gap,
				in(page, cells.get(c)).left - in(page, cells.get(c - 1)).right,
				1
			);
			if (above != null) Assert.assertEquals(said + ": under a card", page.gap, first.top - above.bottom, 1);
			above = first;
		}
	}

	private void settled() {
		for (int i = 0; i < 2; i++) {
			lay();
			org.robolectric.shadows.ShadowLooper.idleMainLooper();
		}
		lay();
	}

	@Test
	public void everyPageHasOneDistance() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putBoolean(Web.ON, true).commit();
		for (Object[] screen : SCREENS) {
			org.robolectric.RuntimeEnvironment.setQualifiers((String) screen[0]);
			start((Integer) screen[1]);
			Clips clips = (Clips) f(k, "clips");
			for (String s : new String[] {
				"un texte",
				"https://ergopti.fr",
				"encore un texte copié",
				"#ff8800",
				"deux",
				"trois",
			})
				clips.add(s);
			String said = (String) screen[2];
			Runnable[] pages = { k::clips, k::emojis, k::list, () -> k.tool(9) };
			String[] names = { "clips", "emojis", "layouts", "gifs" };
			for (int i = 0; i < pages.length; i++) {
				pages[i].run();
				settled();
				Assert.assertTrue(names[i], fr.getChildCount() > 2);
				Page page = (Page) fr.getChildAt(2);
				shot(fr, "gaps_" + names[i] + "_" + said);
				even(names[i] + " on " + said, page);
				if (i == 0) cards(names[i] + " on " + said, page, KeptTest.list(page));
				k.close();
			}
		}
	}

	private Chooser open(Object[] screen) throws Exception {
		org.robolectric.RuntimeEnvironment.setQualifiers((String) screen[0]);
		start((Integer) screen[1]);
		k.list();
		settled();
		return (Chooser) fr.getChildAt(2);
	}

	private int seen(Chooser c) {
		ListView list = KeptTest.list(c);
		int n = 0;
		for (int i = 0; i < list.getChildCount(); i++) {
			View row = list.getChildAt(i);
			if (row.getTop() >= 0 && row.getBottom() <= list.getHeight()) n += parts(row).size();
		}
		return n;
	}

	/** The boards of big keys have a filter of their own, and a picture that makes no line taller. */
	@Test
	public void bigBoardsAreDrawnInTheList() throws Exception {
		Chooser c = open(SCREENS[1]);
		int all = c.listed().size(),
			line = KeptTest.list(c).getChildAt(0).getHeight();
		ViewGroup first = (ViewGroup) parts(KeptTest.list(c).getChildAt(0)).get(0);
		Assert.assertEquals("a usual layout has no picture", View.GONE, first.getChildAt(2).getVisibility());
		named(c, "Filtrer : Toutes").performClick();
		settled();
		named(c, "Grandes touches, Peu de touches, bien plus grandes, et d’autres façons d’écrire").performClick();
		settled();
		Assert.assertTrue(c.listed().size() > 10 && c.listed().size() < all);
		for (Store.Item t : c.listed()) Assert.assertTrue(t.id, t.id.startsWith(Big.NAMED));
		Assert.assertTrue(pictures(c) >= 6);
		Assert.assertEquals(line, KeptTest.list(c).getChildAt(0).getHeight());
		shot(fr, "layouts_big");
	}

	private static int pictures(Chooser c) {
		ListView list = KeptTest.list(c);
		int n = 0;
		for (int i = 0; i < list.getChildCount(); i++) for (View cell : parts(list.getChildAt(i)))
			if (((ViewGroup) cell).getChildAt(2).getVisibility() == View.VISIBLE) n++;
		return n;
	}

	/** Enough layouts are seen at once, on a list higher than the keys that leaves the top of the screen alone. */
	@Test
	public void manyLayoutsAreSeen() throws Exception {
		int[] least = { 6, 6, 4, 8 };
		for (int i = 0; i < SCREENS.length; i++) {
			Chooser c = open(SCREENS[i]);
			String said = (String) SCREENS[i][2];
			Assert.assertTrue(said + ": " + seen(c), seen(c) >= least[i]);
			int screen = k.getResources().getDisplayMetrics().heightPixels;
			Assert.assertTrue(said, c.getHeight() >= v.high() && c.getHeight() <= Math.max(v.high(), .71f * screen));

			android.text.Layout hint = ((android.widget.TextView) named(c, "Nom, langue")).getLayout();
			Assert.assertEquals("the hint is read whole on " + said, 0, hint.getEllipsisCount(0));
			for (String menu : new String[] { "Filtrer : Toutes", "Trier : Récentes" }) {
				named(c, menu).performClick();
				settled();
				shot(fr, "layouts_" + said + "_" + menu.substring(0, 3).toLowerCase());
				named(c, "Fermer le menu").performClick();
			}
			named(c, "Nom, langue").performClick();
			settled();
			write("ergo");
			settled();
			shot(fr, "layouts_" + said + "_search");
			Assert.assertTrue(said + ": found " + seen(c), seen(c) >= 3);
			k.close();
			settled();
			Assert.assertEquals("the keys take their height back", v.high(), fr.getHeight() - fr.getPaddingBottom(), 1);
		}
	}
}

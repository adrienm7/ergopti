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
			if (row instanceof ViewGroup && row.getTop() >= 0 && row.getBottom() <= list.getHeight()) n++;
		}
		return n;
	}

	/** The names are read one under the other on every screen: whole, on a line of a comfortable width, its mark in one place. */
	@Test
	public void theNamesAreOneColumn() throws Exception {
		for (Object[] screen : SCREENS) {
			Chooser c = open(screen);
			String said = (String) screen[2];
			float dp = k.getResources().getDisplayMetrics().density;
			ListView list = KeptTest.list(c);
			Assert.assertEquals(said, Shared.Texts.LAYOUTS_RECENT, list.getAdapter().getItem(0));
			Rect mark = null;
			int lines = 0;
			for (int i = 0; i < list.getChildCount(); i++) {
				if (!(list.getChildAt(i) instanceof ViewGroup)) continue;
				ViewGroup line = (ViewGroup) list.getChildAt(i),
					texts = (ViewGroup) line.getChildAt(0);
				Assert.assertTrue(said + ": " + line.getWidth(), line.getWidth() <= 560 * dp + 1);
				Assert.assertEquals(said + ": in the middle", list.getWidth(), line.getLeft() + line.getRight(), 2);
				for (int j = 0; j < 2; j++) {
					android.widget.TextView text = (android.widget.TextView) texts.getChildAt(j);
					for (int n = 0; n < text.getLineCount(); n++) Assert.assertEquals(
						said + ": " + text.getText(),
						0,
						text.getLayout().getEllipsisCount(n)
					);
				}
				Assert.assertTrue(
					said + ": the language under the name",
					texts.getChildAt(1).getTop() >= texts.getChildAt(0).getBottom()
				);
				Rect at = in(c, line.getChildAt(2));
				if (mark != null) Assert.assertEquals(said + ": the place of the mark", mark.left, at.left);
				mark = at;
				lines++;
			}
			Assert.assertTrue(said, lines > 2);
			k.close();
			settled();
		}
	}

	/** The ways of typing that are not a layout of letters have a filter and a title of their own, and say how they write. */
	@Test
	public void bigBoardsHaveTheirGroup() throws Exception {
		Chooser c = open(SCREENS[1]);
		int all = c.listed().size();
		named(c, "Filtrer : Toutes").performClick();
		settled();
		named(c, "Grandes touches, Peu de touches, bien plus grandes, et d’autres façons d’écrire").performClick();
		settled();
		Assert.assertTrue(c.listed().size() > 10 && c.listed().size() < all);
		for (Store.Item t : c.listed()) Assert.assertTrue(t.id, t.id.startsWith(Big.NAMED));
		Assert.assertEquals(Shared.Texts.LAYOUTS_OTHERS, KeptTest.list(c).getAdapter().getItem(0));
		String first = String.valueOf(KeptTest.list(c).getChildAt(1).getContentDescription());
		Assert.assertTrue(first, first.contains(c.listed().get(0).source));
		shot(fr, "layouts_big");
	}

	/** Enough layouts are seen at once, on a list higher than the keys that leaves the top of the screen alone. */
	@Test
	public void manyLayoutsAreSeen() throws Exception {
		int[] least = { 5, 6, 2, 6 };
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

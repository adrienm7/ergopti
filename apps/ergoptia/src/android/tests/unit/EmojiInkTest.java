package keyboard;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** Every emoji is drawn whole in its cell: what it draws there is what it draws where nothing can cut it. */
@Config(qualifiers = "w411dp-h914dp-port-420dpi")
public class EmojiInkTest extends Bench {

	private static final int WIDE = 3;

	private Bitmap drawn(EmojiRows.Cell cell, int side, boolean free) {
		int width = free ? WIDE * side : side;
		Bitmap b = Bitmap.createBitmap(width, width, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(b);
		// The cell clips itself as its parents do; the free drawing is that of its text alone, with room all around.
		if (free) {
			c.translate(side, side);
			cell.onDraw(c);
		} else cell.draw(c);
		return b;
	}

	/** How much is drawn, by the opacity of each point. */
	private static long ink(Bitmap b) {
		int[] all = new int[b.getWidth() * b.getHeight()];
		b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
		long sum = 0;
		for (int p : all) sum += p >>> 24;
		return sum;
	}

	/** Whether something is drawn on the very edge, where what is cut always is. */
	private static boolean edged(Bitmap b) {
		int last = b.getWidth() - 1;
		for (int i = 0; i <= last; i++) if (
			(b.getPixel(0, i) | b.getPixel(last, i) | b.getPixel(i, 0) | b.getPixel(i, last)) >>> 24 != 0
		) return true;
		return false;
	}

	@Test
	public void noneIsCut() throws Exception {
		start(1080);
		int side = Math.round(EmojiRows.CELL * k.getResources().getDisplayMetrics().density),
			seen = 0;
		EmojiRows.Cell cell = new EmojiRows.Cell(k, new EmojiRows.Brush(k, v.colors));
		cell.setLayoutParams(new android.view.ViewGroup.LayoutParams(side, side));
		StringBuilder cut = new StringBuilder();
		java.util.List<String> all = new java.util.ArrayList<String>();
		for (Emoji.Group g : Emoji.catalog(k).groups) for (Emoji e : g.emojis) all.add(e.text);
		// What a phone draws as two or three when it does not know them, which is wider than the cell.
		all.addAll(java.util.Arrays.asList("🧑\u200d🚀", "🧑\u200d🤝\u200d🧑", "WWWWW", "🫡"));
		for (String s : all) {
			cell.write(s);
			int exact = View.MeasureSpec.makeMeasureSpec(side, View.MeasureSpec.EXACTLY);
			cell.measure(exact, exact);
			cell.layout(0, 0, side, side);
			long whole = ink(drawn(cell, side, true)),
				own = ink(drawn(cell, side, false));
			Assert.assertTrue(s, whole > 0);
			seen++;
			if (own != whole || edged(drawn(cell, side, false))) cut
				.append(' ')
				.append(s)
				.append(' ')
				.append((100 * own) / whole)
				.append(" %");
		}
		Assert.assertTrue("" + seen, seen > 1000);
		Assert.assertEquals("", cut.toString());
	}
}

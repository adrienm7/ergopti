package keyboard;

import android.content.Context;
import android.view.View;
import android.widget.LinearLayout;
import java.util.List;

/** The skin tones of one emoji, next to it. */
final class EmojiTones extends Floating {

	interface Host {
		void tone(Emoji e, String written);
	}

	private static final int TONES = 5;

	EmojiTones(Context c, Palette colors, final Emoji e, List<String> written, View near, final Host host) {
		super(c, colors, near, "Fermer les couleurs de peau");
		int cell = (int) (EmojiRows.CELL * dp);
		LinearLayout rows = new LinearLayout(c);
		rows.setOrientation(LinearLayout.VERTICAL);
		LinearLayout row = null;
		// Two persons have a tone each: one row for each tone of the first, under the emoji without any.
		int columns = written.size() > TONES + 1 ? TONES : TONES + 1,
			first = written.size() > TONES + 1 ? 1 : 0;
		EmojiRows.Brush brush = new EmojiRows.Brush(c, colors);
		for (int i = 0; i < written.size(); i++) {
			if (row == null || (i - first) % columns == 0) rows.addView((row = new LinearLayout(c)));
			EmojiRows.Cell b = new EmojiRows.Cell(c, brush);
			b.show(e, written.get(i));
			b.emoji = null; // No corner here.
			final String text = written.get(i);
			Ui.tap(
				b,
				new OnClickListener() {
					public void onClick(View v) {
						close();
						host.tone(e, text);
					}
				}
			);
			row.addView(b, new LinearLayout.LayoutParams(cell, cell));
		}
		hold(rows);
	}
}

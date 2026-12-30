package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** The places of the keyboard to choose from, each with its picture: over the keys, and in the settings. */
final class Stands extends LinearLayout {

	interface Host {
		void chosen(String where);
	}

	/** A tile and its picture, in dp; under the width of FOUR, the tiles make two rows. */
	private static final int TILE = 88,
		PICTURE = 34,
		GAP = 8,
		ROUND = 12,
		FOUR = 340;

	private final float dp;

	private final java.util.List<View> tiles = new java.util.ArrayList<View>();
	private int across;

	/** @param page Whether they stand in the settings rather than over the keys, whose colors differ. */
	Stands(Context c, Palette colors, boolean page, Stand now, final Host host) {
		super(c);
		dp = getResources().getDisplayMetrics().density;
		setOrientation(VERTICAL);
		setGravity(Gravity.CENTER);
		for (int i = 0; i < Stand.PLACES.length; i++) {
			final String where = Stand.PLACES[i];
			boolean on = where.equals(now.where());
			int fill = page ? (on ? colors.strong : colors.tint) : on ? colors.contrastOnBack() : colors.key,
				ink = page ? (on ? colors.strongInk : colors.text) : on ? colors.onInk : colors.ink;
			LinearLayout tile = new LinearLayout(c);
			tile.setOrientation(VERTICAL);
			tile.setGravity(Gravity.CENTER_HORIZONTAL);
			tile.setPadding(px(4), px(12), px(4), px(8));
			tile.setMinimumHeight(px(TILE));
			tile.setBackground(
				new android.graphics.drawable.RippleDrawable(
					android.content.res.ColorStateList.valueOf(Palette.clear(ink, 60)),
					Ui.shape(fill, px(ROUND)),
					null
				)
			);
			ink = Palette.readable(ink, fill, Palette.TEXT);
			tile.addView(new Screen(c, where, now.wide, ink));
			TextView t = new TextView(c);
			t.setText(Stand.NAMES[i]);
			t.setTextSize(14);
			t.setTextColor(ink);
			t.setGravity(Gravity.CENTER);
			LayoutParams under = new LayoutParams(-1, -2);
			under.topMargin = px(6);
			tile.addView(t, under);
			tile.setSelected(on);
			tile.setContentDescription(Stand.NAMES[i] + (on ? ", choisi" : ""));
			Ui.tap(
				tile,
				new Act() {
					void run() {
						host.chosen(where);
					}
				}
			);
			tiles.add(tile);
		}
		arrange(Stand.PLACES.length);
	}

	/** So many tiles in each row. */
	private void arrange(int across) {
		if (across == this.across) return;
		this.across = across;
		for (int i = 0; i < getChildCount(); i++) ((LinearLayout) getChildAt(i)).removeAllViews();
		removeAllViews();
		LinearLayout row = null;
		for (int i = 0; i < tiles.size(); i++) {
			if (i % across == 0) {
				row = new LinearLayout(getContext());
				addView(row, new LayoutParams(-1, -2));
			}
			LayoutParams p = new LayoutParams(0, -1, 1);
			// Only between the tiles, so that their edges line up with what stands above and below.
			p.setMargins(i % across == 0 ? 0 : px(GAP), i < across ? 0 : px(GAP), 0, 0);
			row.addView(tiles.get(i), p);
		}
	}

	@Override
	protected void onMeasure(int w, int h) {
		arrange(MeasureSpec.getSize(w) / dp >= FOUR ? Stand.PLACES.length : Stand.PLACES.length / 2);
		super.onMeasure(w, h);
	}

	/** The same over the keys, with the way to the settings that make the keyboard wider or higher. */
	static final class Over extends ScrollView {

		Over(Context c, Palette colors, Stand now, Host host, final Runnable settings) {
			super(c);
			float dp = getResources().getDisplayMetrics().density;
			setBackgroundColor(colors.back);
			setFillViewport(true);
			setClickable(true);
			LinearLayout l = new LinearLayout(c);
			l.setOrientation(VERTICAL);
			l.setGravity(Gravity.CENTER);
			int in = Math.round(GAP * dp);
			l.setPadding(in, in, in, in);
			l.addView(new Stands(c, colors, false, now, host), new LinearLayout.LayoutParams(-1, -2));
			TextView more = new TextView(c);
			String size = "Régler sa taille";
			more.setText(size);
			more.setTextSize(16);
			more.setTextColor(colors.contrastOnBack());
			more.setGravity(Gravity.CENTER);
			more.setMinHeight(Math.round(48 * dp));
			more.setPadding(2 * in, 0, 2 * in, 0);
			Ui.tap(
				more,
				new Act() {
					void run() {
						settings.run();
					}
				}
			);
			l.addView(more, new LinearLayout.LayoutParams(-2, -2));
			addView(l, new LayoutParams(-1, -2));
		}
	}

	private int px(float v) {
		return Math.round(v * dp);
	}

	/** A small screen with its keyboard. */
	private static final class Screen extends View {

		private static final float LINE = 1.6f;
		private final String where;
		private final boolean wide;
		private final float dp;
		private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

		Screen(Context c, String where, boolean wide, int ink) {
			super(c);
			this.where = where;
			this.wide = wide;
			dp = getResources().getDisplayMetrics().density;
			p.setColor(ink);
			p.setStrokeWidth(LINE * dp);
		}

		@Override
		protected void onMeasure(int w, int h) {
			setMeasuredDimension(Math.round((wide ? PICTURE * 1.2f : PICTURE * .62f) * dp), Math.round(PICTURE * dp));
		}

		@Override
		protected void onDraw(Canvas c) {
			float in = (LINE * dp) / 2,
				w = getWidth(),
				h = getHeight(),
				room = w - 6 * in,
				size = where.equals(Stand.FULL) ? 1 : wide ? .5f : .68f,
				left = where.equals(Stand.RIGHT) ? room * (1 - size) : where.equals(Stand.FLOAT) ? (room * (1 - size)) / 2 : 0,
				low = where.equals(Stand.FLOAT) ? h * .18f : 0;
			p.setStyle(Paint.Style.STROKE);
			c.drawRoundRect(in, in, w - in, h - in, 3 * dp, 3 * dp, p);
			p.setStyle(Paint.Style.FILL);
			c.drawRoundRect(3 * in + left, h * .6f - low, 3 * in + left + room * size, h - 3 * in - low, dp, dp, p);
		}
	}

	// ----- In the settings -----

	/** The card of the settings; `again` shows the page anew. */
	static void settings(final Ui ui, final boolean wide, final Act again) {
		final Stand s = new Stand(ui.prefs, wide);
		ui.card(
			"À une main ou flottant",
			wide
				? "Pour l’écran déplié. Tant que rien n’est choisi ici, il fait comme l’écran étroit."
				: "Pousse le clavier d’un côté, ou le place dans une petite fenêtre. Un bouton de la barre fait la même chose."
		);
		Stands tiles = new Stands(
			ui.a,
			Palette.of(ui.a),
			true,
			s,
			new Host() {
				public void chosen(String where) {
					s.use(where);
					again.run();
				}
			}
		);
		tiles.setPadding(0, ui.px(10), 0, ui.px(10));
		ui.put(tiles);
		String where = s.where();
		if (where.equals(Stand.LEFT) || where.equals(Stand.RIGHT)) ui.slider(
			"Largeur à une main",
			"",
			s.sideWidth(),
			Stand.LEAST,
			Stand.MOST,
			4,
			number(s, Stand.SIDE_WIDTH, 1)
		);
		if (s.floats()) {
			ui.slider(
				"Largeur de la fenêtre",
				"",
				s.floatWidth(),
				Stand.LEAST,
				Stand.MOST,
				4,
				number(s, Stand.FLOAT_WIDTH, 1)
			);
			ui.slider(
				"Hauteur de ses touches",
				" %",
				s.floatKeys(),
				Stand.KEYS_LEAST,
				Stand.KEYS_MOST,
				5,
				number(s, Stand.FLOAT_KEYS, 1)
			);
			int share = Stand.END / 100;
			ui.slider("Place, de gauche à droite", " %", s.floatX() / share, 0, 100, 1, number(s, Stand.FLOAT_X, share));
			ui.slider("Place, de haut en bas", " %", s.floatY() / share, 0, 100, 1, number(s, Stand.FLOAT_Y, share));
			ui.note("La barre sous le clavier le déplace ; le coin en bas à droite change sa taille.");
		}
		if (s.chosen()) ui.button(
			wide ? "Comme l’écran étroit" : "Remettre d’origine",
			false,
			new Act() {
				void run() {
					s.forget();
					again.run();
				}
			}
		);
	}

	private static Ui.Number number(final Stand s, final String name, final int times) {
		return new Ui.Number() {
			public void chosen(int value) {
				s.set(name, value * times);
			}
		};
	}
}

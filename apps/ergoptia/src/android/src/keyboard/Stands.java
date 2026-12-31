package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** The modes of the keyboard to choose from (Shared.Modes), each with its picture: over the keys, and in the settings. */
final class Stands extends LinearLayout {

	interface Host {
		void chosen(String mode);
		/** The handles that size the keyboard, or null where there is no keyboard under them. */
		Act resizes();
	}

	/**
	 * A tile and its picture, in dp, and the picture of a narrow keyboard, where three rows of tiles must stand over the
	 * keys; above the width of ALL the tiles make one row, under that of THREE, three.
	 */
	private static final int TILE = 72,
		PICTURE = 34,
		SMALL = 22,
		GAP = 8,
		ROUND = 12,
		ALL = 760,
		THREE = 300;

	private final float dp;

	private final java.util.List<View> tiles = new java.util.ArrayList<View>();
	private int across;
	private final Palette colors;
	private final boolean page;

	/**
	 * @param page Whether they stand in the settings rather than over the keys, whose colors differ.
	 * @param parts Whether two halves fit on this screen.
	 */
	Stands(Context c, Palette colors, boolean page, Stand now, boolean parts, final Host host) {
		super(c);
		dp = getResources().getDisplayMetrics().density;
		this.colors = colors;
		this.page = page;
		setOrientation(VERTICAL);
		setGravity(Gravity.CENTER);
		for (int i = 0; i < Shared.Modes.MODES_ID.length; i++) {
			final String mode = Shared.Modes.MODES_ID[i];
			String name = Shared.Modes.MODES_NAME[i];
			boolean on = mode.equals(now.mode()),
				free = parts || on || !mode.equals(Modes.THUMBS);
			View tile = tile(
				new Screen(
					c,
					now.posture.wide() ? Shared.Modes.MODES_WIDE[i] : Shared.Modes.MODES_NARROW[i],
					now.posture.wide()
				),
				name,
				on,
				new Act() {
					void run() {
						host.chosen(mode);
					}
				}
			);
			tile.setSelected(on);
			if (on) tile.setContentDescription(Shared.Modes.TEXTS_CHOSEN.replace("{name}", name));
			if (!free) {
				tile.setEnabled(false);
				// Its reason is written in full under the tiles.
				tile.setAlpha(Shared.Modes.DRAWN_FAINT / 100f);
				tile.setContentDescription(Shared.Modes.TEXTS_NO_THUMBS);
			}
			tiles.add(tile);
		}
		if (host.resizes() != null) tiles.add(
			tile(new Ui.Picture(c, Icons.SIZE, ink(false), px(PICTURE)), Shared.Modes.TEXTS_RESIZE, false, host.resizes())
		);
		arrange(tiles.size());
	}

	private int fill(boolean on) {
		return page ? (on ? colors.strong : colors.tint) : on ? colors.contrastOnBack() : colors.key;
	}

	private int ink(boolean on) {
		int ink = page ? (on ? colors.strongInk : colors.text) : on ? colors.onInk : colors.ink;
		return Palette.readable(ink, fill(on), Palette.TEXT);
	}

	private View tile(View picture, String name, boolean on, Act act) {
		LinearLayout tile = new LinearLayout(getContext());
		tile.setOrientation(VERTICAL);
		tile.setGravity(Gravity.CENTER);
		tile.setBackground(
			new android.graphics.drawable.RippleDrawable(
				android.content.res.ColorStateList.valueOf(Palette.clear(ink(on), 60)),
				Ui.shape(fill(on), px(ROUND)),
				null
			)
		);
		if (picture instanceof Screen) ((Screen) picture).tint(ink(on));
		tile.addView(picture);
		TextView t = new TextView(getContext());
		t.setText(name);
		t.setTextSize(14);
		t.setTextColor(ink(on));
		t.setGravity(Gravity.CENTER);
		LayoutParams under = new LayoutParams(-1, -2);
		under.topMargin = px(4);
		tile.addView(t, under);
		tile.setContentDescription(name);
		Ui.tap(tile, act);
		return tile;
	}

	/** The height of a tile and of its picture. */
	private void dress(LinearLayout tile, boolean tight) {
		tile.setPadding(px(4), px(tight ? 2 : 8), px(4), px(tight ? 2 : 6));
		tile.setMinimumHeight(px(tight ? Ui.TARGET : TILE));
		View picture = tile.getChildAt(0);
		float tall = tight ? SMALL : PICTURE;
		if (picture instanceof Screen) ((Screen) picture).size(tall);
		else ((Ui.Picture) picture).size(px(tall));
	}

	/** So many tiles in each row. */
	private void arrange(int across) {
		if (across == this.across) return;
		this.across = across;
		boolean tight = !page && across == 2;
		for (View tile : tiles) dress((LinearLayout) tile, tight);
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
		// The last row keeps the width of the others.
		for (int i = tiles.size(); i % across != 0; i++) {
			LayoutParams p = new LayoutParams(0, -1, 1);
			p.leftMargin = px(GAP);
			row.addView(new View(getContext()), p);
		}
	}

	@Override
	protected void onMeasure(int w, int h) {
		float wide = MeasureSpec.getSize(w) / dp;
		arrange(wide >= ALL ? tiles.size() : wide >= THREE ? 3 : 2);
		super.onMeasure(w, h);
	}

	/** The same over the keys, with the way to the settings that make the keyboard wider or higher. */
	static final class Over extends ScrollView {

		Over(Context c, Palette colors, Stand now, boolean parts, Host host, final Runnable settings) {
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
			l.addView(new Stands(c, colors, false, now, parts, host), new LinearLayout.LayoutParams(-1, -2));
			if (!parts) {
				TextView why = new TextView(c);
				why.setText(Shared.Modes.TEXTS_NO_THUMBS);
				why.setTextSize(14);
				why.setTextColor(colors.contrastOnBack());
				why.setGravity(Gravity.CENTER);
				why.setPadding(0, in, 0, 0);
				l.addView(why, new LinearLayout.LayoutParams(-1, -2));
			}
			TextView more = new TextView(c);
			more.setText(Shared.Modes.TEXTS_SIZES);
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

	/** A small screen with the parts of its keyboard. */
	private static final class Screen extends View {

		private static final float LINE = 1.6f;
		/** In hundredths of the screen: left, top, width and height. */
		private final int[][] parts;
		private final boolean wide;
		private final float dp;
		private float tall = PICTURE;
		private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

		Screen(Context c, int[][] parts, boolean wide) {
			super(c);
			this.parts = parts;
			this.wide = wide;
			dp = getResources().getDisplayMetrics().density;
			p.setStrokeWidth(LINE * dp);
		}

		void tint(int ink) {
			p.setColor(ink);
		}

		void size(float tall) {
			this.tall = tall;
			requestLayout();
		}

		@Override
		protected void onMeasure(int w, int h) {
			setMeasuredDimension(Math.round(tall * (wide ? 1.2f : .62f) * dp), Math.round(tall * dp));
		}

		@Override
		protected void onDraw(Canvas c) {
			float in = (LINE * dp) / 2,
				w = getWidth(),
				h = getHeight();
			p.setStyle(Paint.Style.STROKE);
			c.drawRoundRect(in, in, w - in, h - in, 3 * dp, 3 * dp, p);
			p.setStyle(Paint.Style.FILL);
			float x = (w - 6 * in) / 100,
				y = (h - 6 * in) / 100;
			for (int[] k : parts) {
				float left = 3 * in + k[0] * x,
					top = 3 * in + k[1] * y;
				c.drawRoundRect(left, top, left + k[2] * x, top + k[3] * y, dp, dp, p);
			}
		}
	}

	// ----- In the settings -----

	/**
	 * What the page of the settings shows of them.
	 *
	 * @param parts Whether two halves fit on this screen.
	 * @param again Shows the page anew.
	 */
	static void settings(final Ui ui, Posture posture, boolean parts, final Act again) {
		final boolean wide = posture.wide();
		final Stand s = new Stand(ui.prefs, posture);
		ui.note(Shared.Modes.POSTURES_HELP[posture.ordinal()]);
		Stands tiles = new Stands(
			ui.a,
			Palette.of(ui.a),
			true,
			s,
			parts,
			new Host() {
				public void chosen(String mode) {
					s.use(mode);
					again.run();
				}

				public Act resizes() {
					return null;
				}
			}
		);
		tiles.setPadding(0, ui.px(10), 0, ui.px(10));
		ui.put(tiles);
		if (!parts) ui.note(Shared.Modes.TEXTS_NO_THUMBS);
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

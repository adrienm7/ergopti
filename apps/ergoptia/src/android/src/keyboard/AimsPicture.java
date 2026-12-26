package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;
import android.widget.FrameLayout;
import java.util.ArrayList;
import java.util.List;

/** The keyboard with the areas learned over it, and their card in the settings. */
final class AimsPicture extends FrameLayout {

	/** One key: as it is drawn, and as it is touched. */
	static final class Area {

		final RectF drawn, touched;
		final Aims.Spot spot;
		final float unit, row;

		Area(RectF drawn, float[] shift, Aims.Spot spot, float unit, float row) {
			this.drawn = drawn;
			this.spot = spot;
			this.unit = unit;
			this.row = row;
			touched = new RectF(drawn);
			touched.offset(shift[0] * unit, shift[1] * row);
		}
	}

	/** The step at which the edges are looked for, their width and the size of a dot, in dp. */
	private static final float STEP = 1,
		LINE = 1.6f,
		DOT = 3;

	private final KeyboardView keys;
	private final float dp;
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
	private float[] edges = new float[0];

	AimsPicture(Context c, KeyboardView keys) {
		super(c);
		this.keys = keys;
		dp = getResources().getDisplayMetrics().density;
		addView(keys, new LayoutParams(-1, -2));
		keys.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
		setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
	}

	/** Only a picture: a tap on it changes no key. */
	@Override
	public boolean onInterceptTouchEvent(android.view.MotionEvent e) {
		return true;
	}

	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		super.onLayout(changed, l, t, r, b);
		edges = edges(keys.areas(), getWidth(), getHeight(), STEP * dp);
		setContentDescription(said(keys.areas()));
	}

	/** The key an x, y belongs to, as the keyboard itself decides. */
	private static int owner(List<Area> all, float x, float y) {
		int best = -1;
		float least = Float.MAX_VALUE;
		for (int i = 0; i < all.size(); i++) {
			float away = Aims.away(all.get(i).touched, x, y);
			if (away >= least) continue;
			least = away;
			best = i;
		}
		return best;
	}

	/** Short lines wherever the owner changes, over the keys only. */
	static float[] edges(List<Area> all, int w, int h, float step) {
		RectF over = new RectF();
		for (Area a : all) over.union(a.drawn);
		int across = Math.max(0, (int) (Math.min(w, over.right) / step)),
			top = (int) (over.top / step),
			down = Math.max(top, (int) (Math.min(h, over.bottom) / step));
		int[] above = new int[across + 1];
		List<Float> lines = new ArrayList<Float>();
		for (int j = top; j <= down; j++) {
			int left = -1;
			for (int i = (int) (over.left / step); i <= across; i++) {
				float x = i * step,
					y = j * step;
				int now = owner(all, x + step / 2, y + step / 2);
				if (left >= 0 && left != now) line(lines, x, y, x, y + step);
				if (j > top && above[i] != now) line(lines, x, y, x + step, y);
				left = above[i] = now;
			}
		}
		float[] r = new float[lines.size()];
		for (int i = 0; i < r.length; i++) r[i] = lines.get(i);
		return r;
	}

	private static void line(List<Float> to, float... ends) {
		for (float v : ends) to.add(v);
	}

	@Override
	protected void dispatchDraw(Canvas c) {
		super.dispatchDraw(c);
		int ink = Palette.readable(keys.colors.accent, keys.colors.key, Palette.TEXT);
		p.setColor(ink);
		p.setStrokeWidth(LINE * dp);
		p.setStrokeCap(Paint.Cap.ROUND);
		c.drawLines(edges, p);
		for (Area a : keys.areas())
			if (a.spot != null) c.drawCircle(
				a.drawn.centerX() + a.spot.x * a.unit,
				a.drawn.centerY() + a.spot.y * a.row,
				DOT * dp,
				p
			);
	}

	/** What the picture shows, in words. */
	static String said(List<Area> all) {
		float x = 0,
			y = 0;
		int n = 0;
		for (Area a : all)
			if (a.spot != null) {
				x += a.spot.x * a.spot.n;
				y += a.spot.y * a.spot.n;
				n += a.spot.n;
			}
		if (n == 0) return "Image du clavier et de ses zones : aucun appui appris";
		String side = x / n > SLIGHT ? "à droite" : x / n < -SLIGHT ? "à gauche" : "",
			height = y / n > SLIGHT ? "en bas" : y / n < -SLIGHT ? "en haut" : "";
		return (
			"Image du clavier et de ses zones : les doigts se posent " +
			(side.isEmpty() && height.isEmpty()
				? "au milieu des touches"
				: "plutôt " + height + (side.isEmpty() || height.isEmpty() ? "" : ", ") + side + " des touches")
		);
	}

	/** Less than this from the middle, in keys, is the middle. */
	private static final float SLIGHT = .04f;

	// ----- In the settings -----

	/** @param keys A keyboard to draw, as the user has it on this screen. */
	static void settings(final Ui ui, final KeyboardView keys, final Act again) {
		boolean on = ui.prefs.getBoolean(Aims.ON, true);
		ui.card(
			"Zones apprises",
			"Le clavier retient où se pose le doigt sur chaque touche, puis décale les zones, jamais le dessin. Tout reste sur l’appareil ; rien n’est appris dans un mot de passe."
		);
		ui.toggle("Apprendre où se posent les doigts", "", Aims.ON, true, again);
		if (!on) return;
		AimsPicture picture = new AimsPicture(ui.a, keys);
		FrameLayout around = new FrameLayout(ui.a);
		around.setPadding(0, ui.px(10), 0, ui.px(6));
		picture.setBackground(Ui.shape(Palette.of(ui.a).back, ui.px(12)));
		picture.setClipToOutline(true);
		around.addView(picture, new LayoutParams(-1, -2));
		ui.put(around);
		ui.note("Trait : la zone qui compte pour chaque touche. Point : là où le doigt se pose en moyenne.");
		int n = keys.aims.touches();
		ui.note(
			n < Aims.LEAST
				? n + " appuis retenus ici ; les zones bougent à partir de " + Aims.LEAST + "."
				: n + " appuis retenus ici : les zones suivent les doigts."
		);
		ui.button(
			"Oublier ces appuis",
			false,
			new Act() {
				void run() {
					Aims.forget(ui.a);
					again.run();
				}
			}
		);
	}

	/** The keyboard this screen shows, without its bar. */
	static KeyboardView shown(Ui ui, boolean wide, KeyboardView.Host host) {
		String where = new Stand(ui.prefs, wide).where();
		KeyboardView k = new KeyboardView(ui.a, host);
		k.stand(where, 1);
		k.barless = true;
		k.preview(where.equals(Stand.FULL) ? Mode.now(ui.prefs, wide) : Mode.NARROW);
		k.setLayout(Store.layout(ui.a));
		return k;
	}
}

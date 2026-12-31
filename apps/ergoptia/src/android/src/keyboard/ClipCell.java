package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.Drawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** One copied text: a tap pastes it, a long press opens its actions, a swipe pins or deletes it. */
final class ClipCell extends LinearLayout {

	/** A longer text is shown in part. */
	private static final int LONG = 1000;

	interface Host {
		void take(Clips.Clip k);
		/** The place of a text among those chosen together, from 1; 0 when it is not chosen. */
		int place(Clips.Clip k);
		void actions(Clips.Clip k, View near);
		void pin(Clips.Clip k);
		void delete(Clips.Clip k);
	}

	/** The styles: cards in columns, one line each, or some lines each under their day. */
	static final int CARDS = 0,
		LINES = 1,
		DAYS = 2;
	/** The height of what a card and a line hold, and the least of the third style; with what is around it, a finger's at least. */
	private static final int[] HEIGHTS = { 86, 24, 44 };
	private static final int[] SHOWN = { 3, 1, 3 };
	private static final int PREVIEW = 400;
	private static final float SWIPED = 1 / 3f;

	/** The sign of a kind, the color of a color, and the pin. */
	private final class Sign extends View {

		private String icon;
		private int color;
		private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);

		Sign(Context c) {
			super(c);
			setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
		}

		void show(String icon, int color) {
			this.icon = icon;
			this.color = color;
			setVisibility(icon == null ? GONE : VISIBLE);
			invalidate();
		}

		@Override
		protected void onDraw(Canvas c) {
			float x = getWidth() / 2f,
				y = getHeight() / 2f;
			if (color == 0) {
				Icons.draw(c, icon, x, y, 18 * dp, soft, false);
				return;
			}
			fill.setColor(soft);
			c.drawCircle(x, y, 9 * dp, fill);
			fill.setColor(color);
			c.drawCircle(x, y, 7.5f * dp, fill);
		}
	}

	private final Host host;
	private final Clips clips;
	private final ClipApps apps;
	private final int style, soft, gap;
	private final float round;
	private final Palette colors;
	private final Paint badge = new Paint(Paint.ANTI_ALIAS_FLAG);
	private int place;
	private final float dp;
	private final Sign kind, pin;
	private final TextView text, about;
	private final ImageView picture;
	private Clips.Clip clip;
	/** Whether the links are shown, and given, without their trackers. */
	private final boolean clean;
	private final android.content.SharedPreferences prefs;
	private float downX, downY;
	private boolean swiping;

	ClipCell(Context c, Palette colors, Clips clips, ClipApps apps, int style, int gap, Host host) {
		super(c);
		this.host = host;
		this.clips = clips;
		this.apps = apps;
		this.style = style;
		this.colors = colors;
		badge.setTextAlign(Paint.Align.CENTER);
		dp = getResources().getDisplayMetrics().density;
		soft = Palette.readable(colors.dim, colors.key, Palette.TEXT);
		round = Page.round(c);
		prefs = Store.prefs(c);
		clean = prefs.getBoolean(ClipLinks.ON, Shared.Defaults.CLIP_CLEAN);
		this.gap = gap;
		setBackground(colors.edged(colors.key, round, dp));
		setMinimumHeight(high());
		setPadding(gap, gap, gap, gap);
		kind = new Sign(c);
		pin = new Sign(c);
		text = line(c, 15, Palette.readable(colors.ink, colors.key, Palette.TEXT));
		text.setMaxLines(SHOWN[style]);
		about = line(c, 12, soft);
		about.setSingleLine();
		about.setCompoundDrawablePadding((int) (6 * dp));
		picture = new ImageView(c);
		picture.setScaleType(ImageView.ScaleType.CENTER_CROP);
		picture.setBackground(Ui.shape(colors.special, 6 * dp));
		picture.setClipToOutline(true);
		place(c);
		Ui.tap(
			this,
			new OnClickListener() {
				public void onClick(View v) {
					ClipCell.this.host.take(clip);
				}
			}
		);
		setOnLongClickListener(
			new OnLongClickListener() {
				public boolean onLongClick(View v) {
					ClipCell.this.host.actions(clip, v);
					return true;
				}
			}
		);
	}

	int high() {
		return Math.max((int) (Page.TOUCH * dp), (int) (HEIGHTS[style] * dp * Ui.grown(getContext())) + 2 * gap);
	}

	private TextView line(Context c, float size, int color) {
		TextView t = new TextView(c);
		t.setTextSize(size);
		t.setTextColor(color);
		t.setEllipsize(TextUtils.TruncateAt.END);
		t.setGravity(Gravity.CENTER_VERTICAL);
		return t;
	}

	private void place(Context c) {
		int sign = (int) (24 * dp),
			line = (int) (sign * Ui.grown(c));
		if (style == CARDS) {
			setOrientation(VERTICAL);
			LinearLayout head = new LinearLayout(c);
			head.setGravity(Gravity.CENTER_VERTICAL);
			head.addView(about, new LayoutParams(0, line, 1));
			head.addView(kind, new LayoutParams(sign, sign));
			head.addView(pin, new LayoutParams(sign, sign));
			addView(text, new LayoutParams(-1, 0, 1));
			text.setGravity(Gravity.TOP);
			addView(picture, new LayoutParams(-1, 0, 1));
			addView(head, new LayoutParams(-1, -2));
			return;
		}
		setGravity(Gravity.CENTER_VERTICAL);
		LayoutParams p = new LayoutParams((int) (56 * dp), (int) (HEIGHTS[style] * dp)); // A picture has no letters to make larger.
		p.rightMargin = gap;
		addView(picture, p);
		if (style == LINES) {
			addView(kind, new LayoutParams(sign, sign));
			addView(text, new LayoutParams(0, -2, 1));
			addView(pin, new LayoutParams(sign, sign));
			about.setPadding(gap, 0, 0, 0);
			addView(about, new LayoutParams(-2, -2));
			return;
		}
		LinearLayout column = new LinearLayout(c);
		column.setOrientation(VERTICAL);
		column.addView(text);
		column.addView(about);
		addView(column, new LayoutParams(0, -2, 1));
		addView(kind, new LayoutParams(sign, sign));
		addView(pin, new LayoutParams(sign, sign));
	}

	void show(Clips.Clip k) {
		clip = k;
		place = host.place(k);
		setTranslationX(0);
		setAlpha(1);
		ClipKind of = k.kind();
		kind.show(k.sensitive ? Icons.LOCK : of.icon, !k.sensitive && of == ClipKind.COLOR ? ClipKind.color(k.text) : 0);
		pin.show(k.pinned ? Icons.PIN : null, 0);
		boolean masked = Clips.masked(prefs, k),
			seen = !k.picture.isEmpty() && !masked;
		picture.setVisibility(seen ? VISIBLE : GONE);
		picture.setImageBitmap(null);
		if (seen) drawn(k);
		text.setVisibility(seen && style == CARDS ? GONE : VISIBLE);
		String s = seen
			? of.title
			: k.text.length() > LONG
				? Clips.brief(k.text)
				: (clean ? ClipLinks.clean(k.text) : k.text).trim();
		if (masked) s = Clips.seen(prefs, k);
		if (s.length() > PREVIEW) s = s.substring(0, PREVIEW);
		if (style == LINES) s = s.replaceAll("\\s+", " ");
		text.setText(k.name.isEmpty() ? s : named(k.name, s));

		String when = style == DAYS && !k.pinned ? ClipTimes.hour(k.at) : ClipTimes.moment(k.at);
		String from = k.group.isEmpty() ? k.label : k.group;
		about.setText(style == LINES || from.isEmpty() ? when : when + " · " + from);
		Drawable icon = apps.icon(k.app, (int) (16 * dp));
		about.setCompoundDrawablesRelative(icon, null, null, null);
		setContentDescription(
			(k.name.isEmpty() ? "" : k.name + " : ") +
				(k.sensitive ? "Copie sensible : " : of == ClipKind.TEXT || seen ? "" : of.title + " : ") +
				(masked ? "masquée" : s) +
				", " +
				when +
				(k.label.isEmpty() ? "" : ", " + k.label) +
				(k.group.isEmpty() ? "" : ", groupe " + k.group) +
				(k.pinned ? ", épinglé" : "") +
				(place > 0 ? ", choisi en position " + place : "")
		);
	}

	private void drawn(final Clips.Clip k) {
		java.io.File f = clips.thumbnail(k);
		if (!Sealed.is(f)) {
			picture.setImageBitmap(apps.picture(f));
			return;
		}
		apps.picture(
			f,
			new ClipApps.Seen() {
				public void picture(android.graphics.Bitmap b) {
					// The cell may show another copy by then.
					if (clip == k) picture.setImageBitmap(b);
				}
			}
		);
	}

	/** The name the user gave, stronger, before the text it stands for. */
	private static CharSequence named(String name, String text) {
		android.text.SpannableString s = new android.text.SpannableString(name + "  " + text);
		s.setSpan(new android.text.style.StyleSpan(android.graphics.Typeface.BOLD), 0, name.length(), 0);
		return s;
	}

	/** A chosen text wears its place, as its order is that of the paste. */
	@Override
	protected void dispatchDraw(Canvas c) {
		super.dispatchDraw(c);
		if (place == 0) return;
		float line = 2 * dp,
			side = 11 * dp,
			x = getWidth() - side - 4 * dp,
			y = side + 4 * dp;
		badge.setColor(colors.accent);
		badge.setStyle(Paint.Style.STROKE);
		badge.setStrokeWidth(line);
		c.drawRoundRect(line / 2, line / 2, getWidth() - line / 2, getHeight() - line / 2, round, round, badge);
		badge.setStyle(Paint.Style.FILL);
		c.drawCircle(x, y, side, badge);
		badge.setColor(Palette.readable(colors.accentInk, colors.accent, Palette.TEXT));
		badge.setTextSize(13 * getResources().getDisplayMetrics().scaledDensity);
		c.drawText("" + place, x, y - (badge.ascent() + badge.descent()) / 2, badge);
	}

	/** A finger that goes sideways moves the cell; past a third of its width, it pins to the right and deletes to the left. */
	@Override
	public boolean onTouchEvent(MotionEvent e) {
		float x = e.getRawX() - downX,
			y = e.getRawY() - downY;
		switch (e.getActionMasked()) {
			case MotionEvent.ACTION_DOWN:
				downX = e.getRawX();
				downY = e.getRawY();
				swiping = false;
				break;
			case MotionEvent.ACTION_MOVE:
				if (
					!swiping &&
					Math.abs(x) > ViewConfiguration.get(getContext()).getScaledTouchSlop() &&
					Math.abs(x) > 2 * Math.abs(y)
				) {
					swiping = true;
					getParent().requestDisallowInterceptTouchEvent(true);
					MotionEvent cancel = MotionEvent.obtain(e);
					cancel.setAction(MotionEvent.ACTION_CANCEL);
					super.onTouchEvent(cancel);
					cancel.recycle();
				}
				if (swiping) {
					setTranslationX(x);
					setAlpha(1 - Math.min(1, Math.abs(x) / getWidth()) / 2);
					return true;
				}
				break;
			case MotionEvent.ACTION_UP:
			case MotionEvent.ACTION_CANCEL:
				if (!swiping) break;
				swiping = false;
				boolean far = e.getActionMasked() == MotionEvent.ACTION_UP && Math.abs(x) > getWidth() * SWIPED;
				if (far && x < 0) host.delete(clip);
				else {
					animate().translationX(0).alpha(1);
					if (far) host.pin(clip);
				}
				return true;
			default:
				break;
		}
		return super.onTouchEvent(e);
	}
}

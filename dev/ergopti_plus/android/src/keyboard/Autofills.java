package keyboard;

import android.annotation.TargetApi;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.drawable.Icon;
import android.os.Bundle;
import android.util.Size;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.InlineSuggestion;
import android.view.inputmethod.InlineSuggestionsRequest;
import android.view.inputmethod.InlineSuggestionsResponse;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.inline.InlineContentView;
import android.widget.inline.InlinePresentationSpec;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.function.Consumer;

/**
 * The codes and the passwords that Android offers to keyboards from its version 11 on, over the bar. Android draws them
 * itself: the keyboard never reads what they hold.
 */
@TargetApi(30)
final class Autofills {

	static final String ON = "autofill";
	static final int SINCE = 30;
	/** More would not fit beside each other on a phone. */
	private static final int MOST = 3;
	/** The narrowest and the widest of them, and the least height that Android's own drawing needs, in dp. */
	private static final int NARROW = 60,
		WIDEST = 240,
		LOWEST = 32,
		CLOSE = 48;

	/** What the services that fill fields read to draw in our colors: the format of androidx.autofill, version 1. */
	private static final String VERSIONS = "androidx.autofill.inline.ui.version:key",
		VERSION = "androidx.autofill.inline.ui.version:v1";

	private final Context c;
	private final float dp;
	private LinearLayout row;
	/** Counts the answers, since those of the field before may still arrive. */
	private int answer;

	Autofills(Context c) {
		this.c = c;
		dp = c.getResources().getDisplayMetrics().density;
	}

	private static Bundle style(String key) {
		Bundle b = new Bundle();
		b.putBoolean(key, true);
		return b;
	}

	static Bundle styles(Context c, Palette colors) {
		Bundle chip = style("view_style"),
			title = style("text_view_style"),
			small = style("text_view_style"),
			all = style("style_v1"),
			r = new Bundle();
		chip.putParcelable("background", Icon.createWithResource(c, R.drawable.chip).setTint(colors.key));
		title.putInt("text_color", Palette.readable(colors.ink, colors.key, Palette.TEXT));
		small.putInt("text_color", Palette.readable(colors.dim, colors.key, Palette.TEXT));
		all.putBundle("chip_style", chip);
		all.putBundle("title_style", title);
		all.putBundle("subtitle_style", small);
		r.putBundle(VERSION, all);
		r.putStringArrayList(VERSIONS, new ArrayList<String>(Collections.singletonList(VERSION)));
		return r;
	}

	/** What the keyboard has room for; null when it has no bar. */
	InlineSuggestionsRequest ask(Palette colors, float bar) {
		int high = (int) (bar - 8 * dp);
		if (high < LOWEST * dp) return null;
		InlinePresentationSpec one = new InlinePresentationSpec.Builder(
			new Size((int) (NARROW * dp), high),
			new Size((int) (WIDEST * dp), high)
		)
			.setStyle(styles(c, colors))
			.build();
		return new InlineSuggestionsRequest.Builder(Collections.singletonList(one)).setMaxSuggestionCount(MOST).build();
	}

	/** Shows what Android answered over the bar of `frame`. False when there is nothing. */
	boolean show(InlineSuggestionsResponse r, final FrameLayout frame, final KeyboardView keys) {
		clear();
		List<InlineSuggestion> l = r.getInlineSuggestions();
		if (l.isEmpty()) return false;
		final int now = answer;
		for (InlineSuggestion s : l.subList(0, Math.min(MOST, l.size())))
			s.inflate(
				c,
				new Size(ViewGroup.LayoutParams.WRAP_CONTENT, (int) (keys.bar - 8 * dp)),
				c.getMainExecutor(),
				new Consumer<InlineContentView>() {
					public void accept(InlineContentView v) {
						if (v != null && now == answer) add(v, frame, keys);
					}
				}
			);
		return true;
	}

	/** Adds one, and the row itself with the first. */
	void add(View v, FrameLayout frame, KeyboardView keys) {
		final Palette colors = keys.colors;
		float bar = keys.bar;
		if (row == null) {
			row = new LinearLayout(c);
			row.setBackgroundColor(colors.back);
			row.setGravity(Gravity.CENTER_VERTICAL);
			row.setClickable(true);
			View close = new View(c) {
				@Override
				protected void onDraw(Canvas on) {
					Icons.draw(on, Icons.CROSS, getWidth() / 2f, getHeight() / 2f, 20 * dp, colors.contrastOnBack(), false);
				}
			};
			close.setContentDescription("Revenir aux suggestions du clavier");
			Ui.tap(
				close,
				new View.OnClickListener() {
					public void onClick(View x) {
						clear();
					}
				}
			);
			row.addView(close, new LinearLayout.LayoutParams((int) (CLOSE * dp), -1));
			FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(-1, (int) bar, Gravity.TOP);
			p.topMargin = (int) keys.barTop;
			frame.addView(row, p);
		}
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, (int) (bar - 8 * dp));
		p.rightMargin = (int) (5 * dp);
		row.addView(v, p);
	}

	void clear() {
		answer++;
		if (row != null && row.getParent() != null) ((ViewGroup) row.getParent()).removeView(row);
		row = null;
	}
}

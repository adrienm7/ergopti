package keyboard;

import android.content.SharedPreferences;
import android.graphics.Rect;
import android.os.Build;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Random;
import java.util.Set;
import java.util.TreeSet;

/**
 * What finds a sound among many: a search, those the user marked, and one at random. It only shows and hides the lines
 * it is given, so that none is made twice.
 */
final class VoiceList {

	/** The sounds the user marked. */
	static final String LIKED = "sound_favorites";
	private static final String BETWEEN = ",";
	private static final int ICON = 22,
		ABOVE = 18,
		TITLE = 15;

	/** One family: its title, then its lines. */
	private static final class Family {

		final TextView title;
		final List<Integer> voices = new ArrayList<Integer>();
		final List<View> lines = new ArrayList<View>();

		Family(TextView title) {
			this.title = title;
		}
	}

	private final Ui ui;
	private final SharedPreferences prefs;
	private final List<Family> families = new ArrayList<Family>();
	private final TextView none, only;
	private final Random chance = new Random();
	private String asked = "";

	/** Puts the search and the two buttons at the top of this window. */
	VoiceList(Ui ui) {
		this.ui = ui;
		prefs = ui.prefs;
		ui.field(Shared.Texts.FEEDBACK_SEARCH, false).addTextChangedListener(
			new Dialogues.Typed() {
				@Override
				void typed(String s) {
					asked = Finder.plain(s);
					shows();
				}
			}
		);
		ui.button(
			Shared.Texts.FEEDBACK_CHANCE,
			false,
			new Act() {
				void run() {
					any();
				}
			}
		);
		only = ui.button(
			Shared.Texts.FEEDBACK_FAVORITES,
			false,
			new Act() {
				void run() {
					boolean on = !only.isSelected();
					only.setSelected(on);
					only.setText(on ? Shared.Texts.FEEDBACK_EVERY_SOUND : Shared.Texts.FEEDBACK_FAVORITES);
					shows();
				}
			}
		);
		none = ui.note(Shared.Texts.FEEDBACK_NONE_FOUND);
		none.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
	}

	void family(String name) {
		TextView t = ui.text(name, TITLE, ui.ink, true);
		if (Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		t.setPadding(0, ui.px(ABOVE), 0, 0);
		ui.put(t);
		families.add(new Family(t));
	}

	/** Adds a line to the last family. */
	void add(int voice, View line) {
		Family f = families.get(families.size() - 1);
		f.voices.add(voice);
		f.lines.add(line);
	}

	/** Shows what answers the search and the marks, and says so when nothing does. */
	void shows() {
		Set<String> liked = only.isSelected() ? liked() : null;
		boolean some = false;
		for (Family f : families) {
			boolean here = false,
				whole = Finder.plain(f.title.getText().toString()).contains(asked);
			for (int i = 0; i < f.lines.size(); i++) {
				int v = f.voices.get(i);
				boolean fits =
					(liked == null || liked.contains(Shared.Feedback.VOICES_ID[v])) &&
					(whole || Finder.plain(Shared.Feedback.VOICES_NAME[v]).contains(asked));
				f.lines.get(i).setVisibility(fits ? View.VISIBLE : View.GONE);
				here |= fits;
			}
			f.title.setVisibility(here ? View.VISIBLE : View.GONE);
			some |= here;
		}
		none.setVisibility(some ? View.GONE : View.VISIBLE);
	}

	/** Chooses one of the lines that are shown. */
	private void any() {
		List<View> shown = new ArrayList<View>();
		for (Family f : families)
			for (View line : f.lines) if (line.getVisibility() == View.VISIBLE && !line.isSelected()) shown.add(line);
		if (shown.isEmpty()) return;
		View line = shown.get(chance.nextInt(shown.size()));
		line.performClick();
		// What was chosen comes under the eye.
		line.requestRectangleOnScreen(new Rect(0, 0, line.getWidth(), line.getHeight()));
	}

	/** The mark of a favorite, which one press puts or takes away. */
	View heart(final int voice) {
		final FrameLayout around = new FrameLayout(ui.a);
		around.setMinimumWidth(ui.px(Ui.TARGET));
		around.setMinimumHeight(ui.px(Ui.TARGET));
		around.setContentDescription(Shared.Texts.FEEDBACK_FAVORITE.replace("{name}", Shared.Feedback.VOICES_NAME[voice]));
		draw(around, liked().contains(Shared.Feedback.VOICES_ID[voice]));
		Ui.tap(
			around,
			new Act() {
				void run() {
					Set<String> all = liked();
					boolean puts = all.add(Shared.Feedback.VOICES_ID[voice]);
					if (!puts) all.remove(Shared.Feedback.VOICES_ID[voice]);
					prefs.edit().putString(LIKED, TextUtils.join(BETWEEN, all)).apply();
					draw(around, puts);
				}
			}
		);
		return around;
	}

	/** A marked one stands on a disc: its color alone would not tell. */
	private void draw(FrameLayout around, boolean on) {
		around.removeAllViews();
		around.addView(
			new Ui.Picture(ui.a, Icons.HEART, on ? ui.hot : ui.dim, ui.px(ICON)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		ui.press(around, on ? ui.soft : 0, ui.px(Ui.TARGET / 2));
		around.setSelected(on);
	}

	/** The marked sounds; one this version does not have stays marked, for the one that has it. */
	private Set<String> liked() {
		Set<String> all = new TreeSet<String>(
			Arrays.asList(prefs.getString(LIKED, Shared.Defaults.SOUND_FAVORITES).split(BETWEEN))
		);
		all.remove("");
		return all;
	}
}

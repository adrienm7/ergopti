package keyboard;

import android.content.Intent;
import android.content.SharedPreferences;
import android.inputmethodservice.InputMethodService;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.InputType;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.view.inputmethod.SurroundingText;
import android.widget.AdapterView;
import android.widget.FrameLayout;
import android.widget.ListView;
import ergopti.taphold.Event;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Future;

/** The keyboard Android shows in every application. */
public class Clavier
	extends InputMethodService
	implements
		KeyboardView.Host,
		Emojis.Host,
		ClipPage.Host,
		Clips.Place,
		ClipTips.To,
		Captures.Host,
		Gifs.Host,
		Chooser.Host,
		Dictee.Host,
		Lecture.Host,
		Stage.Host,
		Lexicon,
		SharedPreferences.OnSharedPreferenceChangeListener
{

	private static final int UNDO_MS = Shared.Tuning.TYPIST_UNDO_MS;
	private KeyboardView view;
	private Fond fond;
	private Frame frame;
	private Stage stage;
	private View list;
	/** The text of the page, when the keys write there instead of in the application. */
	private PageInput typing;
	/** Codes and passwords offered by Android; null before its version 11. */
	private Autofills autofills;
	private final Selected selected = new Selected(this);
	private final CapsWord capsWord = new CapsWord();
	/** The setting that lets Shift then ★ start CapsWord. */
	static final String CAPS_WORD = "capsWord";
	/** Whether the application says that some of its text is selected. */
	private boolean chosen;
	private Layout layout;
	private Future<Hotstrings> hotstrings;
	/** Whether the application in use is set apart without hotstrings. */
	private boolean hotless;
	/** Read at the first word that ends while the training is on. */
	private Lessons lessons;
	/** The hotstring to learn from the word just ended, and what a hotstring wrote last. */
	private Hotstrings.Entry lesson;
	private String written = "";
	private boolean secret, dirty;
	/** Whether the field itself is for a password; a locked screen is as secret, but its letters may be seen. */
	private boolean password;
	private Hotstrings.Edit last;
	private long lastAt;
	private Captures captures;
	private Clips clips;
	private Typed typed;
	private Stats stats;
	/** Whether the keys of this field are counted, wherever they do not write in a page of ours; and shown in the bar. */
	private boolean counted, gauged;
	/** How many characters were written and removed since a key or a suggestion began its work. */
	private int made, gone;
	private volatile Future<Learned> learnedWords;
	private Dictee dictee;
	private Lecture lecture;
	private Predictor words;
	private Names.Reader named;
	private Drawn drawing;
	private Sparing battery;
	/** Whether the battery is low, and the user wants less work then. */
	private boolean sparing;
	private String notice = "";

	@Override
	public void onCreate() {
		Opening.begins(Opening.CREATED);
		Opening.begins(Opening.WINDOW);
		setTheme(R.style.App);
		super.onCreate();
		own(getWindow().getWindow());
		Opening.ends(Opening.WINDOW);
		Opening.begins(Opening.SETTINGS);
		Known.mend(this);
		Opening.ends(Opening.SETTINGS);
		hotstrings = Store.reading(this);
		captures = new Captures(this, this);
		emojiUses = new EmojiUses(Store.prefs(this));
		Opening.begins(Opening.CLIPS);
		clips = Clips.starting(this, this);
		typed = new Typed(this);
		stats = new Stats(this);
		clips.then = new Runnable() {
			public void run() {
				captured();
			}
		};
		clips.told();
		Opening.ends(Opening.CLIPS);
		learnedWords = Learned.reading(this);
		dictee = new Dictee(this, this);
		lecture = new Lecture(this, this);
		words = new Predictor(this);
		Languages.arrived = new Runnable() {
			public void run() {
				reread();
				drawing.refresh(true);
			}
		};
		EmojiStyle.arrived = new Runnable() {
			public void run() {
				restyled();
			}
		};
		read();
		battery = new Sparing(this);
		drawing = new Drawn(this);
		drawing.refresh(false);
		named = new Names.Reader(this);
		named.refresh(false);
		Store.prefs(this).registerOnSharedPreferenceChangeListener(this);
		Speller.lives(this);
		plugged(getResources().getConfiguration());
		Web.clear(this);
		hand.postDelayed(tidying, TIDY_MS);
		Opening.ends(Opening.CREATED);
	}

	/** How long the work that no drawing needs waits for a first one, when the keyboard shows no key at all. */
	static final int TIDY_MS = Shared.Tuning.WAITS_OPENING;
	/** Whether that work is done. */
	private boolean tidied;
	/** The files that come or leave, and the network they wait for: the first keys do not wait for them. */
	private final Runnable tidying = new Runnable() {
		public void run() {
			hand.removeCallbacks(this);
			if (tidied) return;
			tidied = true;
			Opening.begins(Opening.LANGUAGES);
			Languages.sync(Clavier.this);
			Opening.ends(Opening.LANGUAGES);
			EmojiStyle.sync(Clavier.this);
		}
	};

	/** Does that work once the frame that shows the keys is drawn. */
	private void tidySoon() {
		if (tidied) return;
		view.postOnAnimation(
			new Runnable() {
				public void run() {
					hand.post(tidying);
				}
			}
		);
	}

	/**
	 * Android lacks memory and may stop the keyboard, which would then open slowly: it gives back all that the next field
	 * can do without for a moment. The words stay, since they are the longest to read and mostly in files the system
	 * already takes back; so do the drawings while the keyboard is only hidden, which is not lacking memory.
	 */
	@Override
	public void onTrimMemory(int level) {
		super.onTrimMemory(level);
		if (level < TRIM_MEMORY_RUNNING_LOW || level == TRIM_MEMORY_UI_HIDDEN) return;
		boolean seen = isInputViewShown();
		if (view != null) view.forgetDrawings();
		if (seen) return;
		spared = true;
		if (fond != null) fond.release();
		drawing.release();
		emojis = null;
		Emoji.forget();
		Store.forget();
	}

	/** Whether something was given back that a field needs. */
	private boolean spared;

	/** Reads again what onTrimMemory() gave back, each on its own thread. */
	private void regain() {
		if (!spared) return;
		spared = false;
		drawing.refresh(false);
	}

	@Override
	public void onDestroy() {
		Languages.arrived = EmojiStyle.arrived = null;
		Speller.ends(this);
		DrawnKeys.up(false);
		hand.removeCallbacks(again);
		hand.removeCallbacks(unwanted);
		hand.removeCallbacks(unseen);
		hand.removeCallbacks(turned);
		stopped();
		hand.removeCallbacks(slowed);
		hand.removeCallbacks(tidying);
		hand.removeCallbacks(settling);
		stats.save();
		captures.close();
		clips.stop();
		typed.stop();
		dictee.stop();
		lecture.stop();
		Store.prefs(this).unregisterOnSharedPreferenceChangeListener(this);
		super.onDestroy();
	}

	@Override
	public void onSharedPreferenceChanged(SharedPreferences p, String key) {
		if (
			!"last".equals(key) &&
			!PerApp.SEEN.equals(key) &&
			!EmojiUses.COUNTS.equals(key) &&
			!EmojiUses.TONES.equals(key) &&
			!HeldUses.COUNTS.equals(key) &&
			!Offered.UNTIL.equals(key) &&
			!Opens.LAST.equals(key)
		) {
			changed = true;
			physical.changed(key);
			// No key: everything was put back at once.
			if (key == null || key.startsWith("words")) reread();
			if (key == null || key.equals(Drawn.ON) || key.startsWith(Predictor.LANGUAGE)) drawing.refresh(true);
			if (Drawn.ON.equals(key) && view != null) drawable();
			if (key == null || key.startsWith("clip")) clips.save();
			if (key == null || key.equals(ClipLimits.TYPED)) typed.tidy();
			if (key == null || key.equals(EmojiStyle.STYLE)) {
				EmojiStyle.sync(this);
				restyled();
			}
			if (key == null || key.equals(Names.CONTACTS) || key.equals(Names.APPS)) {
				named.refresh(true);
				drawing.disown();
			}
			if (key == null || key.equals(Stats.ON) || key.equals(Stats.BAR)) counting();
			if (LEARNED.equals(key)) {
				learnedWords = Learned.reading(this);
				reread();
			}
			if (
				key == null ||
				key.equals("layout") ||
				key.equals("mine") ||
				key.startsWith("own_") ||
				key.startsWith("family_") ||
				PerApp.isKey(key)
			) dirty = true;
			if (view != null && isInputViewShown()) refresh();
		}
	}

	private void load() {
		SharedPreferences p = Store.prefs(this);
		String id = physical.layout(PerApp.get(p, app, PerApp.LAYOUT, p.getString("layout", Shared.Defaults.LAYOUT)));
		// An application that goes without hotstrings may give way to one that says nothing of them.
		boolean off = PerApp.off(p, app, PerApp.HOT);
		if (dirty || off != hotless || layout == null || !id.equals(layout.id)) {
			layout = Store.layout(this, id);
			spare = null;
			if (way != null) way.clear();
			way = null;
			if (dirty || off != hotless) hotstrings = off ? Store.none() : Store.reading(this);
			hotless = off;
			lessons = null;
			dirty = false;
			// A layout for another language: its words are unknown here, so nothing may be called a mistake.
			knownWords = Store.known(layout);
			if (view != null) view.setLayout(layout);
		}
	}

	/**
	 * What typing `ch` after `before` replaces: a shipped or own hotstring, else today's date when asked for.
	 *
	 * @param typed Whether the key is typed, not only announced.
	 */
	private Hotstrings.Edit expansion(String before, String ch, boolean typed) {
		Hotstrings.Edit e = typed ? hot().press(before, ch) : hot().match(before, ch);
		if (e != null || hotless || !Store.prefs(this).getBoolean(Dates.ON, Shared.Dates.ON)) return e;
		return Dates.match(before, ch, java.util.Calendar.getInstance());
	}

	/** The same, unless the text around it keeps this key from it. */
	private Hotstrings.Edit fired(String before, String ch, boolean typed) {
		Hotstrings.Edit e = expansion(before, ch, typed);
		if (inside(e, ch)) return null;
		if (
			!prose && !ch.equals(Hotstrings.MAGIC) && !Store.prefs(this).getBoolean(Extras.HOT_CODE, Shared.Defaults.HOT_CODE)
		) return null;
		return e;
	}

	/** Shows on Shift whether CapsWord holds, which a pause may have ended. */
	private void capsShown() {
		boolean on = capsWord.on();
		if (view.capsWord == on) return;
		view.capsWord = on;
		view.invalidate();
		view.announceForAccessibility(on ? "CapsWord activé" : "CapsWord terminé");
	}

	/** The hotstrings, waited for when a word needs them while they are still being read. */
	private Hotstrings hot() {
		Hotstrings all = Store.waited(hotstrings);
		all.links = Store.prefs(this).getInt(Hotstrings.LINKS, Shared.Defaults.HOT_LINKS);
		return all;
	}

	/** The learned words, waited for in the same way. */
	@Override
	public Learned learned() {
		return Store.waited(learnedWords);
	}

	@Override
	public Names names() {
		return named.names();
	}

	/** Whether a setting changed since the keys were made. */
	private boolean changed;
	/** Whether the keyboard is being shown, which never waits for what another thread still reads. */
	private boolean showing;
	/** How long until the bar looks again for what was not read yet, about two frames. */
	private static final int AGAIN_MS = Shared.Tuning.TYPIST_AGAIN_MS;
	/** Not that of the view, which keeps its work until it is on the screen. */
	private final Handler hand = new Handler(Looper.getMainLooper());
	private final Runnable again = new Runnable() {
		public void run() {
			if (!isInputViewShown() || seen != null) return;
			showing = true;
			try {
				tips();
			} finally {
				showing = false;
			}
			view.invalidate();
		}
	};

	/** Whether the bar may use what is read here: a key waits for it, the first display comes back to it. */
	private boolean usable(Future<?> reading) {
		if (!showing || reading.isDone()) return true;
		late = true;
		return false;
	}

	/** Whether the user has not sent this word away; no word is offered before that is known. */
	private boolean allowed(String word) {
		return usable(learnedWords) && learned().offers(word);
	}

	/** Whether the bar was made without something that was still being read. */
	private boolean late;

	private void refresh() {
		sparing = battery.now();
		view.calm = sparing || battery.saves();
		int own = Store.prefs(this).getBoolean(AppColor.ON, Shared.Defaults.APP_COLOR) ? AppColor.of(this, app) : 0;
		if (own != view.appColor) {
			view.appColor = own;
			changed = true;
		}
		load();
		hands();
		view.requestLayout();
		// Android changes its own setting without a word to the keyboard.
		if (changed || view.colors.strongEdge != Palette.strongEdge(this)) {
			view.rebuild();
			if (stage != null) stage.refresh();
		}
		changed = false;
		fond.refresh(view.colors);
		frame.setBackgroundColor(view.colors.back);
		dressBar();
		words.keys(view.neighbours());
		auto();
		tips();
		view.invalidate();
	}

	/**
	 * What Android draws under the keys: from its version 13 on, the arrow and the globe stand beside the line of the
	 * gestures, taller than the bar it tells of.
	 */
	private int under(int bar) {
		if (bar == 0 || android.os.Build.VERSION.SDK_INT < 33) return bar;
		int id = getResources().getIdentifier("navigation_bar_frame_height", "dimen", "android");
		float dp = getResources().getDisplayMetrics().density;
		return Math.max(bar, Math.max(id == 0 ? 0 : getResources().getDimensionPixelSize(id), Math.round(SIGNS * dp)));
	}

	/** The height of these two signs with their space, in dp. */
	private static final int SIGNS = Shared.Tuning.TYPIST_SIGNS;

	/** Whether the arrow and the globe of Android stay under the keys, instead of two buttons in our bar. */
	static final String SIGNS_BELOW = "signsBelow";
	/** Whether Android told how high its band is: from then on it always tells. Its version 14 draws it and tells nothing. */
	private boolean banded;
	/** The line of the gestures or the bar of buttons, below or beside the keys, and the band, as Android last told them. */
	private int line, band, left, right;
	/** The view of its two signs in our window, or null. */
	private View drawn;

	/** Leaves the keys above what Android draws, and takes its two signs into our bar, which makes the keyboard less high. */
	@android.annotation.TargetApi(30)
	private void around(android.view.WindowInsets w) {
		bars(w);
		band = w.getInsets(android.view.WindowInsets.Type.captionBar()).bottom;
		banded |= band > 0;
		strip();
		signs();
		dressBar();
		surroundings =
			"Android " +
			android.os.Build.VERSION.SDK_INT +
			", ligne " +
			line +
			", bande " +
			band +
			", côtés " +
			left +
			" et " +
			right +
			", " +
			names(getWindow().getWindow().getDecorView());
	}

	/** While the application comes back Android hides its bar for a moment, but the keys always end up beside it. */
	@android.annotation.TargetApi(30)
	private void bars(android.view.WindowInsets w) {
		android.graphics.Insets bar = w.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars());
		line = bar.bottom;
		left = bar.left;
		right = bar.right;
	}

	/** The bars of the screen as it is now, before Android tells of them: what it told may be of the screen upright. */
	private void expected() {
		if (Build.VERSION.SDK_INT < 30) return;
		android.view.WindowInsets w = screen();
		android.graphics.Insets bar = w.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars());
		if (!bar.equals(android.graphics.Insets.NONE)) bars(w);
	}

	/** What Android draws on the whole screen, whatever it told our window. */
	@android.annotation.TargetApi(30)
	android.view.WindowInsets screen() {
		return getWindow().getWindow().getWindowManager().getMaximumWindowMetrics().getWindowInsets();
	}

	/**
	 * The room of what Android draws under the keys. Its two signs leave it the line of the gestures alone, and at once: the
	 * keys used to move down when Android gave the band back, under the finger that typed the first word.
	 */
	private int room() {
		if (view.signs) return banded ? line : gestures(line);
		return banded ? Math.max(line, band) : under(line);
	}

	/** The line of the gestures alone: Android 14 tells keyboards of a bar as high as its two signs, that we have taken. */
	private int gestures(int bar) {
		return Math.min(bar, Math.round(GESTURES * getResources().getDisplayMetrics().density));
	}

	/** The height of the line of the gestures, in dp, as Android draws it. */
	private static final int GESTURES = Shared.Tuning.TYPIST_GESTURES;

	/** Gives the keys their place: above what Android draws below, and between what it draws beside them. */
	private void place() {
		if (stage == null) frame.clear(room());
		else stage.between(left, right, room());
	}

	/**
	 * Our window reaches under every bar of Android and leaves their room itself: before its version 15, Android kept that
	 * room without a word to the keys. Nor may it color its bars: the strip it makes beside the keys is as high as the
	 * screen, even once it is invisible, and gave that height to the window.
	 */
	private void own(android.view.Window w) {
		// Said before the window exists: one that was made opaque keeps what it drew where a floating keyboard has been.
		w.setFormat(android.graphics.PixelFormat.TRANSLUCENT);
		// A floating keyboard has the whole screen for its window, whose top is still the application's.
		w.setStatusBarColor(0);
		watch(w);
		if (Build.VERSION.SDK_INT < 30) return;
		w.setDecorFitsSystemWindows(false);
		w.setNavigationBarContrastEnforced(false);
		w.setNavigationBarColor(0);
	}

	/**
	 * Asks to be told when a finger touches the application: its own button may send what is typed. Such a touch is no click
	 * on the keyboard, so there is none to give to a screen reader.
	 */
	@android.annotation.SuppressLint("ClickableViewAccessibility")
	private void watch(android.view.Window w) {
		w.addFlags(android.view.WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH);
		w.getDecorView().setOnTouchListener(
			new View.OnTouchListener() {
				public boolean onTouch(View v, android.view.MotionEvent e) {
					if (e.getActionMasked() != android.view.MotionEvent.ACTION_OUTSIDE) return false;
					touched();
					return true;
				}
			}
		);
	}

	/** Removes the strip that was made before we could say so; whether there was one. */
	private boolean strip() {
		View s = getWindow().getWindow().getDecorView().findViewById(android.R.id.navigationBarBackground);
		if (s == null || s.getVisibility() == View.GONE) return false;
		s.setVisibility(View.GONE);
		return true;
	}

	/** The signs of Android show on the keyboard that stands behind them. */
	private void dressBar() {
		android.view.Window w = getWindow().getWindow();
		boolean dark =
			Palette.contrast(Palette.WHITE, view.colors.back) < Palette.contrast(Palette.BLACK, view.colors.back);
		if (Build.VERSION.SDK_INT >= 30) {
			int light = android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
			android.view.WindowInsetsController c = w.getInsetsController();
			if (c != null) c.setSystemBarsAppearance(dark ? light : 0, light);
			return;
		}
		w.setNavigationBarColor(stage != null && stage.floats() ? 0 : view.colors.back);
		int light = View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
		View d = w.getDecorView();
		d.setSystemUiVisibility(dark ? d.getSystemUiVisibility() | light : d.getSystemUiVisibility() & ~light);
	}

	/**
	 * Asks Android for its band or not, as the user chose; a keyboard without our bar needs that of Android. Before its
	 * version 16 Android gives the room back but goes on drawing the two signs, over our keys: they are hidden here too,
	 * and when they are not found they stay below, with their room.
	 */
	private void signs() {
		if (Build.VERSION.SDK_INT < 30) return;
		// Told of no bar, or of nothing yet: Android 16 may leave it at that, so the screen itself says whether there is one.
		if (line + left + right == 0) bars(screen());
		drawn = band(getWindow().getWindow().getDecorView());
		if (banded || drawn != null || view.signs) takeSigns();
		place();
	}

	@android.annotation.TargetApi(30)
	private void takeSigns() {
		SharedPreferences p = Store.prefs(this);
		boolean ours =
			drawn != null &&
			p.getBoolean("bar", Shared.Defaults.BAR) &&
			!p.getBoolean(SIGNS_BELOW, Shared.Defaults.SIGNS_BELOW);
		android.view.WindowInsetsController c = getWindow().getWindow().getInsetsController();
		if (c == null) return;
		if (ours) c.hide(android.view.WindowInsets.Type.captionBar());
		else c.show(android.view.WindowInsets.Type.captionBar());
		if (drawn != null) drawn.setVisibility(ours ? View.GONE : View.VISIBLE);
		if (view.signs == ours) return;
		view.signs = ours;
		view.invalidate();
	}

	/** What Android draws around the keys, for the page of the version: phones differ there, and a picture tells little. */
	static volatile String surroundings = "clavier pas encore ouvert";

	private static String names(View in) {
		String own =
			in.getClass().getSimpleName() + (in.getVisibility() == View.VISIBLE ? "" : " masqué") + " " + in.getHeight();
		if (in instanceof Frame || !(in instanceof ViewGroup)) return own;
		StringBuilder b = new StringBuilder(own).append(" (");
		ViewGroup g = (ViewGroup) in;
		for (int i = 0; i < g.getChildCount(); i++) b.append(i == 0 ? "" : ", ").append(names(g.getChildAt(i)));
		return b.append(")").toString();
	}

	/** The view where Android draws its arrow and its globe, in the window of the keyboard; or null. */
	private static View band(View in) {
		if (in instanceof Frame || !(in instanceof ViewGroup)) return null;
		if (in.getClass().getName().contains("NavigationBar")) return in;
		ViewGroup g = (ViewGroup) in;
		for (int i = 0; i < g.getChildCount(); i++) {
			View found = band(g.getChildAt(i));
			if (found != null) return found;
		}
		return null;
	}

	@Override
	public View onCreateInputView() {
		Opening.begins(Opening.VIEW);
		if (turning && frame != null) {
			former = true;
			if (frame.getParent() != null) ((ViewGroup) frame.getParent()).removeView(frame);
			return frame;
		}
		former = false;
		shape = shape(getResources().getConfiguration());
		expected();
		frame = new Frame(this);
		view = new KeyboardView(this, this);
		// The keys wrote in a page of the former view: they go back to the application.
		list = null;
		typing = null;
		if (android.os.Build.VERSION.SDK_INT >= 30) frame.setOnApplyWindowInsetsListener(
			new View.OnApplyWindowInsetsListener() {
				@Override
				public android.view.WindowInsets onApplyWindowInsets(View v, android.view.WindowInsets w) {
					around(w);
					return w;
				}
			}
		);
		// It tells its measures to the views that are there, and this one may come after them.
		frame.addOnAttachStateChangeListener(
			new View.OnAttachStateChangeListener() {
				@Override
				public void onViewAttachedToWindow(View v) {
					v.requestApplyInsets();
				}

				@Override
				public void onViewDetachedFromWindow(View v) {}
			}
		);
		// A window that is still that of the upright screen meets no bar, and Android 16 kept to that: we ask at each new size.
		frame.addOnLayoutChangeListener(
			new View.OnLayoutChangeListener() {
				@Override
				public void onLayoutChange(View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) {
					if (r - l != or - ol || b - t != ob - ot) v.requestApplyInsets();
				}
			}
		);
		// Android shows its two signs again when it feels like it, for instance once the screen has turned.
		frame.getViewTreeObserver().addOnPreDrawListener(
			new android.view.ViewTreeObserver.OnPreDrawListener() {
				@Override
				public boolean onPreDraw() {
					if (Build.VERSION.SDK_INT < 30) return true;
					if (strip()) {
						getWindow().getWindow().getDecorView().requestLayout();
						return false;
					}
					View now = band(getWindow().getWindow().getDecorView());
					// Its version 14 may add them after it told of its bars.
					boolean late = now != drawn;
					if (late) signs();
					if (now == null || !view.signs || now.getVisibility() == View.GONE) return !late;
					now.setVisibility(View.GONE);
					return false;
				}
			}
		);
		fond = new Fond(this);
		frame.addView(
			fond,
			new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
		);
		frame.addView(
			view,
			new FrameLayout.LayoutParams(
				ViewGroup.LayoutParams.MATCH_PARENT,
				ViewGroup.LayoutParams.WRAP_CONTENT,
				Gravity.BOTTOM
			)
		);
		load();
		view.setLayout(layout);
		Opening.ends(Opening.VIEW);
		return frame;
	}

	/** What Android told while the keys were away may be of another screen. */
	@Override
	public void onWindowShown() {
		super.onWindowShown();
		DrawnKeys.up(true);
		if (frame != null) frame.requestApplyInsets();
	}

	/** The screen turns or unfolds: Android asks for the connection again before the new view, and must get the application's. */
	@Override
	public void onConfigurationChanged(android.content.res.Configuration c) {
		closeList();
		selected.stop();
		if (attached(c) != attached) plugged(c);
		turning = true;
		try {
			super.onConfigurationChanged(c);
		} finally {
			turning = false;
			hand.removeCallbacks(turned);
			hand.postDelayed(turned, CALM_MS);
		}
		if (!shape(c).equals(shape) && !former && frame != null) kept();
		if (!former || !isInputViewShown()) return;
		// Their height is told before the first drawing, which waits for the new ones.
		frame.getViewTreeObserver().removeOnPreDrawListener(measured);
		frame.getViewTreeObserver().addOnPreDrawListener(measured);
		hand.postDelayed(renewal, CALM_MS);
	}

	/** Android kept the window as we ask it to: the keys in it are those of the former shape. */
	private void kept() {
		former = true;
		if (!isInputViewShown()) return;
		started = getCurrentInputEditorInfo();
		hand.removeCallbacks(unseen);
		hand.removeCallbacks(unwanted);
		hand.postDelayed(unwanted, TURNED_MS);
	}

	/** The shape of the screen, which the keys are made for. */
	private static String shape(android.content.res.Configuration c) {
		return c.orientation + " " + c.screenWidthDp + " " + c.screenHeightDp + " " + c.smallestScreenWidthDp;
	}

	private String shape;

	private final android.view.ViewTreeObserver.OnPreDrawListener measured =
		new android.view.ViewTreeObserver.OnPreDrawListener() {
			@Override
			public boolean onPreDraw() {
				frame.getViewTreeObserver().removeOnPreDrawListener(this);
				renew();
				return false;
			}
		};
	private final Runnable renewal = new Runnable() {
		public void run() {
			renew();
		}
	};

	/** Puts the keys of the new shape in the place of the former ones. */
	private void renew() {
		if (!former) return;
		hand.removeCallbacks(renewal);
		frame.getViewTreeObserver().removeOnPreDrawListener(measured);
		setInputView(onCreateInputView());
		EditorInfo a = started;
		started = null;
		if (a == null) return;
		turning = true;
		try {
			begin(a, false);
		} finally {
			turning = false;
		}
	}

	@Override
	public android.view.inputmethod.InlineSuggestionsRequest onCreateInlineSuggestionsRequest(android.os.Bundle b) {
		if (view == null || !Store.prefs(this).getBoolean(Autofills.ON, true)) return null;
		if (autofills == null) autofills = new Autofills(this);
		return autofills.ask(view.colors, view.bar);
	}

	@Override
	public boolean onInlineSuggestionsResponse(android.view.inputmethod.InlineSuggestionsResponse r) {
		return autofills != null && autofills.show(r, frame, view);
	}

	@Override
	public void setInputView(View v) {
		super.setInputView((stage = new Stage(this, v, view, this)));
		reaches(stage);
		stage.between(left, right, room());
	}

	/** What Android puts around our view would keep the room of its bars too, before our view hears of it. */
	private static void reaches(View v) {
		for (
			Object p = v.getParent();
			p instanceof ViewGroup && ((View) p).getParent() instanceof View;
			p = ((View) p).getParent()
		) {
			View w = (View) p;
			if (!w.getFitsSystemWindows()) continue;
			w.setFitsSystemWindows(false);
			w.setPadding(0, 0, 0, 0);
		}
	}

	@Override
	public void onComputeInsets(Insets o) {
		super.onComputeInsets(o);
		if (list instanceof Chooser && typing == null) {
			// Higher than the keys for a moment: the application keeps its height under it, but no touch goes through.
			o.contentTopInsets += frame.above;
			o.visibleTopInsets += frame.above;
			o.touchableInsets = Insets.TOUCHABLE_INSETS_FRAME;
		}
		if (stage != null) stage.insets(o);
	}

	@Override
	public void resized() {
		words.keys(view.neighbours());
	}

	/** The places of the keyboard, over the keys. */
	@Override
	public void stands() {
		// Before Android has shown the keyboard there is nothing to place.
		if (stage == null) return;
		view.stop();
		boolean open = list instanceof Stands.Over;
		closeList();
		if (open) return;
		raise();
		final Stand now = stage.stand();
		list = new Stands.Over(
			this,
			view.colors,
			now,
			new Stands.Host() {
				public void chosen(String where) {
					closeList();
					now.use(where);
				}
			},
			new Runnable() {
				public void run() {
					page(Reglages.SIZE);
				}
			}
		);
		over();
	}

	@Override
	public boolean onEvaluateFullscreenMode() {
		return false;
	}

	@Override
	public void onStartInput(EditorInfo a, boolean restarting) {
		super.onStartInput(a, restarting);
		if (EmojiStyle.field(this, a)) restyled();
		String from = app;
		app = a.packageName == null ? "" : a.packageName;
		read = seen = null;
		capsWord.stop();
		SharedPreferences p = Store.prefs(this);
		if (!app.equals(from)) {
			dirty |= PerApp.set(p, from) || PerApp.set(p, app);
			if ((a.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) == 0) PerApp.see(p, app);
		}
		visit++;
		if (!restarting) {
			called = false;
			physical.field();
		}
		remember();
		last = null;
		signs.forget();
		chosen = a.initialSelStart != a.initialSelEnd;
		mails = Store.prefs(this).getBoolean(Mails.ON, Shared.Defaults.MAIL);
		mailField = mails && Mails.field(a);
		mailAlone = mails && Mails.alone(a);
		siteField = Mails.site(a);
		prose = !mailField && (siteField || (a.inputType & InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) == 0);
		spaces = prose && !siteField && a.inputType != InputType.TYPE_NULL;
		searches = Enter.action(a) == EditorInfo.IME_ACTION_SEARCH;
		plain = !siteField && !mailField && (a.inputType & InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) == 0;
		refused.clear();
		erasures = 0;
		undrawn = null;
		capitals.forget();
		mended.clear();
		ended.clear();
		learns = (a.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) == 0;
		int c = a.inputType & InputType.TYPE_MASK_CLASS,
			v = a.inputType & InputType.TYPE_MASK_VARIATION;
		locked = ((android.app.KeyguardManager) getSystemService(KEYGUARD_SERVICE)).isKeyguardLocked();
		password =
			(c == InputType.TYPE_CLASS_TEXT &&
				(v == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) ||
			(c == InputType.TYPE_CLASS_NUMBER && v == InputType.TYPE_NUMBER_VARIATION_PASSWORD);
		secret = locked || password;
		// Made for a field with words, its reader would write some in a password.
		if (way != null && worded != (plain && !secret)) {
			way.clear();
			way = null;
		}
		typed.enter(app, password && !locked && learns);
		counting();
		if (view != null) view.dead = null;
		hearing = false;
		speech.field(a);
		// What was said for a field goes to no other one, and never to a password.
		if (dictee.on() && (!restarting || secret)) {
			dictee.stop();
			notice = "";
			view.listening = false;
		}
		if (!restarting || secret) history.clear();
		if (secret) stopped();
	}

	@Override
	public void onStartInputView(EditorInfo a, boolean restarting) {
		Opening.begins(Opening.SHOWN);
		super.onStartInputView(a, restarting);
		if (turning && former) {
			started = a;
			return;
		}
		started = null;
		renew();
		regain();
		begin(a, restarting);
	}

	/** Gets the keys ready for this field. */
	private void begin(EditorInfo a, boolean restarting) {
		closeList();
		view.stop();
		view.shift = view.alt = 0;
		view.byHand = false;
		view.discreet(password);
		if (!restarting) {
			view.fresh();
			begun = false;
		}
		view.mods.clear();
		view.aims.field(learns && !secret && Pad.of(a.inputType) == null);
		view.pad(Pad.of(a.inputType));
		view.field(FieldKeys.of(a));
		numbers = Pad.of(a.inputType) != null;
		drawable();
		others = null;
		speed();
		signs();
		showing = true;
		try {
			refresh();
		} finally {
			showing = false;
		}
		fond.live(!sparing);
		named.refresh(false);
		captures.start();
		if (micro > 0 && checkSelfPermission(Dictee.PERMISSION) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
			boolean soon = SystemClock.elapsedRealtime() - micro < MICRO_MS;
			micro = 0;
			if (soon && !secret) voice();
		}
		tidySoon();
		opens.shown(a.packageName + " " + a.fieldId + " " + a.inputType);
		beginsWith();
		Opening.ends(Opening.SHOWN);
	}

	private final Opens opens = new Opens();

	/** Android says a finger touched the field: since its version 14 always, before it when the application tells. */
	@Override
	public void onUpdateEditorToolType(int tool) {
		super.onUpdateEditorToolType(tool);
		fieldTouched();
	}

	@Override
	@SuppressWarnings("deprecation")
	public void onViewClicked(boolean changed) {
		super.onViewClicked(changed);
		fieldTouched();
	}

	private void fieldTouched() {
		opens.touched();
		if (!begun) beginsWith();
	}

	/** Shows what the user wants at each opening, once and only when a finger asked for the keyboard. */
	private void beginsWith() {
		if (!opens.asks()) return;
		SharedPreferences p = Store.prefs(this);
		Opens.Moment m = new Opens.Moment();
		m.other = secret || numbers || !plain || app.equals(getPackageName());
		m.keyboard = attached;
		m.again = opens.settle();
		m.busy = Opens.busy(this);
		m.refused = checkSelfPermission(Dictee.PERMISSION) != android.content.pm.PackageManager.PERMISSION_GRANTED;
		String chosen = PerApp.get(p, app, PerApp.OPEN, p.getString(Opens.WITH, Shared.Defaults.OPEN_WITH)),
			panel = Opens.panel(chosen, p.getString(Opens.LAST, Shared.Defaults.LAST_PANEL), m);
		if (panel.equals(Opens.DICTATION)) {
			if (Opens.read(this)) {
				view.announceForAccessibility(Shared.Texts.OPENING_SOON);
				hand.postDelayed(listens, Shared.Tuning.OPENING_READ_MS);
			} else listens.run();
		} else if (panel.equals(Opens.EMOJIS)) emojis();
		else if (panel.equals(Opens.CLIPS)) clips();
	}

	/** The dictation the user wants at each opening, unless a key or a page came first. */
	private final Runnable listens = new Runnable() {
		public void run() {
			if (dictee.on() || begun || list != null) return;
			voice();
			view.buzz(android.view.HapticFeedbackConstants.LONG_PRESS);
		}
	};

	/** Offers in the bar to have this panel at each opening. */
	@Override
	public void starts(final String panel) {
		starting = panel;
		view.shownTools = false;
		tips();
		view.invalidate();
	}

	/** The panel whose button was held, until the answer or the next key. */
	private String starting;

	/** Whether addresses are recognized, whether this field asks for one or for a site, and whether it may be learnt from. */
	private boolean mails, mailField, siteField, learns;
	/** Whether this field takes one address and nothing else. */
	private boolean mailAlone;
	/** Whether the screen is locked: whoever holds the phone sees nothing of what was copied, learned or photographed. */
	private boolean locked;
	/** Whether this field takes digits: no word, no hotstring and no correction there. */
	private boolean numbers;
	/** Whether this field takes ordinary sentences, that may be corrected. */
	private boolean plain;
	/** The same, or the bar of a browser: it takes searches as well as addresses, and a space ends no address. */
	private boolean prose;
	/** The word just written by the keys, which is remembered when it turns out to be an address. */
	private String token = "";
	/** Whether the bar is made again because the keys just wrote. */
	private boolean wrote;
	/** Whether the keys wrote in this field since it was entered: what was copied is then offered small, after the words. */
	private boolean begun;
	/** The copy offered small, added once the words are. */
	private Tip aside;

	/** Changed by the settings when they rewrote the learned words. */
	static final String LEARNED = "learnedAt";

	/** Whether the words of this field may be learned: neither a private field, nor one that takes no ordinary word. */
	private boolean studies() {
		return learns && plain;
	}

	/** Whether this field is counted: never one of a password, on a locked screen, nor one the application says is private. */
	private void counting() {
		SharedPreferences p = Store.prefs(this);
		counted = p.getBoolean(Stats.ON, Shared.Defaults.STATS) && !secret && learns;
		gauged = counted && p.getBoolean(Stats.BAR, Shared.Defaults.STATS_BAR);
		listens();
	}

	/** Whether a key is counted now: what is typed in our own pages is not. */
	private boolean listens() {
		stats.field(counted && typing == null);
		return stats.listens();
	}

	/** A key that wrote nothing else than its character, or that erased. */
	private void pressed(boolean erases) {
		if (!listens()) return;
		stats.key(erases, now());
		speed();
	}

	/** Begins to note what a key or a suggestion writes; `counts` ends it. */
	private void notes() {
		made = gone = 0;
	}

	/**
	 * Counts what was written since. A key counts for one character: what it wrote besides, and what that took the place of,
	 * is the work of the keyboard.
	 */
	private void counts(boolean key) {
		if (!listens()) return;
		long now = now();
		int own = key ? 1 : 0;
		if (key) stats.key(false, now);
		if (made != own || gone != 0) stats.wrote(made, gone + own, now);
		speed();
	}

	/** The time of the statistics, whose days are those of the calendar. */
	long now() {
		return System.currentTimeMillis();
	}

	private static final int STOPPED_MS = Shared.Tuning.TYPIST_STOPPED_MS;
	/** Puts the speed back to 0 once the user stops. */
	private final Runnable slowed = new Runnable() {
		public void run() {
			speed();
		}
	};

	/** Tells the bar the speed of the moment, when the user wants it there. */
	private void speed() {
		hand.removeCallbacks(slowed);
		int now = gauged ? stats.speed(now()) : KeyboardView.NO_SPEED;
		view.speed(now);
		// A little after the silence: at its very end the speed still stands.
		if (now > 0) hand.postDelayed(slowed, Shared.Statistics.TIMINGS_IDLE + STOPPED_MS);
	}

	/** Counts the word that `ch` ends. */
	private void count(String before, String ch) {
		if (!Character.isLetterOrDigit(ch.codePointAt(0))) view.aims.settle();
		if (!studies() || before.isEmpty() || !Character.isLetter(before.codePointBefore(before.length()))) return;
		int c = ch.codePointAt(0);
		if (!Character.isLetterOrDigit(c) && "'’-_@★".indexOf(c) < 0) learn(before);
	}

	/** Keeps the address just finished. */
	private void remember() {
		if (learns && !secret) Mails.learn(Store.prefs(this), token);
		token = "";
	}

	@Override
	public void onFinishInputView(boolean end) {
		super.onFinishInputView(end);
		settle();
		closeList();
		selected.stop();
		if (autofills != null) autofills.clear();
		remember();
		if (learnedWords.isDone()) learned().save();
		view.aims.save();
		hand.removeCallbacks(slowed);
		stats.save();
		clips.tidy();
		captures.stop();
		opens.left();
		starting = null;
		hand.removeCallbacks(listens);
		if (dictee.on()) dictee.stop();
		lecture.hush();
		view.listening = false;
		notice = "";
		view.stop();
		if (way != null) way.clear();
		fond.live(false);
	}

	@Override
	public void onUpdateSelection(int os, int oe, int s, int e, int cs, int ce) {
		super.onUpdateSelection(os, oe, s, e, cs, ce);
		chosen = s != e;
		read = null;
		if (typed.listens()) heard();
		if (leaving != null) {
			if (Leaving.isSent(field())) settle();
			return;
		}
		if (spaced != null && !spaced()) spaced = null;
		if (view == null || !isInputViewShown()) return;
		// What the keys wrote comes back here: the bar already answers this very text.
		if (seen != null && seen.equals(around())) return;
		// The cursor went elsewhere: Backspace erases there, and gives nothing back.
		if (seen != null) {
			last = null;
			signs.forget();
		}
		auto();
		tips();
		view.invalidate();
	}

	/** Tells what a password field holds, only while the user wants passwords kept. */
	private void heard() {
		InputConnection c = connection();
		CharSequence a = c == null ? null : c.getTextBeforeCursor(BEFORE, 0),
			b = c == null ? null : c.getTextAfterCursor(BEFORE, 0);
		if (a != null && b != null) typed.saw(a.toString() + b);
	}

	// ----- Text -----

	/** Where the keys write: the application, or the page over them. Whoever asks for it may write. */
	@Override
	public InputConnection getCurrentInputConnection() {
		settle();
		read = null;
		return typing == null ? field() : typing;
	}

	/** The same, for a question that changes nothing; null while the page is made anew, and answers late or not at all. */
	private InputConnection connection() {
		settle();
		return typing != null ? typing : turning ? null : field();
	}

	/**
	 * Whether Android shows the keyboard again for another shape of the screen. Meanwhile it makes the page anew, with what
	 * the keyboard still covers: the keys of the upright screen are nearly as high as a page on its side, whose field then
	 * has no height, loses the cursor, and closes the keyboard. So the new height is told as soon as may be: from its version
	 * 12 on, Android leaves the window as it is when asked in method.xml, before that it makes it again; the former keys
	 * measure themselves for the new shape, and the new ones, longer to make, take their place before anything is drawn. A
	 * question to the page would make all of it wait.
	 */
	private boolean turning;
	/** Whether the former keys stand for the new ones, and the field that waits for these, or null. */
	private boolean former;
	private EditorInfo started;
	/** The time a page that stays the same is left alone; a page made anew brings its own questions. */
	private static final int CALM_MS = Shared.Tuning.TYPIST_CALM_MS;
	private final Runnable turned = new Runnable() {
		public void run() {
			if (view == null || !isInputViewShown()) return;
			read = null;
			auto();
			tips();
			view.invalidate();
		}
	};

	/** Lets the keys write in `s`, with no page above them; null gives them back to the application. */
	void aside(PageInput s) {
		typing = s;
		drawable();
		read = null;
	}

	boolean writes(PageInput s) {
		return typing == s;
	}

	View keys() {
		return view;
	}

	/** The keys, the capital and the bar follow a text changed otherwise. */
	void followed() {
		done();
	}

	/** Something other than the keys is about to change the text. */
	void changing() {
		last = null;
		remember(History.OTHER);
	}

	/** The field of the application. */
	InputConnection field() {
		return super.getCurrentInputConnection();
	}

	/**
	 * The line before the cursor, kept while nothing can have changed it: each question waits for the process of the
	 * application, and one key used to ask the same one ten times. Null when it must be asked again.
	 */
	private String read;
	/** The text around the cursor the bar was made for, or null when the bar holds something else than an answer to it. */
	private String seen;

	private String before() {
		if (read != null) return read;
		InputConnection c = connection();
		following = null;
		if (c != null && Build.VERSION.SDK_INT >= 31) {
			// The three answers in one question.
			SurroundingText around = c.getSurroundingText(BEFORE, AFTER, 0);
			if (around != null && around.getSelectionStart() >= 0) {
				String all = around.getText().toString();
				marked = around.getSelectionStart() != around.getSelectionEnd();
				following = all.substring(Math.max(around.getSelectionStart(), around.getSelectionEnd()));
				read = line(all.substring(0, Math.min(around.getSelectionStart(), around.getSelectionEnd())));
				return read;
			}
		}
		CharSequence s = c == null ? null : c.getTextBeforeCursor(BEFORE, 0);
		read = line(s == null ? "" : s.toString());
		return read;
	}

	private static String line(String t) {
		// The application cuts where it was told to, even in the middle of an emoji.
		if (!t.isEmpty() && Character.isLowSurrogate(t.charAt(0))) t = t.substring(1);
		return t.substring(t.lastIndexOf('\n') + 1);
	}

	/** How many characters are read on each side of the cursor. */
	private static final int BEFORE = Shared.Tuning.TYPIST_BEFORE,
		AFTER = 40;
	/** What follows the cursor, and whether text is selected, as long as the line before is kept; null until asked. */
	private String following;
	private boolean marked;

	private String following() {
		before();
		if (following != null) return following;
		InputConnection c = connection();
		CharSequence s = c == null ? null : c.getSelectedText(0),
			t = c == null ? null : c.getTextAfterCursor(AFTER, 0);
		marked = s != null && s.length() > 0;
		following = t == null ? "" : t.toString();
		return following;
	}

	/** All that the bar answers to. */
	private String around() {
		return before() + '\n' + following() + '\n' + marked;
	}

	/** What Undo goes back to; see `remember(int)`. */
	private final History history = new History();

	/** Keeps the text as it is now, before a change of this kind. */
	private void remember(int kind) {
		InputConnection c = connection();
		if (c != null && !secret) history.before(c, kind, SystemClock.uptimeMillis());
	}

	private static int kind(int remove, String text) {
		if (text.isEmpty()) return History.DELETE;
		if (text.codePointCount(0, text.length()) > 1 || remove > 0) return History.OTHER;
		return Character.isLetterOrDigit(text.codePointAt(0)) || "'’-".contains(text) ? History.LETTER : History.SPACE;
	}

	/** A key pressed during a dictation keeps the words heard so far, and ends it. */
	private void unhear(InputConnection c) {
		if (hearing) silence(c);
	}

	private void silence(InputConnection c) {
		hearing = false;
		c.finishComposingText();
		dictee.stop();
		view.listening = false;
		notice = "";
	}

	/** A key was touched while the keyboard listened: it stops at once, and what it heard stays. */
	private void hush() {
		InputConnection c = dictee.on() ? getCurrentInputConnection() : null;
		if (c != null) silence(c);
	}

	/** Writes a text of the keys or of the bar. */
	private void put(int remove, CharSequence text) {
		made += Character.codePointCount(text, 0, text.length());
		gone += remove;
		swap(remove, text);
	}

	/** Writes a text that is no typing: one copied or dictated, or what comes back. */
	private void swap(int remove, CharSequence text) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		unhear(c);
		chosen = false;
		spaced = null;
		// What a hotstring or the bar wrote is no word of the keys: nothing judges it again.
		if (remove > 0 || text.length() > 2) ended.clear();
		remember(kind(remove, text.toString()));
		c.beginBatchEdit();
		if (remove > 0) c.deleteSurroundingText(remove, 0);
		c.commitText(text, 1);
		c.endBatchEdit();
	}

	/** Looks for the hotstring that would have written the word that `ch` ends. */
	private void teach(String before, String ch) {
		if (!plain || before.isEmpty() || Character.isLetterOrDigit(ch.codePointAt(0)) || "'’-_@".contains(ch)) return;
		if (!Store.prefs(this).getBoolean(Lessons.ON, Shared.Defaults.LESSONS) || ch.equals(Hotstrings.MAGIC)) return;
		if (!written.isEmpty() && before.endsWith(written)) return;
		if (lessons == null) lessons = new Lessons(hot());
		lesson = lessons.of(before);
	}

	static final String STAR_SPACE = "starSpace",
		TIP_SPACE = "tipSpace";
	/** Whether a word is followed by a space in this field: neither an address, nor code, nor a terminal. */
	private boolean spaces;
	/** Whether the field is for a search: what is looked for has neither a capital nor a period of its own. */
	private boolean searches;
	/** The line up to the cursor as our own space left it, while the next key may still take it back; or null. */
	private String spaced;
	/** The line up to the sign that took our space, while the next key may make a face of it; or null. */
	private String faced;

	/** Writes a text and the space after it, when one is wanted there. */
	private void apart(int remove, String text, boolean wanted) {
		String b = before(),
			whole = b.substring(0, Math.max(0, b.length() - remove)) + text;
		boolean space = wanted && spaces && !quiet() && Apart.wanted(whole, following());
		put(remove, space ? text + " " : text);
		if (space) spaced = before();
	}

	private boolean spaceAfterTip() {
		return Store.prefs(this).getBoolean(TIP_SPACE, Shared.Defaults.TIP_SPACE);
	}

	/** Whether the cursor is still right after our own space. */
	private boolean spaced() {
		return spaced != null && spaced.equals(before());
	}

	/** Leaves the text as it is typed, or not any more; the bar says what it means the moment it starts. */
	private void quiet(boolean yes) {
		view.quiet = yes;
		last = null;
		said(yes ? Shared.Texts.KEYBOARD_LEFT_ALONE : "");
		auto();
	}

	private boolean quiet() {
		return view != null && view.quiet;
	}

	/** It lasts as long as the keyboard is open: nobody should wonder tomorrow why nothing is corrected. */
	@Override
	public void onWindowHidden() {
		super.onWindowHidden();
		DrawnKeys.up(false);
		// What it would write next is not for the field that comes next.
		stopped();
		if (view != null) view.quiet = false;
	}

	/** The capitals of this field. */
	private final Capitals capitals = new Capitals();

	/**
	 * A letter right after the sign that ended a word: it was the name of a site, of a file or the start of an address, and
	 * what was typed comes back with it.
	 */
	private boolean reopened(String ch) {
		if (last == null || chosen || typing != null || last.insert.isEmpty()) return false;
		String sign = last.insert.substring(last.insert.length() - 1);
		if (!Token.goesOn(sign, ch) || !last.restore.endsWith(sign) || !stands(last.insert)) return false;
		if (last == corrected) for (Part p : undoing.parts) mended.remove(p.good);
		put(last.insert.length(), last.restore + ch);
		last = null;
		return true;
	}

	/**
	 * Writes the no-break space of the unit that this key ends, where the user asked for it.
	 *
	 * @param written What the key writes after it: nothing when it sends the text.
	 */
	private boolean united(String ch, String written) {
		if (!ties() || !Store.prefs(this).getBoolean(Extras.UNITS, Shared.Defaults.UNIT_SPACE)) return false;
		String u = Extras.unit(before(), ch);
		if (u == null) return false;
		int typed = u.length() - ch.length();
		put(typed, u.substring(0, typed) + written);
		last = null;
		return true;
	}

	/** Whether a space of the user may become one at which no line breaks. */
	private boolean ties() {
		return spaces && !secret && !numbers && !chosen && typing == null && !quiet();
	}

	/** The spaces beside the signs of French, and what the last of them wrote. */
	private final SignSpaces signs = new SignSpaces();
	private Hotstrings.Edit parted;

	/** Types one character, and settles the no-break space of the sign it is or follows, where the user asked for it. */
	private void type(String ch) {
		if (!ties() || !Store.prefs(this).getBoolean(Extras.FRENCH, Shared.Defaults.FRENCH_SPACE)) {
			signs.forget();
			write(ch);
			return;
		}
		SignSpaces.Edit back = signs.settles(before(), ch);
		if (back != null) {
			replaces(back);
			if (last == parted) last = null;
			else if (last != null) last.insert = ended(last.insert, back);
		}
		write(ch);
		String text = before();
		if (back != null || !SignSpaces.reads(ch) || !text.endsWith(ch)) return;
		SignSpaces.Edit e = signs.after(text, words.apartIn(text));
		if (e == null) return;
		replaces(e);
		// What the sign made of the word before it comes back with the space.
		if (last != null && last.insert.endsWith(e.erase)) {
			last.insert = ended(last.insert, e);
			return;
		}
		last = parted = new Hotstrings.Edit();
		last.insert = e.insert;
		last.restore = e.erase;
		lastAt = SystemClock.uptimeMillis();
	}

	/** The words before still have to be judged once the end of the text changed. */
	private void replaces(SignSpaces.Edit e) {
		List<Part> judged = new ArrayList<Part>(ended);
		put(e.erase.length(), e.insert);
		ended.addAll(judged);
	}

	private static String ended(String text, SignSpaces.Edit e) {
		return text.substring(0, text.length() - e.erase.length()) + e.insert;
	}

	/** A hotstring that would open inside the name of a site, of a file or of a user; the magic key is always meant. */
	private boolean inside(Hotstrings.Edit e, String ch) {
		if (e == null || ch.equals(Hotstrings.MAGIC)) return false;
		String w = current();
		return quiet() || (e.remove < w.length() && Token.named(w));
	}

	/** Writes one character through the hotstrings. */
	private void write(String ch) {
		lesson = null;
		capitals.typed(ch, before());
		if (reopened(ch) || united(ch, ch)) return;
		// A letter after a drawn word begins the next one: « is » then « a » was « isa ».
		if (
			last != null && last == tracedAs && spaces && !chosen && Character.isLetter(ch.codePointAt(0)) && joins(before())
		) put(0, " ");
		if (spaced()) {
			if (ch.equals(" ")) {
				// The one that is there: it is now a space like another.
				spaced = null;
				last = null;
				return;
			}
			if (Apart.takes(ch, spaced, words.apartIn(spaced))) {
				put(1, "");
				faced = Apart.faced(before(), ch);
			}
		} else if (faced != null) {
			boolean face = Apart.faces(faced, before(), ch);
			String sign = faced.substring(faced.length() - 1);
			faced = null;
			// « hello » and « :) »: the colon was the eyes, and its space comes back.
			if (face) {
				put(1, " " + sign + ch);
				return;
			}
		}
		if (typing != null || numbers) {
			put(0, ch);
			return;
		}
		if (chosen) {
			// What is typed replaces the selection: the text before it is not being written, and stays.
			last = null;
			put(0, ch);
			return;
		}
		if (!secret && mails && !ch.equals(Hotstrings.MAGIC)) {
			String w = current();
			if (mailAlone && ch.equals(" ")) return; // An address has none.
			if (ch.equals("@") && !w.isEmpty()) {
				put(w.length(), Mails.small(w) + ch);
				last = null;
				return;
			}
			if (mailField || w.indexOf('@') > 0) {
				last = null;
				token = w;
				if (ch.equals(" ") || ch.equals(LINE)) remember();
				put(0, ch);
				return;
			}
		}
		if (!secret) {
			String b = before();
			Hotstrings.Edit e = fired(b, ch, true);
			String spelled = spelling(b, ch, e);
			// The word was given back: its hotstring would write it again.
			if (spelled != null && refused.contains(e.trigger)) e = null;
			if (e == null && accept(b, ch)) return;
			if (e == null) teach(b, ch);
			boolean guessed = guessing() && guess.live();
			if ((e == null || spelled != null) && !guessed && !ch.equals(LINE) && correct(b, ch)) return;
			if (e == null) count(b, ch);
			else written = e.insert.trim();
			if (e != null) {
				if (ch.equals(Hotstrings.MAGIC)) apart(
					e.remove,
					e.insert,
					Store.prefs(this).getBoolean(STAR_SPACE, Shared.Defaults.STAR_SPACE)
				);
				else put(e.remove, e.insert);
				last = e;
				lastAt = SystemClock.uptimeMillis();
				return;
			}
			last = null;
			int n = b.length();
			if (
				ch.equals(" ") &&
				n > 1 &&
				b.charAt(n - 1) == ' ' &&
				Character.isLetterOrDigit(b.codePointBefore(n - 1)) &&
				spaces &&
				!searches &&
				!quiet() &&
				!Token.number(b.substring(0, n - 1)) &&
				Store.prefs(this).getBoolean("point", Shared.Defaults.POINT)
			) {
				put(1, ". ");
				last = new Hotstrings.Edit();
				last.insert = ". ";
				last.restore = "  ";
				lastAt = SystemClock.uptimeMillis();
				return;
			}
			if (ch.equals(Hotstrings.MAGIC) && !b.isEmpty()) {
				int c = b.codePointBefore(b.length());
				if (Character.isLetterOrDigit(c)) {
					put(0, new String(Character.toChars(c)));
					return;
				}
			}
		}
		put(0, ch);
	}

	@Override
	public void touched(String v, float x, float y) {
		// After a dead key the letter written is not that of the key.
		boolean letter = v.length() == 1 && view.dead == null && Character.isLetter(v.charAt(0));
		if (letter) {
			if (paced == pace.length) System.arraycopy(pace, 1, pace, 0, --paced);
			pace[paced++] = view.moment();
		}
		if (v.length() == 1 && view.dead == null) words.touch(v, x, y);
		else words.lift();
		value(v);
		// The sign that ends a word still asks how its letters came.
		if (!letter) paced = 0;
	}

	/** What makes letters of the signals of this board; null until one gives some. */
	private Way way;
	/** Whether that one was made with the words of the dictionary. */
	private boolean worded;

	@Override
	public void rests(boolean on) {
		if (way != null || (on && layout.big.way != null)) way().touched(on);
	}

	private Way way() {
		if (way != null) return way;
		worded = plain && !secret;
		way = Way.of(
			layout.big.way,
			this,
			view.likely,
			worded ? line() : null,
			new Way.Host() {
				public void wrote(String text) {
					Way w = way;
					view.dry();
					// Its own letter must not end it again.
					way = null;
					value(view.shift > 0 ? Hotstrings.upper(text) : text);
					way = w;
					view.buzz(android.view.HapticFeedbackConstants.CLOCK_TICK);
				}

				public void waits() {
					tips();
					view.invalidate();
				}

				public void refused() {
					view.dry();
					view.buzz(android.view.HapticFeedbackConstants.LONG_PRESS);
					waits();
				}
			}
		);
		return way;
	}

	private Way.Line line() {
		return new Way.Line() {
			public String before() {
				return Clavier.this.before();
			}

			public void write(int remove, String text) {
				last = null;
				words.lift();
				put(remove, text);
				view.buzz(android.view.HapticFeedbackConstants.CLOCK_TICK);
				done();
			}

			public int shift() {
				return view.shift;
			}

			public boolean ready() {
				return words.ready();
			}

			public int likely(String word) {
				return words.likely(word);
			}
		};
	}

	/** The signals waiting, and the letters they lead to. */
	private boolean waits(List<Tip> l) {
		if (way == null) return false;
		for (final String s : way.offers())
			l.add(
				new Tip("", s, null) {
					public void run() {}
				}
			);
		return !l.isEmpty();
	}

	/** The word of the keys of several letters; null until a board that has some is in use. */
	private Guess guess;

	private boolean guessing() {
		if (layout == null || layout.big == null || !layout.big.guess) return false;
		if (guess == null) guess = new Guess(
			new Guess.Host() {
				public String before() {
					return Clavier.this.before();
				}

				public ergopti.dictionary.KeySearch search() {
					return plain && !secret ? words.search() : null;
				}

				public List<ergopti.dictionary.KeySearch.Found> found(String before, int count) {
					return words.meant(before, count);
				}

				public void write(int remove, String text) {
					last = null;
					words.lift();
					put(remove, text);
				}
			}
		);
		return true;
	}

	/** What a physical keyboard types while the screen has big keys, which have no place on it: the last usual layout. */
	private Layout spare;

	private Layout pressed() {
		if (layout.big == null) return layout;
		if (spare != null) return spare;
		for (String id : Store.used(this)) {
			if (id.startsWith(Big.NAMED)) continue;
			return (spare = Store.layout(this, id));
		}
		return (spare = Store.layout(this, Shared.Defaults.LAYOUT));
	}

	/** Where the finger fell that erases now, near the edge of its key; or null. */
	private float[] edge;

	@Override
	public void beside(int kind, float x, float y) {
		if (kind == Board.BACK) edge = new float[] { x, y };
		else if (kind == Board.ENTER) brushed = new float[] { x, y };
		else if (kind == Board.STAR) words.touch(Hotstrings.MAGIC, x, y);
		else words.slip(new float[] { x, y });
	}

	/** Whether Ctrl or Alt was waiting for this key, sent with it: a text of the layout, or a key of Board. */
	private boolean combined(String text, int kind) {
		// Nearly every key stops here, before the connection is taken, which forgets the text already read.
		if (view == null || !view.mods.armed()) return false;
		InputConnection c = getCurrentInputConnection();
		if (c == null) return false;
		last = null;
		words.lift();
		// The capital that opens a sentence is not a Shift: Ctrl C stays Ctrl C there.
		if (text != null) view.mods.send(c, text, view.held() || view.shift == 2);
		else view.mods.send(c, Modifiers.key(kind), 0);
		done();
		return true;
	}

	@Override
	public void picked(String v) {
		if (!secret && learns) HeldUses.use(Store.prefs(this), v);
		value(v);
	}

	@Override
	public void value(String v) {
		starting = null;
		hush();
		// What waits is a letter of its own, before the space or the star that follows it.
		if (way != null && !Way.is(v)) way.end();
		if (combined(v, 0)) return;
		if (view.dead != null) {
			// The dead key comes from the layout drawn, else from the one the keys stand for.
			Layout from = layout.dead.containsKey(view.dead) ? layout : pressed();
			v = from.combined(view.dead, v);
			view.dead = null;
		}
		if (Layout.isDead(v)) {
			view.dead = v.substring(1);
			view.used();
			view.invalidate();
			return;
		}
		if (
			v.equals(Hotstrings.MAGIC) &&
			view.shift == 1 &&
			view.byHand &&
			Store.prefs(this).getBoolean(CAPS_WORD, Shared.Defaults.CAPS_WORD)
		) {
			view.shift = 0;
			capsWord.toggle();
			capsShown();
			return;
		}
		v = capsWord.apply(v);
		capsShown();
		if (v.equals(Hotstrings.MAGIC)) {
			if (selected.making()) {
				selected.save();
				return;
			}
			if (chosen && prose && typing == null && selected.make()) return;
		}
		if (Way.is(v)) {
			way().takes(v.substring(1));
			return;
		}
		if (guessing() && guess.takes(v, view.moment())) {
			pressed(false);
			done();
			return;
		}
		if (wraps(v)) {
			pressed(false);
			return;
		}
		notes();
		for (int i = 0; i < v.length(); ) {
			int n = Character.charCount(v.codePointAt(i));
			type(v.substring(i, i + n));
			i += n;
		}
		counts(true);
		done();
	}

	/** Puts a sign around the selected text; false when it replaces it, as any other key does. */
	private boolean wraps(String sign) {
		SharedPreferences p = Store.prefs(this);
		if (
			!chosen || !spaces || secret || numbers || typing != null || !p.getBoolean(Wrap.ON, Shared.Defaults.WRAP)
		) return false;
		Wrap w = Wrap.of(sign, Wrap.groups(p));
		if (w == null) return false;
		changing();
		words.lift();
		InputConnection c = getCurrentInputConnection();
		// The application may close its field while its text is still selected.
		if (c == null || !w.around(c)) return false;
		done();
		return true;
	}

	private android.content.SharedPreferences settings;

	/** Asked some thirty times at each key and each drawing, and Android makes objects to find the same one again. */
	@Override
	public android.content.SharedPreferences getSharedPreferences(String name, int mode) {
		if (!name.equals(Store.SETTINGS)) return super.getSharedPreferences(name, mode);
		if (settings == null) settings = super.getSharedPreferences(name, mode);
		return settings;
	}

	private void done() {
		token = "";
		view.used();
		auto();
		wrote = begun = true;
		tips();
		wrote = false;
		view.invalidate();
	}

	/**
	 * The line ends: the space of ours goes, and the last word may be a hotstring.
	 * @param line Whether a new line follows, not a message that is sent.
	 * @return Whether the last word was corrected, its new line with it.
	 */
	private boolean ends(boolean line) {
		remember();
		boolean fixed = false;
		if (spaced()) put(1, "");
		if (!secret && !numbers && !chosen && !mailField && current().indexOf('@') < 0) {
			Hotstrings.Edit e = quiet() ? null : hot().press(before(), "\n");
			if (e != null) {
				String s = e.insert;
				put(e.remove, s.endsWith("\n") ? s.substring(0, s.length() - 1) : s);
			} else {
				if (!(guessing() && guess.live())) fixed = sent(before(), line ? LINE : "");
				if (!fixed) count(before(), LINE);
			}
		}
		if (!fixed) last = null;
		return fixed;
	}

	/** Whether Enter begins a new line in this field. */
	private static boolean lines(EditorInfo a) {
		return a != null && (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0 && Enter.action(a) == 0;
	}

	@Override
	public void enter() {
		hush();
		float[] at = brushed;
		brushed = null;
		broken = null;
		if (way != null) way.end();
		if (selected.making()) {
			selected.save();
			return;
		}
		if (combined(null, Board.ENTER)) return;
		if (typing != null) {
			((Page) list).entered();
			return;
		}
		EditorInfo a = getCurrentInputEditorInfo();
		int act = Enter.action(a);
		boolean multi = a != null && (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0,
			no = a == null || (a.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0;
		String line = before();
		notes();
		boolean lines = lines(a),
			fixed = united(LINE, lines ? LINE : "") || ends(lines);
		InputConnection c = getCurrentInputConnection();
		if (c != null && act != 0) c.performEditorAction(act);
		else if (multi) {
			if (!fixed) put(0, LINE);
		} else sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER);
		// Sent, the key stands for the line it does not write.
		if (act != 0 || !multi) made++;
		counts(true);
		// Most of these fields send or search, and what was sent must not come back.
		if (!multi || !no) history.clear();
		done();
		if (at != null && c != null && lines) broken = Break.of(line, c.getTextBeforeCursor(BEFORE, 0), at);
	}

	/** Where the finger fell that pressed Enter near the edge of its key; or null. */
	private float[] brushed;
	/** The word that such a line break may have cut; or null. */
	private Break broken;

	/** A word before a line break: what the keys wrote of it, what stood once the line ended, and the line before it. */
	private static final class Break {

		final String line, typed, stood;
		final float[] at;

		private Break(String line, String typed, String stood, float[] at) {
			this.line = line;
			this.typed = typed;
			this.stood = stood;
			this.at = at;
		}

		/** The end of a line as it was typed, and the text that ends with its break; null when no word stood there. */
		static Break of(String line, CharSequence text, float[] at) {
			String all = text == null ? "" : text.toString();
			if (!all.endsWith(LINE)) return null;
			String after = line(all.substring(0, all.length() - LINE.length())),
				typed = last(line),
				stood = last(after);
			if (typed.isEmpty() || !lettered(typed) || !lettered(stood)) return null;
			return new Break(after.substring(0, after.length() - stood.length()), typed, stood, at);
		}

		private static String last(String line) {
			int from = line.length();
			while (from > 0 && !Character.isWhitespace(line.charAt(from - 1))) from--;
			return line.substring(from);
		}
	}

	/** The word that the last line break cut, when a finger missed one of its letters for Enter; or null. */
	private Part unbroken(String before, String next) {
		Break b = broken;
		if (b == null || !knownWords || !prose || before.isEmpty() || !lettered(before)) return null;
		String stood = b.stood + LINE + before;
		if (!stands(stood)) return null;
		String typed = b.typed + Predictor.BREAK + before,
			good = refused.contains(typed) ? null : words.unbroken(b.line, b.typed, b.at, before, next);
		return good == null || !learned().offers(good) ? null : new Part("", stood, typed, good);
	}

	/** Whether this text is still just before the cursor, however long it is. */
	private boolean stands(String text) {
		InputConnection c = getCurrentInputConnection();
		CharSequence s = c == null ? null : c.getTextBeforeCursor(text.length(), 0);
		return s != null && text.contentEquals(s);
	}

	@Override
	public void back() {
		pressed(true);
		float[] at = edge;
		edge = null;
		starting = null;
		hush();
		if (combined(null, Board.BACK)) return;
		if (way != null && way.back()) {
			view.dry();
			return;
		}
		if (guessing() && guess.back()) {
			done();
			return;
		}
		if (
			last != null && last == tracedAs && !Store.prefs(this).getBoolean(Extras.GLIDE, Shared.Defaults.GLIDE_BACK)
		) last = null;
		if (spaced()) {
			// The space first; what the hotstring replaced comes back with the next one.
			swap(1, "");
			lastAt = SystemClock.uptimeMillis();
		} else if (
			last != null &&
			// A drawn word is one move, whenever it is taken back.
			(last == tracedAs ||
				(Store.prefs(this).getBoolean("undo", Shared.Defaults.UNDO) &&
					SystemClock.uptimeMillis() - lastAt < UNDO_MS)) &&
			stands(last.insert.substring(last.insert.lastIndexOf('\n') + 1))
		) {
			swap(last.insert.length(), last.restore);
			signs.undone(before());
			if (last == corrected) refuse(undoing);
			if (last == tracedAs) {
				undrawn = traced;
				undrawnAt = before();
			}
			last = null;
		} else {
			last = null;
			signs.erased();
			insist(before());
			if (before().endsWith(" ")) ended.clear();
			words.erase(at);
			view.aims.erase();
			remember(History.DELETE);
			sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
		}
		done();
	}

	private final Eraser eraser = new Eraser(this);

	@Override
	public void lands() {
		eraser.lands(before());
	}

	@Override
	public void slides(int words) {
		eraser.slides(words);
	}

	@Override
	public void word() {
		pressed(true);
		unword();
	}

	/** Removes the word before the cursor, or what is selected. */
	private void unword() {
		last = null;
		InputConnection c = getCurrentInputConnection();
		CharSequence sel = c == null ? null : c.getSelectedText(0);
		String b = before();
		int i = b.length();
		if ((sel != null && sel.length() > 0) || i == 0) {
			remember(History.DELETE);
			sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
			done();
			return;
		}
		swap(i - Eraser.start(b, i), "");
		done();
	}

	@Override
	public void move(int by) {
		if (combined(null, by < 0 ? Board.LEFT : Board.RIGHT)) return;
		last = null;
		history.cut();
		for (int i = 0; i < Math.abs(by); i++) sendDownUpKeyEvents(
			by < 0 ? KeyEvent.KEYCODE_DPAD_LEFT : KeyEvent.KEYCODE_DPAD_RIGHT
		);
	}

	@Override
	public void tool(int i) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		last = null;
		if (i == 7) act("hands");
		else if (i == 10) stands();
		else if (i == KeyboardView.KEYBOARDS_TOOL) nextKeyboard();
		else if (i == KeyboardView.HIDE_TOOL) hide();
		else if (i == KeyboardView.PASSWORDS_TOOL) passwords(c);
		else if (i == 8) emojis();
		else if (i == 9) gifs();
		else if (i == 4) clips();
		else if (i == 5) speak();
		else if (i == 6) voice();
		else if (i == 0) {
			words.lift();
			// Nothing remembered: the application may know more.
			if (!history.undo(c)) {
				c.performContextMenuAction(android.R.id.undo);
				go(KeyEvent.KEYCODE_Z, CONTROL);
			}
			done();
		} else {
			String clean = i == 3 ? clips.cleaned() : null;
			if (clean != null) {
				paste(clean);
				return;
			}
			if (i == 3) remember(History.OTHER);
			int paste = Store.prefs(this).getBoolean(PLAIN_PASTE, Shared.Defaults.PLAIN_PASTE)
				? android.R.id.pasteAsPlainText
				: android.R.id.paste;
			c.performContextMenuAction(new int[] { 0, android.R.id.selectAll, android.R.id.copy, paste }[i]);
			if (i == 2 && Store.prefs(this).getBoolean(Extras.COPY, Shared.Defaults.COPY_DROPS)) dropped(c);
		}
	}

	/** What was copied is selected no more: the next key would erase it. */
	private void dropped(InputConnection c) {
		android.view.inputmethod.ExtractedText t = c.getExtractedText(
			new android.view.inputmethod.ExtractedTextRequest(),
			0
		);
		if (t == null || t.selectionEnd < 0 || t.selectionStart == t.selectionEnd) return;
		int end = t.startOffset + Math.max(t.selectionStart, t.selectionEnd);
		c.setSelection(end, end);
	}

	/** Asks Android to fill the field: it shows the manager the user chose, and the keyboard reads nothing of it. */
	private void passwords(InputConnection c) {
		android.view.autofill.AutofillManager m = getSystemService(android.view.autofill.AutofillManager.class);
		if (m == null || !m.isEnabled()) said("Aucun gestionnaire de mots de passe choisi dans Android");
		else c.performContextMenuAction(android.R.id.autofill);
	}

	/** Whether « Coller » leaves out bold, colors and sizes. */
	static final String PLAIN_PASTE = "plainPaste";
	private static final int CONTROL = Modifiers.CONTROL,
		SHIFTED = Modifiers.SHIFTED;

	/** What a gesture of several fingers, or a key on another layer, does. */
	@Override
	public void act(String a) {
		if (Workflows.is(a)) {
			try {
				if (suites == null) suites = new Workflows(this);
			} catch (org.json.JSONException e) {
				throw new IllegalStateException(e);
			}
			suites.start(Needs.given(a), secret);
			return;
		}
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		if (a.equals("capsword")) {
			capsWord.toggle();
			capsShown();
			return;
		}
		if (Actions.has(a)) {
			int[] keys = Actions.keys(a);
			if (keys != null) {
				go(keys[0], keys[1]);
				return;
			}
			last = null;
			if (Actions.edits(a)) remember(History.DELETE);
			Actions.run(this, c, a, current());
			done();
			return;
		}
		if (Needs.asks(Needs.id(a))) {
			given(c, Needs.id(a), Needs.given(a));
			return;
		}
		if (a.equals("escape")) go(KeyEvent.KEYCODE_ESCAPE, 0);
		else if (a.equals("back")) back();
		else if (a.equals("word")) word();
		else if (a.equals("enter")) enter();
		else if (a.equals("tab")) tab();
		else if (a.equals("left")) move(-1);
		else if (a.equals("right")) move(1);
		else if (a.equals("undo")) tool(0);
		else if (a.equals("all")) tool(1);
		else if (a.equals("copy")) tool(2);
		else if (a.equals("paste")) tool(3);
		else if (a.equals("clips")) clips();
		else if (a.equals("speak")) speak();
		else if (a.equals("voice")) voice();
		else if (a.equals("stand")) stands();
		else if (a.equals(KeyboardView.QUIET)) quiet(!view.quiet);
		else if (a.equals("hands")) {
			SharedPreferences p = Store.prefs(this);
			(Mode.now(p, true) == Mode.WHOLE ? Mode.SPLIT : Mode.WHOLE).use(p);
		} else if (a.equals("delete")) {
			if (combined(null, Board.DELETE)) return;
			last = null;
			remember(History.DELETE);
			sendDownUpKeyEvents(KeyEvent.KEYCODE_FORWARD_DEL);
			done();
		} else if (a.equals("deleteword")) after();
		else if (a.equals("lineup") || a.equals("linedown")) {
			if (combined(null, a.equals("lineup") ? Board.ARROW_UP : Board.ARROW_DOWN)) return;
			last = null;
			sendDownUpKeyEvents(a.equals("lineup") ? KeyEvent.KEYCODE_DPAD_UP : KeyEvent.KEYCODE_DPAD_DOWN);
		} else if (a.equals("newline")) {
			last = null;
			remember(History.SPACE);
			c.commitText("\n", 1);
			done();
		} else if (a.equals("backtab")) go(KeyEvent.KEYCODE_TAB, SHIFTED);
		else if (a.equals("selectleft")) go(KeyEvent.KEYCODE_DPAD_LEFT, SHIFTED);
		else if (a.equals("selectright")) go(KeyEvent.KEYCODE_DPAD_RIGHT, SHIFTED);
		else if (a.equals("selectup")) go(KeyEvent.KEYCODE_DPAD_UP, SHIFTED);
		else if (a.equals("selectdown")) go(KeyEvent.KEYCODE_DPAD_DOWN, SHIFTED);
		else if (a.equals("redo")) {
			last = null;
			words.lift();
			if (!history.redo(c)) {
				c.performContextMenuAction(android.R.id.redo);
				go(KeyEvent.KEYCODE_Z, CONTROL | SHIFTED);
			}
			done();
		} else if (a.equals("selectword")) grow();
		else if (a.equals("cut")) {
			last = null;
			remember(History.OTHER);
			c.performContextMenuAction(android.R.id.cut);
		} else if (a.equals("wordleft")) go(KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON);
		else if (a.equals("wordright")) go(KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON);
		else if (a.equals("start")) go(KeyEvent.KEYCODE_MOVE_HOME, 0);
		else if (a.equals("end")) go(KeyEvent.KEYCODE_MOVE_END, 0);
		else if (a.equals("docstart")) go(KeyEvent.KEYCODE_MOVE_HOME, CONTROL);
		else if (a.equals("docend")) go(KeyEvent.KEYCODE_MOVE_END, CONTROL);
		else if (a.equals("lock")) {
			view.shift = view.shift == 2 ? 0 : 2;
			view.invalidate();
		} else if (a.equals("emoji")) emojis();
		else if (a.equals("layouts")) list();
		else if (a.equals("lastlayout")) {
			List<String> l = Store.used(this);
			if (l.size() > 1) Store.choose(this, l.get(1));
		} else if (a.equals("globe")) nextKeyboard();
		else if (a.equals("settings")) settings();
		else if (a.equals("hide")) hide();
		else throw new IllegalArgumentException("action " + a);
	}

	/** Does an action that needs something, with what the user gave; without it, there is nothing to do. */
	private void given(InputConnection c, String id, String given) {
		if (given == null) return;
		last = null;
		if (id.equals(Needs.WRAP)) {
			remember(History.OTHER);
			Needs.wrap(given).around(c);
			done();
		} else if (id.equals(Bottom.TEXT)) {
			notes();
			put(0, given);
			counts(true);
			done();
		} else Actions.open(this, Needs.of(id, given));
	}

	/** Selects the word at the cursor; what is selected already grows to its sentence, then to the whole text. */
	private void grow() {
		last = null;
		words.lift();
		InputConnection c = getCurrentInputConnection();
		android.view.inputmethod.ExtractedText t = c.getExtractedText(
			new android.view.inputmethod.ExtractedTextRequest(),
			0
		);
		if (t == null || t.text == null || t.selectionStart < 0) {
			c.performContextMenuAction(android.R.id.selectAll);
			return;
		}
		int[] r = Words.grow(
			t.text.toString(),
			Math.min(t.selectionStart, t.selectionEnd),
			Math.max(t.selectionStart, t.selectionEnd)
		);
		c.setSelection(t.startOffset + r[0], t.startOffset + r[1]);
	}

	private void drawable() {
		// A page over the keys has its own Enter.
		view.enters(
			typing == null && Store.prefs(this).getBoolean(Enter.ON, Shared.Defaults.ENTER_SIGN)
				? Enter.of(getCurrentInputEditorInfo())
				: Enter.LINE
		);
		// The search of a page takes letters one by one.
		view.drawable = !secret && !numbers && prose && typing == null && Drawn.on(Store.prefs(this));
	}

	/** The word just drawn, and what else the trace could be; null once the text went on. */
	private String traced;
	/** The drawn word that Backspace has just taken back, or null, and the text it left. */
	private String undrawn, undrawnAt;
	private Hotstrings.Edit tracedAs;
	private List<String> others;

	/** A word was drawn over the keys: it is written after a space, and Backspace takes it back whole. */
	@Override
	public void drew(float[] x, float[] y, int n, Glide.Keys keys) {
		if (getCurrentInputConnection() == null) return;
		hush();
		words.lift();
		String b = before();
		boolean apart = !chosen && joins(b);
		if (apart && studies()) learn(b);
		List<String> all = new ArrayList<String>();
		drawing.own(learned().often(), named.names(), words.elisions());
		for (String w : drawing.find(x, y, n, keys, apart ? b + " " : b, words))
			if (learned().offers(w)) all.add(cased(words.written(w)));
		// Erased, then drawn again at the same place: it was not that word.
		if (b.equals(undrawnAt)) for (int i = 0; i < all.size(); i++) if (all.get(i).equalsIgnoreCase(undrawn)) {
			all.add(all.remove(i));
			break;
		}
		undrawn = null;
		if (all.isEmpty()) {
			said(Shared.Texts.KEYBOARD_NOTHING_READ);
			return;
		}
		Hotstrings.Edit e = new Hotstrings.Edit();
		String after = following(),
			word = (apart ? " " : "") + all.get(0);
		// In the middle of a text the next word keeps its distance.
		e.insert = !after.trim().isEmpty() && Apart.wanted(b + word, after) ? word + " " : word;
		e.restore = "";
		// The finger went down once, as for a key.
		notes();
		put(0, e.insert);
		counts(true);
		last = e;
		lastAt = SystemClock.uptimeMillis();
		traced = all.get(0);
		tracedAs = e;
		others = all.subList(1, all.size());
		done();
	}

	/** Whether a space stands between this text and the next word. */
	private static boolean joins(String b) {
		if (b.isEmpty()) return false;
		int c = b.codePointBefore(b.length());
		return Character.isLetterOrDigit(c) || ",;:!?.…)]»%".indexOf(c) >= 0;
	}

	/** The capital that Shift asked for, or that begins a sentence. */
	private String cased(String w) {
		if (view.shift == 0) return w;
		if (view.shift == 2) return Hotstrings.upper(w);
		int first = Character.charCount(w.codePointAt(0));
		return Hotstrings.upper(w.substring(0, first)) + w.substring(first);
	}

	/** The last two words as one, where they make one. */
	private void whole(List<Tip> l) {
		final String b = before(),
			one = words.whole(b);
		if (one == null) return;
		final int parts = b.length() - b.lastIndexOf(' ', b.lastIndexOf(' ') - 1) - 1;
		l.add(
			new Word(one) {
				public void run() {
					take(parts, one);
				}
			}
		);
	}

	/** What else the word just drawn could be, first in the bar until the text goes on. */
	private boolean drawn(List<Tip> l, int most) {
		if (others == null) return false;
		if (!before().endsWith(traced) || !following().trim().isEmpty()) {
			others = null;
			return false;
		}
		for (final String s : others.subList(0, Math.min(others.size(), 2 * most)))
			l.add(
				new Word(s) {
					public void run() {
						int n = traced.length();
						traced = s;
						others = null;
						instead(n, 0, s);
					}
				}
			);
		return !others.isEmpty();
	}

	static final String CASES = "shiftCase";
	/** A longer selection is no word, and may be a whole page. */
	private static final int CASED_MOST = Shared.Tuning.TYPIST_CASED_MOST;

	/**
	 * A tap only changes what is selected. In a word it is for the next key, « ? » at its end or Backspace that removes
	 * what follows: Shift is held there.
	 */
	@Override
	public boolean cased(boolean held) {
		if (
			secret || numbers || typing != null || !Store.prefs(this).getBoolean(CASES, Shared.Defaults.SHIFT_CASE)
		) return false;
		String b = before(),
			a = following();
		int left = b.length(),
			right = 0;
		if (!marked) {
			if (!held) return false;
			while (Words.letterBefore(b, left) < left) left = Words.letterBefore(b, left);
			while (Words.letterAfter(a, right) > right) right = Words.letterAfter(a, right);
		}
		InputConnection c = getCurrentInputConnection();
		android.view.inputmethod.ExtractedText t =
			c == null ? null : c.getExtractedText(new android.view.inputmethod.ExtractedTextRequest(), 0);
		if (t == null || t.text == null || t.selectionStart < 0 || t.selectionEnd < 0) return false;
		int from = Math.min(t.selectionStart, t.selectionEnd) - (b.length() - left),
			to = Math.max(t.selectionStart, t.selectionEnd) + right;
		if (from < 0 || from == to || to > t.text.length() || to - from > CASED_MOST) return false;
		String was = t.text.toString().substring(from, to),
			now = Words.recased(was);
		if (now.equals(was)) return false;
		last = null;
		words.lift();
		remember(History.OTHER);
		c.beginBatchEdit();
		c.setSelection(t.startOffset + from, t.startOffset + to);
		c.commitText(now, 1);
		// What was selected stays so, for the next tap; the cursor goes back into its word.
		if (marked) c.setSelection(t.startOffset + from, t.startOffset + from + now.length());
		else {
			int at = t.startOffset + from + Words.recased(was, t.selectionEnd - from);
			c.setSelection(at, at);
		}
		c.endBatchEdit();
		read = null;
		view.invalidate();
		return true;
	}

	/** Removes the word after the cursor, with the spaces before it. */
	private void after() {
		last = null;
		InputConnection c = getCurrentInputConnection();
		CharSequence t = c.getTextAfterCursor(80, 0);
		String s = t == null ? "" : t.toString();
		if (!s.isEmpty() && Character.isHighSurrogate(s.charAt(s.length() - 1))) s = s.substring(0, s.length() - 1);
		int i = 0;
		while (i < s.length() && Character.isWhitespace(s.charAt(i)) && s.charAt(i) != '\n') i++;
		int from = i;
		while (Words.letterAfter(s, i) > i) i = Words.letterAfter(s, i);
		// One sign, whole: half of an emoji made of several would be another one.
		if (i == from) i = Words.signAfter(s, i);
		if (i > 0) {
			remember(History.DELETE);
			c.deleteSurroundingText(0, i);
		}
		done();
	}

	void go(int key, int meta) {
		last = null;
		view.mods.send(getCurrentInputConnection(), key, meta);
	}

	@Override
	public void edit(String code) {}

	@Override
	public void tab() {
		if (combined(null, Board.TAB)) return;
		last = null;
		pressed(false);
		remember(History.SPACE);
		sendDownUpKeyEvents(KeyEvent.KEYCODE_TAB);
		done();
	}

	private String current() {
		String b = before();
		int i = b.length();
		while (
				i > 0 && !Character.isWhitespace(b.charAt(i - 1)) && b.charAt(i - 1) != '\u00a0' && b.charAt(i - 1) != '\u202f'
			)
			i--;
		return b.substring(i);
	}

	/** The bar: what the voice says, a fresh screenshot or copied text, the hotstrings, then the words. */
	private void tips() {
		seen = null;
		late = false;
		hand.removeCallbacks(again);
		offer();
		view.speaks(
			Store.prefs(this).getBoolean(KeyboardView.LANGUAGE_CUE, Shared.Defaults.LANGUAGE_CUE) && !secret
				? words.language(before())
				: null
		);
		if (late) {
			seen = null;
			hand.postDelayed(again, AGAIN_MS);
		}
		// The next key asks again: the application may have changed its text meanwhile.
		read = null;
	}

	/** The workflows, once one was asked for. */
	private Workflows suites;

	/** Stops the workflow that runs; whether there was one. */
	boolean stopped() {
		return suites != null && suites.stop();
	}

	/** What may follow in a shortcut of the physical keyboard, or the workflow that runs, changed; `said`, for a screen reader, is empty once none may. */
	void follows(String said) {
		tips();
		view.invalidate();
		if (!said.isEmpty()) view.announceForAccessibility(said);
	}

	/** The form the last copy takes in the bar for now. */
	private Offered.Form form() {
		if (!begun) return Offered.Form.FULL;
		InputConnection c = connection();
		boolean empty =
			c != null && TextUtils.isEmpty(c.getTextBeforeCursor(1, 0)) && TextUtils.isEmpty(c.getTextAfterCursor(1, 0));
		return Offered.form(true, true, empty);
	}

	/** Refuses what was copied last. */
	private final Runnable refusal = new Runnable() {
		public void run() {
			captures.done();
			clips.used();
			tips();
			view.invalidate();
		}
	};

	private void offer() {
		aside = null;
		suggest();
		if (aside != null) view.tips.add(aside);
	}

	private void suggest() {
		List<Tip> l = new ArrayList<Tip>();
		view.tips = l;
		view.ready(!secret && typing == null && usable(hotstrings) && expansion(before(), Hotstrings.MAGIC, false) != null);
		if (selected.making()) {
			selected.ask(l);
			return;
		}
		if (starting != null) {
			l.add(
				new Tip("", Shared.Texts.OPENING_ALWAYS, null) {
					public void run() {
						Store.prefs(Clavier.this).edit().putString(Opens.WITH, starting).apply();
						starting = null;
						said(Shared.Texts.OPENING_CHOSEN);
					}
				}
			);
			l.add(
				ClipTips.cross(
					Shared.Texts.OPENING_NO,
					new Runnable() {
						public void run() {
							starting = null;
							tips();
							view.invalidate();
						}
					}
				)
			);
			return;
		}
		if (suites != null) suites.offers(l);
		if (physical.offers(l)) return;
		if (!notice.isEmpty()) {
			l.add(
				new Tip("", notice, null) {
					public void run() {
						notice = "";
						if (toFix) page(Reglages.VOICE);
						else done();
					}
				}
			);
			return;
		}
		// The last thing copied is offered alone, a screenshot or a copy.
		boolean shot = !locked && captures.offers() && captures.at >= clips.last(),
			copy = !shot && !secret && typing == null && !numbers && clips.freshest() != null;
		Offered.Form form = shot || copy ? form() : Offered.Form.NONE;
		if (shot) {
			final boolean direct = takes(captures.mime);
			Tip t = new Tip("", direct ? "Insérer la capture" : "Copier la capture", captures.picture) {
				public void run() {
					capture(direct);
				}
			};
			if (form == Offered.Form.SMALL) {
				t.small = t.behind = true;
				aside = t;
			} else {
				l.add(t);
				l.add(ClipTips.refuse(refusal));
			}
		}
		view.likely.clear();
		view.writing = false;
		if (!secret && typing == null) sum(l);
		if (password && !locked && typing == null) ClipTips.secrets(
			l,
			Store.prefs(this),
			clips,
			typed.of(app),
			numbers,
			this
		);
		if (numbers && typing == null) {
			numbers(l);
			return;
		}
		if (secret || typing != null) return;
		if (chosen && prose && selected.offer(l)) return;
		if (lesson != null) l.add(
			new Tip("", Lessons.shown(lesson), null) {
				public void run() {
					lesson = null;
					tips();
				}
			}
		);
		if (waits(l)) return;
		final String w = current();
		view.writing = !w.isEmpty();
		// The keys wrote it, or the cursor went to a word that was already there: whose that one is is not known.
		if (wrote) token = w;
		else if (!w.equals(token)) token = "";
		seen = around();
		if (!sparing) view.likely.putAll(words.next(before()));
		if (!w.isEmpty()) ClipTips.named(l, clips, w, this);
		if (copy && form == Offered.Form.SMALL) aside = ClipTips.small(Store.prefs(this), clips, this);
		else if (copy) {
			int had = l.size();
			ClipTips.add(l, Store.prefs(this), clips, this);
			if (l.size() > had) l.add(ClipTips.refuse(refusal));
		}
		int most = PerApp.off(Store.prefs(this), app, PerApp.TIPS)
			? 0
			: Store.prefs(this).getInt("tips", Shared.Defaults.TIPS);
		if (most == 0) return;
		if (
			layout.big != null &&
			layout.big.teaches() &&
			w.isEmpty() &&
			!Store.prefs(this).getBoolean(Practice.OFFERED, false)
		) l.add(
			new Tip("", "Apprendre les gestes", null) {
				public void run() {
					Store.prefs(Clavier.this).edit().putBoolean(Practice.OFFERED, true).apply();
					Practice.open(Clavier.this);
					tips();
				}
			}
		);
		if (Store.prefs(this).getBoolean(Predictor.WHOLE, Shared.Defaults.WORDS_WHOLE)) whole(l);
		if (drawn(l, most) || (guessing() && guessed(l)) || touched(l, most)) return;
		if (mails) for (final String s : Mails.suggest(Store.prefs(this), Store.letters(this), w, mailField, most))
			l.add(
				new Tip("", s, null) {
					public void run() {
						last = null;
						put(w.length(), s);
						done();
					}
				}
			);
		if (mailField || (mails && w.indexOf('@') > 0)) return;
		int start = l.size();
		boolean guesses = !sparing;
		taken(l);
		// It stays first: no other offer goes before it, nor takes its place.
		int led = l.size();
		boolean spaced = led > start && l.get(start).bySpace();
		// What the star writes now comes first; a hotstring with letters left to type waits behind the likeliest words.
		List<Tip> later = new ArrayList<Tip>();
		if (w.length() >= Hotstrings.SHORTEST && usable(hotstrings)) for (Hotstrings.Entry e : hot().suggest(w, most)) {
			final String text = Hotstrings.cased(e, w);
			Tip t = new Tip(Hotstrings.shown(e, w), text, null) {
				public void run() {
					take(w.length(), text);
				}
			};
			t.left = t.hint.substring(w.length());
			if (t.starred()) l.add(t);
			else later.add(t);
		}
		if (guesses && !w.isEmpty() && usable(learnedWords)) for (final String s : learned().suggest(Learned.last(w), most))
			if (!words.lacksAccents(s) && !offered(l, s)) l.add(
				new Word(s) {
					public void run() {
						take(Learned.last(w).length(), s);
					}
				}
			);
		if (guesses && w.isEmpty() && !before().isEmpty() && usable(learnedWords)) for (final String s : learned().next(
			before(),
			most
		))
			l.add(
				new Word(s) {
					public void run() {
						take(0, s);
					}
				}
			);
		int first = l.size();
		boolean fills = Store.prefs(this).getBoolean(KeyboardView.FILLS, Shared.Defaults.TIPS_FILL);
		String b = before();
		boolean next = !b.isEmpty() && Store.prefs(this).getBoolean(Learned.NEXT, Shared.Defaults.LEARN_NEXT);
		if (guesses && (!w.isEmpty() || next)) {
			final int typed = words.word(b).length();
			int left = fills ? Math.max(most, view.holds() - l.size()) : most;
			for (final String s : words.suggest(b, fills ? Math.max(most, view.holds()) : most + SPARE))
				if (allowed(s) && !offered(l, s) && left-- > 0) l.add(
					new Word(s) {
						public void run() {
							take(typed, s);
						}
					}
				);
		}
		if (guesses && !w.isEmpty()) names(l, first);
		int behind = Math.min(l.size(), first + AHEAD);
		for (Tip t : later) if (!offered(l, t.label)) l.add(behind++, t);
		String named = Learned.last(b.trim());
		boolean pictured =
			guesses &&
			(!w.isEmpty() || next) &&
			named.length() >= Emoji.SHORTEST &&
			Store.prefs(this).getBoolean(EMOJI_TIPS, Shared.Defaults.EMOJI_TIPS);
		if (pictured && emojis == null) readEmojis();
		else if (pictured) {
			final boolean apart = !w.isEmpty();
			// One is enough, and a hotstring may offer it already.
			boolean drawn = false;
			for (Tip t : l) drawn |= EmojiStyle.is(t.label);
			for (final Emoji e : emojis.named(named, emojiUses, drawn ? 0 : 1)) {
				Tip t = new Tip("", e.text, null) {
					public void run() {
						last = null;
						// Its space is lent as after a word: a sign or another emoji needs none.
						apart(0, (apart ? " " : "") + e.text, spaceAfterTip());
						done();
					}
				};
				t.behind = true;
				l.add(t);
			}
		}
		// The word that Space will write comes first.
		List<Tip> fixed = new ArrayList<Tip>();
		corrections(fixed, spaced);
		if (led > start && !fixed.isEmpty() && fixed.get(0).label.equals(l.get(start).label)) fixed.remove(0);
		for (Tip x : fixed) for (int i = l.size() - 1; i >= led; i--) if (l.get(i).label.equals(x.label)) l.remove(i);
		l.addAll(!fixed.isEmpty() && fixed.get(0).sure ? led : Math.min(l.size(), first), fixed);
	}

	/** The words of the keys of several letters, once one is at the cursor: the one Space leaves there comes first. */
	private boolean guessed(List<Tip> l) {
		List<String> all = guess.words();
		if (all.isEmpty()) return false;
		final int typed = guess.length();
		for (final String s : all) {
			Tip t = new Word(s) {
				public void run() {
					take(typed, s);
				}
			};
			t.sure = l.isEmpty();
			l.add(t);
		}
		return true;
	}

	/** Whether this is a name and no word of a language: « Pierre » is both, and stays an ordinary word. */
	private boolean name(String word) {
		return names().has(word) && !words.knows(word);
	}

	/** The names that begin like the word: first after a capital of the user's own, else behind the likeliest words. */
	private void names(List<Tip> l, int first) {
		if (names().isEmpty()) return;
		final String w = Learned.last(current());
		if (w.isEmpty()) return;
		String b = before();
		boolean capital = Character.isUpperCase(w.charAt(0)) && !words.starts(b);
		int at = capital ? first : Math.min(l.size(), first + AHEAD),
			left = MOST_NAMES;
		for (final String s : names().suggest(w)) {
			if (left == 0) return;
			if (offered(l, s) || words.knows(s) || !allowed(s)) continue;
			left--;
			l.add(
				at++,
				new Word(s) {
					public void run() {
						take(w.length(), s);
					}
				}
			);
		}
	}

	private static final int MOST_NAMES = Shared.Tuning.TYPIST_MOST_NAMES;

	/** The result of the sum that « = » has just ended. */
	private void sum(List<Tip> l) {
		String b = before();
		// Nearly every text stops here. One that fills what was read may have begun before it.
		if (
			b.indexOf('=') < 0 || b.length() >= BEFORE - 1 || !Store.prefs(this).getBoolean(Sum.ON, Shared.Defaults.SUMS)
		) return;
		final String r = Sum.of(b);
		if (r != null) l.add(
			new Tip("", r, null) {
				public void run() {
					last = null;
					put(0, r);
					done();
				}
			}
		);
	}

	/** For digits: the code just copied, taken out of its message, and the way back to the digits. */
	private void numbers(List<Tip> l) {
		if (view.padWaits()) l.add(
			new Tip("", "Pavé numérique", null) {
				public void run() {
					view.padOrLetters();
					tips();
				}
			}
		);
		if (!locked) ClipTips.digits(
			l,
			Store.prefs(this),
			clips,
			secret,
			Pad.of(getCurrentInputEditorInfo().inputType),
			this
		);
	}

	/** The cursor put back inside a word, or on one that Space corrected: offers what the word could be instead. */
	private boolean touched(List<Tip> l, int most) {
		if (!knownWords || !prose) return false;
		String a = following(),
			b = before();
		int n = 0;
		while (n < a.length() && Character.isLetter(a.charAt(n))) n++;
		final int right = n;
		final String head = words.word(b),
			whole = head + a.substring(0, n);
		if (marked || head.isEmpty()) return false;
		final String typed = mended.get(whole);
		if (n == 0 && (typed == null || a.isEmpty())) return false;
		if (typed != null) l.add(
			new AsTyped(typed) {
				public void run() {
					refuse(typed);
					instead(head.length(), right, typed);
				}
			}
		);
		for (final String x : words.alternatives(b + a.substring(0, n), 2 * most))
			if (!x.equals(typed) && allowed(x)) l.add(
				new Word(x) {
					public void run() {
						instead(head.length(), right, x);
					}
				}
			);
		return true;
	}

	/** Writes a word in the place of the one around the cursor. */
	private void instead(int left, int right, String text) {
		last = null;
		InputConnection c = getCurrentInputConnection();
		remember(kind(left, text));
		c.beginBatchEdit();
		c.deleteSurroundingText(left, right);
		c.commitText(text, 1);
		made += text.codePointCount(0, text.length());
		gone += left + right;
		c.endBatchEdit();
		done();
	}

	/** A word the bar offers: a long press asks whether to learn it, or to forget it for good. */
	private abstract class Word extends Tip {

		Word(final String s) {
			super("", s, null);
			held = new Runnable() {
				public void run() {
					held(s, true);
				}
			};
		}
	}

	/** The word just typed, between quotes beside its correction: a long press learns it, unless it is known. */
	private abstract class AsTyped extends Tip {

		AsTyped(final String s) {
			super("", "« " + s + " »", null);
			if (learnable(s)) held = new Runnable() {
				public void run() {
					held(s, false);
				}
			};
		}
	}

	/** Whether a long press may learn a word: neither a language, the user nor the contacts have it, and the field agrees. */
	private boolean learnable(String s) {
		return (
			studies() &&
			usable(learnedWords) &&
			learned().takes(s) &&
			Learned.refusal(s) == null &&
			!learned().owns(s) &&
			!names().has(s) &&
			!words.knows(s)
		);
	}

	/** What a long press on a word offers, in the place of the words. */
	private void held(final String s, boolean offered) {
		List<Tip> l = new ArrayList<Tip>();
		if (learnable(s)) l.add(
			new Tip("", "Apprendre « " + s + " »", null) {
				public void run() {
					learned().add(s, Learned.ADDED);
					learned().save();
					words.keep(s);
					tips();
				}
			}
		);
		if (offered) l.add(
			new Tip("", "Oublier « " + s + " »", null) {
				public void run() {
					learned().ban(s);
					words.forget(s);
					tips();
				}
			}
		);
		l.add(
			new Tip("", "Garder", null) {
				public void run() {
					tips();
				}
			}
		);
		view.tips = l;
		view.invalidate();
	}

	/** What a finished word should have been, unless the user sent that word away; or null. */
	private String mended(String before, String next) {
		String s = words.correct(before, next);
		return s == null || !learned().offers(s) ? null : s;
	}

	/** Asked for besides, since a word sent away is offered no more. */
	private static final int SPARE = Shared.Tuning.TYPIST_SPARE;
	/** The words that stay before the emojis and the unfinished hotstrings. */
	private static final int AHEAD = Shared.Tuning.TYPIST_AHEAD;
	static final String EMOJI_TIPS = "emojiTips";
	/** The emojis by their names, once they are read; and those used the most. */
	private volatile Emoji.Catalog emojis;
	private EmojiUses emojiUses;

	/** Whether a thread reads them now. */
	private boolean emojisCome;

	/**
	 * Reads them, once a word that may name one is typed: they are the longest to read of all, and used to be at each
	 * start, beside the keyboard that opened and for who never types an emoji.
	 */
	private void readEmojis() {
		if (emojisCome) return;
		emojisCome = true;
		new Thread("emojis") {
			@Override
			public void run() {
				Opening.begins(Opening.EMOJIS);
				emojis = Emoji.searchable(Clavier.this);
				Opening.ends(Opening.EMOJIS);
				hand.post(
					new Runnable() {
						public void run() {
							emojisCome = false;
							// The bar was made without them: it answers the same text again.
							if (view == null || seen == null) return;
							seen = null;
							again.run();
						}
					}
				);
			}
		}.start();
	}

	private static boolean offered(List<Tip> l, String s) {
		for (Tip t : l) if (t.label.equalsIgnoreCase(s)) return true;
		return false;
	}

	// ----- Correction -----

	/** Whether Space and punctuation correct, or the bar only offers, or neither. */
	static final String CORRECT = "correct";
	static final String[] CORRECTS = Shared.Choices.CORRECT_ID,
		CORRECT_NAMES = Shared.Choices.CORRECT_NAME;
	/** What ends a word to correct; an apostrophe joins it to the next one, and an at sign makes an address. */
	private static final String ENDS = " .,;:!?…)»\u00a0\u202f",
		/** Those that end its sentence, and those that only cut it: both tell what the word was. */
		CLOSES = ".;:!?…",
		/** Enter where it goes to the next line; elsewhere it sends, and what is sent stays as it is. */
		LINE = "\n",
		CUTS = ",)»",
		/** A space comes before some of them in French. */
		SPACES = " \u00a0\u202f";
	/** The words given back by Backspace in this field: never corrected twice. */
	private final java.util.Set<String> refused = new java.util.HashSet<String>();
	private Hotstrings.Edit corrected;
	/** What Space corrected in this field, with what was typed. */
	private final java.util.Map<String, String> mended = new java.util.HashMap<String, String>();
	private boolean knownWords;

	/** When the last letters were typed, to tell who spells a word from who writes one. */
	private final long[] pace = new long[Shared.Typing.SPELLED_MOST];
	private int paced;

	/** The last text a letter was erased from, and how many times: typed back twice, it is meant. */
	private String erasedFrom = "";
	private int erasures;
	private static final int INSISTS = Shared.Tuning.TYPIST_INSISTS;

	private void insist(String text) {
		erasures = text.equals(erasedFrom) ? erasures + 1 : 1;
		erasedFrom = text;
	}

	/** Whether the word that ends this text holds a letter the user erased and typed again, the same each time. */
	private boolean insisted(String before, String w) {
		return erasures >= INSISTS && erasedFrom.length() > before.length() - w.length() && before.startsWith(erasedFrom);
	}

	/** The end of the text that may be corrected, or an empty word. */
	private String doubtful(String before) {
		String w = words.word(before);
		if (!knownWords || !prose || w.isEmpty() || refused.contains(w) || name(w) || insisted(before, w)) return "";
		if (
			Extras.spelled(pace, paced, w.length()) && Store.prefs(this).getBoolean(Extras.SLOW, Shared.Defaults.TRUST_SLOW)
		) return "";
		// Typed often, a word no language has is the user's own; one they have may still be wrong here, « j’ai manger ».
		if (learned().owns(w) && !words.lists(w) && !words.lacksAccents(w)) return "";
		int at = before.length() - w.length();
		// Part of a code, of an address or of a path: not a word.
		if (
			at > 0 &&
			!Character.isWhitespace(before.charAt(at - 1)) &&
			"'’-(«“\"\u00a0\u202f".indexOf(before.charAt(at - 1)) < 0
		) return "";
		return w;
	}

	/** How a mistake is corrected in this application. */
	private String corrects() {
		// Only offered: a tap in the bar is asked for.
		if (quiet() && !correcting().equals(CORRECTS[2])) return CORRECTS[1];
		return correcting();
	}

	private String correcting() {
		SharedPreferences p = Store.prefs(this);
		String how = PerApp.get(p, app, PerApp.CORRECT, p.getString(CORRECT, Shared.Defaults.CORRECT));
		return how.equals(CORRECTS[0]) && !words.fixes(before()) ? CORRECTS[1] : how;
	}

	/** A word of the end of the text: what stands there, what the keys typed, and what it becomes. */
	private static final class Part {

		/** What leads to it without a space: « j’ », or nothing. */
		final String lead;
		final String stood, typed, good;

		Part(String lead, String stood, String typed, String good) {
			this.lead = lead;
			this.stood = stood;
			this.typed = typed;
			this.good = good;
		}

		boolean changes() {
			return !good.equals(stood);
		}
	}

	/** The last words of the text, in their order, once Space has corrected them. */
	private static final class Mend {

		final java.util.LinkedList<Part> parts = new java.util.LinkedList<Part>();
		/** How many of the words that had ended are among them. */
		int again;

		private String text(boolean after) {
			StringBuilder b = new StringBuilder();
			for (Part p : parts)
				b.append(b.length() == 0 ? "" : " ")
					.append(p.lead)
					.append(after ? p.good : p.stood);
			return b.toString();
		}

		String from() {
			return text(false);
		}

		String to() {
			return text(true);
		}
	}

	/** The words just ended by the keys, the last one first: the next ones may still tell more about them. */
	private final java.util.LinkedList<Part> ended = new java.util.LinkedList<Part>();
	/** How many words are judged again: each time one changes, it tells more about the one before. */
	private static final int AGAIN = Shared.Tuning.TYPIST_AGAIN;

	/** What stands before the last word since the last space, that word left out: « j’ », « ( » or nothing. */
	private static String lead(String text, String word) {
		int end = text.length() - word.length(),
			from = end;
		while (from > 0 && !Character.isWhitespace(text.charAt(from - 1))) from--;
		return text.substring(from, end);
	}

	/** The word that a hotstring writes instead of the one that ends the text, when it does nothing else; or null. */
	private String spelling(String before, String ch, Hotstrings.Edit e) {
		if (e == null || !e.insert.endsWith(ch) || !e.trigger.equals(words.word(before))) return null;
		String s = e.insert.substring(0, e.insert.length() - ch.length());
		return s.isEmpty() || !lettered(s) ? null : s;
	}

	/** What a sign tells of the word it ends. */
	private static String told(String sign) {
		return CLOSES.contains(sign) || sign.equals(LINE)
			? Predictor.END
			: CUTS.contains(sign)
				? Predictor.CUT
				: Predictor.OPEN;
	}

	/** What the end of this text becomes, or null when nothing changes. */
	private Mend mend(String before, String next) {
		if (!corrects().equals(CORRECTS[0])) return null;
		String w = doubtful(before),
			stood = words.word(before);
		Mend m = new Mend();
		Part cut = unbroken(before, next);
		if (cut != null) {
			m.parts.add(cut);
			// The words before it stand on the line that ended.
			m.again = ended.size();
			return m;
		}
		Part missed = missed(before, 0, next);
		if (missed != null) {
			m.parts.add(missed);
			return again(m, before, next);
		}
		if (stood.isEmpty()) return null;
		Part whole = w.isEmpty() ? null : joined(before, w, next);
		if (whole != null) {
			m.parts.add(whole);
			m.again = 1;
			return again(m, before, next);
		}
		String good = w.isEmpty() ? null : mended(before, next),
			spelled = w.isEmpty() ? null : spelling(before, " ", hot().match(before, " ")),
			typed = stood;
		if (spelled != null) {
			// A list of mistakes is surer than a guess, but the words around tell the accents better than a list does.
			boolean accents = Words.fold(spelled).equals(Words.fold(stood));
			if (good == null || !accents) good = spelled;
			if (!accents) typed = spelled;
		}
		m.parts.add(new Part(lead(before, stood), stood, typed, good == null ? stood : good));
		onward(again(m, before, next), before, next);
		return m.parts.size() > 1 || good != null ? m : null;
	}

	/**
	 * What stands since the last space, when a finger missed one of its letters for the sign or the digit beside it: « ;e
	 * suis » is « Je suis »; or null.
	 *
	 * @param at How many words that had ended stand after that sign.
	 */
	private Part missed(String before, int at, String next) {
		int from = before.length();
		while (from > 0 && !Character.isWhitespace(before.charAt(from - 1))) from--;
		if (!knownWords || !prose || siteField || from == before.length()) return null;
		String stood = before.substring(from),
			// French has a space before some signs, which nobody pressed.
			typed = SPACES.indexOf(stood.charAt(0)) < 0 ? stood : stood.substring(1);
		Part x = ended.size() > at ? ended.get(at) : null;
		// The sign ended a word, corrected at once: what the keys had written tells more.
		if (
			x != null &&
			typed.length() > x.good.length() &&
			typed.startsWith(x.good) &&
			!lettered(typed.substring(0, x.good.length() + 1))
		) typed = x.typed + typed.substring(x.good.length());
		// ★ wrote the letter before it once more, unless a word is written so: « bonnour » is « bon★our ».
		if (at == 0 && !words.lists(typed) && !words.lacksAccents(typed)) typed = words.starred(typed);
		String good = refused.contains(typed) ? null : words.unsigned(before.substring(0, from), typed, next);
		return good == null || !learned().offers(good) ? null : new Part("", stood, typed, good);
	}

	/** Whether a text is made of what a word may hold. */
	private static boolean lettered(String s) {
		for (int i = 0; i < s.length(); i++) if (
			!Character.isLetter(s.charAt(i)) && "'’-".indexOf(s.charAt(i)) < 0
		) return false;
		return true;
	}

	/** How many of the words expected after another one are likely there. */
	private static final int LIKELY = Shared.Tuning.TYPIST_LIKELY;

	/** The last two words as the one that a space cut, « bon jour », when nothing else parts them; or null. */
	private Part joined(String before, String w, String next) {
		if (ended.isEmpty() || !lead(before, w).isEmpty()) return null;
		Part x = ended.getFirst();
		String left = parted(before, w);
		if (left == null || !words.word(left).equals(x.good) || doubtful(left).isEmpty()) return null;
		String start = left.substring(0, left.length() - x.good.length());
		// « un pru de » was « un peu de », not « un prude »: the word corrected first already expects this one.
		if (
			!x.good.equals(x.typed) && words.expected(start + x.good + " ", LIKELY).containsKey(Hotstrings.lower(w))
		) return null;
		String typed = x.typed + " " + w,
			good = refused.contains(typed) || learned().parts(typed) ? null : words.joined(start + typed, x.typed, next);
		return good == null || !learned().offers(good) ? null : new Part(lead(left, x.good), x.good + " " + w, typed, good);
	}

	/** The text before its last words and the one space that parts them from the others; null when it is not one. */
	private static String parted(String text, String last) {
		int at = text.length() - last.length() - 1;
		return at < 1 || text.charAt(at) != ' ' ? null : text.substring(0, at);
	}

	/**
	 * Judges the words that had ended, now that more is known of what follows them: `next` when `m` holds no word yet. One
	 * left as it was is judged once more after a second word, and those before it no further.
	 */
	private Mend again(Mend m, String before, String next) {
		String left = before,
			beyond = null;
		Part after = m.parts.isEmpty() ? null : m.parts.getFirst(),
			kept = null;
		for (int i = m.again; i < ended.size(); i++) {
			Part x = ended.get(i);
			if (after != null) left = parted(left, after.lead + after.stood);
			if (left == null || !words.word(left).equals(x.good)) break;
			String first = after == null ? next : after.lead.isEmpty() ? after.good : after.lead;
			Part better = missed(left, i + 1, first);
			if (better == null) {
				if (doubtful(left).isEmpty() || refused.contains(x.typed)) break;
				String good = words.correctBefore(left, x.typed, first, x.good.equals(x.typed) ? beyond : null);
				if (good != null && !good.equals(x.good) && learned().offers(good)) better = new Part(
					lead(left, x.good),
					x.good,
					x.typed,
					good
				);
			}
			if (better == null) {
				if (kept != null || after == null || !x.good.equals(x.typed)) break;
				kept = after = new Part(lead(left, x.good), x.good, x.typed, x.good);
			} else {
				if (kept != null) m.parts.addFirst(kept);
				kept = null;
				m.parts.addFirst((after = better));
				m.again = i + 1;
			}
			beyond = first;
		}
		return m;
	}

	/**
	 * Judges the last word once more when one before it changed, which tells more of it: « les voitures son rouge. » is
	 * « les voitures sont rouges. ».
	 */
	private void onward(Mend m, String before, String next) {
		Part last = m.parts.getLast();
		String from = m.from(),
			to = m.to();
		boolean told = false;
		for (Part p : m.parts) told |= p != last && p.changes();
		if (!told || last.changes()) return;
		String text = before.substring(0, before.length() - from.length()) + to,
			good = doubtful(text).isEmpty() ? null : mended(text, next);
		if (good == null) return;
		m.parts.removeLast();
		m.parts.add(new Part(last.lead, last.stood, last.typed, good));
	}

	/** A sign after a space, « j’ai manger ! »: the word before was judged without knowing that its sentence ended. */
	private Mend late(String before, String next) {
		if (next == null || !corrects().equals(CORRECTS[0])) return null;
		Mend m = again(new Mend(), before, next);
		return m.parts.isEmpty() ? null : m;
	}

	private boolean correct(String before, String ch) {
		String gap = ch.length() > 1 && SPACES.indexOf(ch.charAt(0)) >= 0 ? ch.substring(0, 1) : "",
			sign = ch.substring(gap.length());
		if (!ENDS.contains(sign) && !sign.equals(LINE)) return false;
		int n = before.length();
		boolean spaced = gap.isEmpty() && n > 1 && SPACES.indexOf(before.charAt(n - 1)) >= 0;
		if (spaced) gap = before.substring(n - 1);
		// In the bar of a browser, a dot or a slash goes on with an address.
		Mend m =
			siteField && !ch.equals(" ")
				? null
				: spaced
					? late(before.substring(0, n - 1), told(sign))
					: mend(before, told(sign));
		if (m == null) {
			String w = words.word(before);
			if (!w.isEmpty()) end(new Part("", w, w, w));
			return false;
		}
		write(m, spaced ? before.substring(0, n - 1) : before, gap + sign, spaced ? 1 : 0);
		return true;
	}

	/** Whether Enter corrects the last word, before a line or a message goes. */
	static final String CORRECT_SENT = "correctSend";

	/** Corrects the last word as the end of its sentence, before Enter; whether it changed, and then the line is written. */
	private boolean sent(String before, String line) {
		String gap = gap(before),
			text = before.substring(0, before.length() - gap.length());
		Mend m = ending(text, gap);
		if (m == null) return false;
		write(m, text, gap + line, gap.length());
		return true;
	}

	/** The spaces at the end of a text. */
	private static String gap(String before) {
		int n = before.length();
		while (n > 0 && SPACES.indexOf(before.charAt(n - 1)) >= 0) n--;
		return before.substring(n);
	}

	/** What the last words of a message become when it goes, or null when nothing changes. */
	private Mend ending(String text, String gap) {
		if (siteField || !prose || !Store.prefs(this).getBoolean(CORRECT_SENT, Shared.Defaults.CORRECT_SEND)) return null;
		return gap.isEmpty() ? mend(text, Predictor.END) : late(text, Predictor.END);
	}

	/** The correction lent to a field that the application may be sending, or null. */
	private Leaving leaving;
	/** What this correction teaches once the message is gone. */
	private Runnable onceGone;
	private final Runnable settling = new Runnable() {
		public void run() {
			settle();
		}
	};

	/** A finger touches the application, perhaps its « Send » button: only a field of several lines has one of its own. */
	private void touched() {
		if (leaving != null || view == null || !isInputViewShown() || typing != null) return;
		EditorInfo a = getCurrentInputEditorInfo();
		if (a == null || (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) == 0) return;
		if (secret || numbers || chosen || mailField || hearing || guessing() || current().indexOf('@') >= 0) return;
		final String before = before(),
			gap = gap(before),
			text = before.substring(0, before.length() - gap.length());
		final Mend m = ending(text, gap);
		if (m == null) return;
		leaving = Leaving.lend(field(), m.from() + gap, m.to() + gap);
		if (leaving == null) return;
		onceGone = new Runnable() {
			public void run() {
				taught(m, text);
			}
		};
		hand.postDelayed(settling, Leaving.MS);
	}

	/** The message is gone with its correction, or was not sent and takes back what was typed. */
	private void settle() {
		if (leaving == null) return;
		Leaving lent = leaving;
		leaving = null;
		hand.removeCallbacks(settling);
		InputConnection c = field();
		if (Leaving.isSent(c)) {
			ended.clear();
			last = null;
			onceGone.run();
		} else lent.takeBack(c);
		onceGone = null;
		turned.run();
	}

	/** Writes what the end of a text becomes, then what followed it, of which so many characters stood there already. */
	private void write(Mend m, String text, String tail, int stood) {
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = m.to() + tail;
		e.restore = m.from() + tail;
		android.text.SpannableString marked = new android.text.SpannableString(e.insert);
		int at = 0;
		for (Part p : m.parts) {
			at += p.lead.length();
			if (p.changes()) mark(marked, at, p.good, p.typed);
			at += p.good.length() + 1;
		}
		java.util.List<Part> older = new ArrayList<Part>(ended.subList(m.again, ended.size()));
		put(m.from().length() + stood, marked);
		for (int i = older.size() - 1; i >= 0; i--) end(older.get(i));
		// Joined, its halves are no words any more, nor is what holds a sign: nothing judges them again.
		for (Part p : m.parts) end(lettered(p.typed) && lettered(p.good) ? p : new Part(p.lead, p.good, p.good, p.good));
		taught(m, text);
		this.last = corrected = e;
		undoing = m;
		lastAt = SystemClock.uptimeMillis();
	}

	/** What a correction at the end of a text teaches: where the finger falls, and the word itself. */
	private void taught(Mend m, String text) {
		Part end = m.parts.getLast();
		if (end.changes()) view.aims.mended(end.typed, end.good, view.placed(), layout);
		// A word that Enter had cut began on the line before.
		String start = m.from().indexOf('\n') < 0 ? text.substring(0, text.length() - m.from().length()) : broken.line;
		if (studies()) learn(start + m.to());
	}

	private void end(Part p) {
		ended.addFirst(p);
		if (ended.size() > AGAIN) ended.removeLast();
	}

	/** The application underlines a corrected word for a while, when its field can. */
	private void mark(android.text.SpannableString text, int at, String good, String typed) {
		text.setSpan(
			new android.text.style.SuggestionSpan(
				this,
				new String[] { typed },
				android.text.style.SuggestionSpan.FLAG_AUTO_CORRECTION
			),
			at,
			at + good.length(),
			android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
		);
		mended.put(good, typed);
	}

	/** The correction that Backspace takes back. */
	private Mend undoing;

	/** Takes note of what the user gives back. A word changed by the next one stays right elsewhere: this field alone knows. */
	private void refuse(Mend m) {
		for (Part p : m.parts)
			if (p.changes()) {
				if (p.typed.indexOf(' ') >= 0) refuse(p.typed);
				else if (p == m.parts.getLast() && lettered(p.typed)) refuse(p.stood);
				else refused.add(p.typed);
			}
	}

	/** Remembers the word that ends a text. */
	private void learn(String before) {
		String w = Learned.last(before);
		// A name stays where it was read: it is not written with the learned words, alone or before another one.
		if (name(w)) return;
		String start = before.substring(0, before.length() - w.length());
		learned().typed(start.endsWith(" ") && name(Learned.last(start.trim())) ? ", " + w : before);
		if (learned().takes(w) && (words.starts(start) || w.equals(Hotstrings.lower(w)))) words.learn(start, w);
	}

	/** Keeps a word as it was typed, and lets it be learned. */
	private void refuse(String w) {
		refused.add(w);
		if (!studies() || !lettered(w.replace(" ", ""))) return;
		if (w.indexOf(' ') >= 0) {
			learned().part(w);
			return;
		}
		learned().keep(w);
		words.keep(w);
	}

	/** The letters from which a word being typed is worth judging: a shorter one waits for its end. */
	private static final int SHORTEST = Shared.Tuning.TYPIST_SHORTEST;

	/** Offers what the word will become, and what keeps it as typed; or only what it could be, also when Space is taken. */
	private void corrections(List<Tip> l, boolean spaced) {
		String how = corrects(),
			b = before();
		if (how.equals(CORRECTS[2]) || !usable(learnedWords)) return;
		// The words before wait for Space: judging them again at each letter costs a third of a key.
		final String w = doubtful(b),
			good = w.length() < SHORTEST ? null : mended(b, Predictor.OPEN);
		if (good == null) return;
		Tip t = new Tip("", good, null) {
			public void run() {
				take(w.length(), good);
			}
		};
		t.sure = how.equals(CORRECTS[0]) && !spaced;
		l.add(t);
		if (t.sure) l.add(
			new AsTyped(w) {
				public void run() {
					refuse(w);
					take(0, "");
				}
			}
		);
	}

	/** The key the user chose to end a word, « ★ » or a space; null when only a tap does. */
	private String taker() {
		String how = Store.prefs(this).getString(Learned.TAKE, Shared.Defaults.LEARN_TAKE);
		return how.equals("star") ? Hotstrings.MAGIC : how.equals("space") ? " " : null;
	}

	/** The learned word that this key writes in the place of the one being typed, or null. */
	private String taken(String before, String ch) {
		if (!ch.equals(taker()) || (quiet() && !ch.equals(Hotstrings.MAGIC))) return null;
		String w = Learned.last(before);
		List<String> l = learned().suggest(w, 1);
		return l.isEmpty() || (ch.equals(" ") && known(w)) ? null : l.get(0);
	}

	/** The same as an offer, for the bar to show what the key will do; a hotstring of that key comes before it. */
	private void taken(List<Tip> l) {
		String key = taker(),
			b = before();
		final String w = Learned.last(b),
			s = key == null || w.isEmpty() || !usable(learnedWords) || fired(b, key, false) != null ? null : taken(b, key);
		if (s == null) return;
		Tip t = new Word(s) {
			public void run() {
				take(w.length(), s);
			}
		};
		t.taker = key;
		t.stands = Tip.stands(s, w);
		l.add(t);
	}

	/** Ends the word with the first learned suggestion, when the user chose this key for it. */
	private boolean accept(String before, String ch) {
		String good = taken(before, ch);
		if (good == null) return false;
		String w = Learned.last(before);
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = good + (ch.equals(" ") ? ch : "");
		e.restore = w + (ch.equals(" ") ? ch : "");
		if (ch.equals(" ")) put(w.length(), e.insert);
		else apart(w.length(), e.insert, spaceAfterTip());
		last = e;
		lastAt = SystemClock.uptimeMillis();
		return true;
	}

	/** Whether this is already a whole word, that Space must leave alone. */
	private boolean known(String w) {
		return words.knows(w);
	}

	private void take(int remove, String text) {
		last = null;
		String b = before();
		if (studies() && b.length() >= remove) learn(b.substring(0, b.length() - remove) + text);
		words.lift();
		apart(remove, text, spaceAfterTip());
		done();
	}

	@Override
	public Predictor words() {
		return words;
	}

	/** The emojis are drawn another way: the keys, the bar and the page of emojis follow. */
	private void restyled() {
		if (view == null) return;
		EmojiStyle.open(this);
		view.invalidate();
		if (list instanceof Emojis) ((Emojis) list).restyled();
	}

	/** Reads the dictionaries again, for the languages the user chose, whose files may have to come first. */
	private void reread() {
		Languages.sync(this);
		read();
	}

	private void read() {
		words.load(
			learnedWords,
			new Runnable() {
				public void run() {
					if (view == null) return;
					words.keys(view.neighbours());
					tips();
					view.invalidate();
				}
			}
		);
	}

	// ----- Screenshots, copied texts and voice -----

	@Override
	public void captured() {
		if (view != null) {
			tips();
			view.invalidate();
		}
	}

	@Override
	public void instead(int letters, String text) {
		last = null;
		swap(letters, text);
		done();
	}

	/** Whether the application takes an image straight into its field. */
	public boolean takes(String mime) {
		EditorInfo a = getCurrentInputEditorInfo();
		if (a == null || a.contentMimeTypes == null) return false;
		for (String m : a.contentMimeTypes) if (android.content.ClipDescription.compareMimeTypes(mime, m)) return true;
		return false;
	}

	/** Counts the fields entered: what takes a while must not end in another one. */
	private int visit;

	/** Gives the screenshot offered, once it is copied by the thread of the photos. */
	private void capture(final boolean direct) {
		final int here = visit;
		captures.take(
			clips,
			new Captures.Given() {
				public void got(java.io.File f, String mime) {
					if (here == visit) give(f, mime, direct, "Capture d’écran", Shared.Texts.KEYBOARD_COPY_READY);
				}

				public void lost() {
					if (here == visit) said("Capture illisible");
				}
			}
		);
		done();
	}

	/** Gives a picture in its own form, or in one the field takes. */
	private void fit(java.io.File f, String mime, final String name, final String copied) {
		final List<Fit.Ready> one = java.util.Collections.singletonList(new Fit.Ready(f, mime));
		final int here = visit;
		Fit.ready(
			this,
			this,
			one,
			new Runnable() {
				public void run() {
					Fit.Ready r = one.get(0);
					if (here == visit) give(r.file, r.mime, r.taken, name, copied);
				}
			}
		);
	}

	/**
	 * Gives the copies chosen together, in their order: the texts that follow each other as one, and each picture in the
	 * field. The clipboard gets, together, the pictures the field did not take.
	 */
	@Override
	public void give(final List<Clips.Clip> all, final String join) {
		closeList();
		last = null;
		final List<Fit.Ready> pictures = new ArrayList<Fit.Ready>();
		for (Clips.Clip k : all) if (!k.picture.isEmpty()) pictures.add(new Fit.Ready(clips.picture(k), k.mime));
		final int here = visit;
		Fit.ready(
			this,
			this,
			pictures,
			new Runnable() {
				public void run() {
					if (here == visit) give(all, join, pictures);
				}
			}
		);
	}

	private void give(List<Clips.Clip> all, String join, List<Fit.Ready> pictures) {
		List<Fit.Ready> left = new ArrayList<Fit.Ready>();
		java.util.Iterator<Fit.Ready> next = pictures.iterator();
		StringBuilder text = null;
		for (Clips.Clip k : all) {
			if (k.picture.isEmpty()) {
				text = text == null ? new StringBuilder() : text.append(join);
				text.append(ClipLinks.given(Store.prefs(this), k.text));
				continue;
			}
			if (text != null) put(0, text.toString());
			text = null;
			Fit.Ready r = next.next();
			if (!r.taken || !commit(r.file, r.mime, "Image")) left.add(r);
		}
		if (text != null) put(0, text.toString());
		done();
		int n = left.size();
		if (n > 0) copy(left, "Image", (n > 1 ? n + " images copiées" : "Image copiée") + " : à coller dans le champ");
	}

	/** Puts a screenshot in the field when the application takes it there, else in the clipboard. */
	private void give(java.io.File f, String mime, boolean direct, String name, String copied) {
		if (direct && commit(f, mime, name)) done();
		else copy(java.util.Collections.singletonList(new Fit.Ready(f, mime)), name, copied);
	}

	/** Puts a picture in the field; tells whether the application took it. */
	private boolean commit(java.io.File f, String mime, String name) {
		InputConnection c = getCurrentInputConnection();
		return (
			c != null &&
			c.commitContent(
				new android.view.inputmethod.InputContentInfo(
					Partage.uri(this, f),
					described(name, Sealed.is(f), new String[] { mime })
				),
				InputConnection.INPUT_CONTENT_GRANT_READ_URI_PERMISSION,
				null
			)
		);
	}

	/** Puts pictures in the clipboard as one copy, and says so. */
	private void copy(List<Fit.Ready> all, String name, String copied) {
		java.util.Set<String> types = new java.util.LinkedHashSet<String>();
		boolean sensitive = false;
		for (Fit.Ready r : all) {
			types.add(r.mime);
			sensitive |= Sealed.is(r.file);
		}
		android.content.ClipData d = null;
		for (Fit.Ready r : all) {
			android.content.ClipData.Item i = new android.content.ClipData.Item(Partage.uri(this, r.file));
			if (d != null) d.addItem(i);
			else d = new android.content.ClipData(described(name, sensitive, types.toArray(new String[0])), i);
		}
		((android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(d);
		said(copied);
	}

	private static android.content.ClipDescription described(String name, boolean sensitive, String[] types) {
		android.content.ClipDescription d = new android.content.ClipDescription(name, types);
		if (sensitive) {
			// Android then hides it where it shows what was copied.
			android.os.PersistableBundle x = new android.os.PersistableBundle();
			x.putBoolean(Clips.SENSITIVE, true);
			d.setExtras(x);
		}
		return d;
	}

	@Override
	public void picture(Clips.Clip k) {
		closeList();
		last = null;
		boolean image = ClipPictures.is(k);
		fit(
			clips.picture(k),
			k.mime,
			image ? "Image" : "Capture d’écran",
			image ? Shared.Texts.KEYBOARD_IMAGE_READY : Shared.Texts.KEYBOARD_COPY_READY
		);
	}

	@Override
	public void share(Clips.Clip k) {
		Intent i = new Intent(Intent.ACTION_SEND);
		if (k.picture.isEmpty()) i.setType("text/plain").putExtra(Intent.EXTRA_TEXT, k.text);
		else {
			android.net.Uri u = Partage.uri(this, clips.picture(k));
			i.setType(k.mime).putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
			// The right to read goes with the clip data through the page that chooses the application.
			i.setClipData(android.content.ClipData.newRawUri("", u));
		}
		requestHideSelf(0);
		startActivity(Intent.createChooser(i, "Partager").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
	}

	/** The package of the application whose field is in use. */
	private String app = "";

	@Override
	public String app() {
		return app;
	}

	@Override
	public boolean secret() {
		return secret || !learns;
	}

	@Override
	public boolean password() {
		return password;
	}

	@Override
	public boolean locked() {
		return locked;
	}

	@Override
	public void onFinishInput() {
		super.onFinishInput();
		// With a physical keyboard alone, the view that saves them never opens.
		if (learnedWords.isDone()) learned().save();
		stats.save();
		counted = gauged = false;
		listens();
		// What is copied from now on comes from no field.
		app = "";
		typed.enter("", false);
		visit++;
		secret = password = false;
		learns = true;
	}

	@Override
	public void clips() {
		if (locked) {
			said("Les textes copiés se voient une fois le téléphone déverrouillé");
			return;
		}
		view.stop();
		closeList();
		raise();
		clips.tidy();
		Opens.used(Store.prefs(this), Opens.CLIPS);
		final ClipPage page = new ClipPage(this, clips, this, view.colors, view.getWidth());
		list = page;
		// The screenshot offered is a copy like the others there, at its place in time.
		captures.keep(
			clips,
			new Captures.Given() {
				public void got(java.io.File f, String mime) {
					page.filtered();
				}

				public void lost() {}
			}
		);
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.high()));
	}

	@Override
	public void paste(String t) {
		last = null;
		closeList();
		swap(0, t);
		done();
	}

	@Override
	public void voice() {
		if (secret) {
			said("La dictée est coupée dans les mots de passe");
			return;
		}
		closeList();
		if (!dictee.on()) Opens.used(Store.prefs(this), Opens.DICTATION);
		dictee.toggle();
		view.listening = dictee.on();
		view.invalidate();
	}

	/** Whether a dictated sentence is being written, which is one step. */
	private boolean hearing;

	@Override
	public void heard(String t, boolean end) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		last = null;
		if (!hearing) {
			remember(History.OTHER);
			speech.begins(before(), view.shift);
		}
		hearing = !end;
		if (!end) {
			c.setComposingText(speech.text(t), 1);
			return;
		}
		view.listening = dictee.on();
		Dictated.Order order = speech.order(t);
		if (t.isEmpty()) c.finishComposingText();
		else c.commitText(order == null ? speech.ends(t, following()) : "", 1);
		if (order == Dictated.Order.WORD) unword();
		else if (order == Dictated.Order.UNDO) tool(0);
		else if (order == Dictated.Order.STOP) dictee.stop();
		else if (order == Dictated.Order.PHRASE) swap(speech.takesBack(before()), "");
		done();
	}

	private final Speech speech = new Speech(this);

	/** Whether a tap on the message opens the page that settles it. */
	private boolean toFix;
	/** When the microphone was asked for: the dictation starts by itself once it is allowed, if the keyboard is back soon. */
	private long micro;
	private static final long MICRO_MS = 60000;

	@Override
	public void ask() {
		micro = SystemClock.elapsedRealtime();
		Micro.ask(this);
	}

	@Override
	public void fix(String message) {
		said(message);
		toFix = true;
	}

	private void page(int page) {
		requestHideSelf(0);
		startActivity(
			new android.content.Intent(this, Reglages.class)
				.putExtra(Reglages.PAGE, page)
				.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
		);
	}

	@Override
	public void said(String message) {
		notice = message;
		toFix = false;
		if (message.isEmpty() || !dictee.on()) view.listening = false;
		tips();
		view.invalidate();
		if (!message.isEmpty() && !dictee.on()) view.postDelayed(
			new Runnable() {
				public void run() {
					if (!dictee.on()) {
						notice = "";
						tips();
						view.invalidate();
					}
				}
			},
			4000
		);
	}

	@Override
	public void speak() {
		if (secret) {
			said("La lecture est coupée dans les mots de passe");
			return;
		}
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		CharSequence s = c.getSelectedText(0);
		if (s == null || s.length() == 0) s = c.getTextBeforeCursor(3000, 0);
		lecture.toggle(s == null ? "" : s.toString());
	}

	/** The capital of a new item of a list: that of the item before, when the user wants it so. */
	private boolean item(InputConnection c, boolean up) {
		// Nearly every text stops here, before a question to the application.
		if (!before().endsWith(" ") || !Store.prefs(this).getBoolean(Extras.LISTS, Shared.Defaults.LIST_CASE)) return up;
		CharSequence all = c.getTextBeforeCursor(LIST, 0);
		Boolean as = Extras.item(all == null ? "" : all.toString());
		return as == null ? up : as;
	}

	/** How far back the item before is looked for. */
	private static final int LIST = Shared.Tuning.TYPIST_LIST;

	private void auto() {
		// A Shift the user pressed waits for its letter, wherever the cursor goes.
		if (view.shift == 2 || view.held() || view.dead != null || view.kept()) return;
		InputConnection c = connection();
		EditorInfo a = getCurrentInputEditorInfo();
		boolean wanted =
			c != null &&
			a != null &&
			!secret &&
			typing == null &&
			!mailField &&
			!siteField &&
			!searches &&
			!quiet() &&
			a.inputType != 0 &&
			Store.prefs(this).getBoolean("caps", Shared.Defaults.CAPS);
		boolean up =
			wanted &&
			capitals.opens(
				before(),
				c.getCursorCapsMode(a.inputType) != 0,
				(a.inputType & InputType.TYPE_TEXT_FLAG_CAP_SENTENCES) != 0,
				words.shortened()
			);
		view.shift = wanted && item(c, up) ? 1 : 0;
	}

	// ----- Around the keys -----

	@Override
	public void nextKeyboard() {
		InputMethodManager m = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
		m.showInputMethodPicker();
	}

	@Override
	public void hide() {
		requestHideSelf(0);
	}

	@Override
	public void settings() {
		requestHideSelf(0);
		startActivity(new Intent(this, Reglages.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
	}

	@Override
	public void list() {
		view.stop();
		if (list instanceof Chooser) {
			closeList();
			return;
		}
		closeList();
		raise();
		Chooser l = new Chooser(this, this, view.colors, view.getWidth(), true);
		list = l;
		int high = l.full(view.high());
		frame.above = high - view.high();
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, high));
	}

	@Override
	public void chosen(String id) {
		closeList();
		Store.choose(this, id);
	}

	private void over() {
		FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(
			ViewGroup.LayoutParams.MATCH_PARENT,
			view.high() - (int) view.bar
		);
		p.topMargin = (int) view.keysTop;
		frame.addView(list, p);
	}

	@Override
	public void emojis() {
		Opens.used(Store.prefs(this), Opens.EMOJIS);
		view.stop();
		closeList();
		raise();
		list = new Emojis(this, this, view.colors, view.getWidth(), learns && !secret);
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.high()));
	}

	/** The page of GIFs, on the words just written, which wait there for a touch; a private field gives none. */
	private void gifs() {
		if (locked || !Web.shown(Store.prefs(this))) return;
		String words = secret || !learns || !plain ? "" : Web.asked(before());
		view.stop();
		closeList();
		raise();
		list = new Gifs(this, this, view.colors, view.getWidth(), words);
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.high()));
	}

	@Override
	public void picture(byte[] b) {
		String mime = Web.mime(b);
		try {
			java.io.File f = Web.ready(this, b);
			close();
			if (Sticker.is(b) && takes(Sticker.TYPE)) mime = Sticker.TYPE;
			fit(f, mime, "Image", Shared.Texts.KEYBOARD_IMAGE_READY);
		} catch (java.io.IOException e) {
			said("Image illisible");
		}
	}

	@Override
	public void open(String address) {
		requestHideSelf(0);
		try {
			startActivity(
				new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(address)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
			);
		} catch (android.content.ActivityNotFoundException e) {
			said("Aucun navigateur sur ce téléphone");
		}
	}

	@Override
	public void emoji(String e) {
		last = null;
		view.buzz(HapticFeedbackConstants.KEYBOARD_TAP);
		InputConnection c = field();
		if (c == null) return;
		if (!secret) history.before(c, History.OTHER, SystemClock.uptimeMillis());
		c.commitText(e, 1);
	}

	@Override
	public void typing(PageInput s) {
		typing = s;
		drawable();
		Page page = (Page) list;
		int high = s == null ? page.full(view.high()) : page.height();
		frame.above = Math.max(0, high - (s == null ? view.high() : (int) view.keysTop));
		list.getLayoutParams().height = high;
		frame.requestLayout();
		done();
	}

	@Override
	public void close() {
		closeList();
		done();
	} // Emojis and copied texts

	@Override
	public void erase() {
		PageInput s = typing;
		typing = null; // The button of the page erases in the application, the key in the search.
		back();
		typing = s;
		auto();
	}

	/** Everything has the height of the keys, or a background would fill the screen. */
	static final class Frame extends FrameLayout {

		/** What a search shows above the keys, and what the bar of Android covers below them. */
		private int above, below;

		Frame(android.content.Context c) {
			super(c);
		}

		/** Leaves the keys above the bar of Android, when Android lets the keyboard reach under it. */
		void clear(int bar) {
			if (bar == below) return;
			below = bar;
			setPadding(0, 0, 0, bar);
			requestLayout();
		}

		@Override
		protected void onMeasure(int w, int h) {
			View keys = getChildAt(1);
			keys.measure(w, h);
			super.onMeasure(w, MeasureSpec.makeMeasureSpec(keys.getMeasuredHeight() + above + below, MeasureSpec.EXACTLY));
		}
	}

	private void closeList() {
		if (list != null) {
			frame.removeView(list);
			hand.postDelayed(new Fading(list), Fading.MS);
			list = null;
			typing = null;
			drawable();
			frame.above = 0;
		}
	}

	/**
	 * Holds a page that has just closed. Android still fades the thumb of its list, and when the memory of the page is
	 * taken back meanwhile that fading never ends: it asks for frames as long as the keyboard lives.
	 */
	private static final class Fading implements Runnable {

		/** Longer than the thumb of Android stays, then fades: a second and a half, then a third of one. */
		static final long MS = Shared.Tuning.TYPIST_MS;
		private View page;

		Fading(View page) {
			this.page = page;
		}

		@Override
		public void run() {
			page = null;
		}
	}

	// ----- A physical keyboard, Bluetooth or USB: the same layout, by the place of the keys -----

	static final String PHYSICAL = "physical",
		/** Whether the bar stays without the keys, and what chooses its suggestions. */
		PHYSICAL_BAR = "physicalBar",
		PHYSICAL_PICK = "physicalPick",
		/** Whether a shortcut is the key of its place, as Android has it, or the letter of the layout; its capitals. */
		PHYSICAL_SHORTCUTS = "physicalShortcuts",
		PHYSICAL_CAPS = "physicalCaps";
	private static final String[] PICKS = Shared.Choices.PHYSICAL_PICK_ID;
	/** What a screen reader says before the number, for each of PICKS; the last one has no number. */
	private static final String[] PICK_NAMES = { "Alt ", "Contrôle ", KeyboardView.FUNCTION };
	/**
	 * Whether Android tells of a physical keyboard; whether one of its keys was the last one pressed; and whether the user
	 * asked for those of the screen since.
	 */
	private boolean attached, byKeys, raised;
	/** Whether the first key of this field already asked for the bar. */
	private boolean called;

	private static boolean attached(android.content.res.Configuration c) {
		return (
			(c.keyboard == android.content.res.Configuration.KEYBOARD_QWERTY ||
				c.keyboard == android.content.res.Configuration.KEYBOARD_12KEY) &&
			c.hardKeyboardHidden != android.content.res.Configuration.HARDKEYBOARDHIDDEN_YES
		);
	}

	/** A physical keyboard came or went. */
	private void plugged(android.content.res.Configuration c) {
		attached = attached(c);
		byKeys = raised = false;
		physical.leave();
	}

	/**
	 * Whether the bar stands alone: since a key of a physical keyboard, or as soon as there is one, unless Android is told to
	 * show the keys beside it. That setting changes without a word to us, so it is asked each time.
	 */
	private boolean alone() {
		return !raised && barOnly() && (byKeys || (attached && !besidePhysical()));
	}

	/** Whether Android shows the keys although there is a physical keyboard. */
	boolean besidePhysical() {
		return super.onEvaluateInputViewShown();
	}

	private boolean barOnly() {
		SharedPreferences p = Store.prefs(this);
		return (
			p.getBoolean(PHYSICAL, Shared.Defaults.PHYSICAL) &&
			p.getBoolean(PHYSICAL_BAR, Shared.Defaults.PHYSICAL_BAR) &&
			p.getBoolean("bar", Shared.Defaults.BAR)
		);
	}

	@Override
	public boolean onEvaluateInputViewShown() {
		return super.onEvaluateInputViewShown() || (attached && barOnly());
	}

	@Override
	public boolean onShowInputRequested(int flags, boolean configured) {
		hand.removeCallbacks(turned);
		if (configured) {
			hand.removeCallbacks(unwanted);
			hand.removeCallbacks(unseen);
			hand.postDelayed(unwanted, TURNED_MS);
		}
		// Another request may be of the page left before the turn, and come after it: what the turn waits for is still judged.
		// Android opens nothing by itself beside a physical keyboard.
		return super.onShowInputRequested(flags, configured) || (attached && barOnly());
	}

	/** The time an application takes to make its page anew once the screen has turned, then to say where its cursor is. */
	private static final int TURNED_MS = Shared.Tuning.TYPIST_TURNED_MS,
		SEEN_MS = 700;
	/**
	 * Closes what nobody waits for. When the screen turns, Android opens the keyboard again by itself: the page that is
	 * made anew then finds its keys, and asks for none. But the Home key turns the screen upright too, before Android tells
	 * us to close, and the keyboard stayed over the home screen. The page left behind may still answer what its text is, and
	 * even where its cursor is: Android 16 lets it. But only a page on the screen takes the new size.
	 */
	private final Runnable unwanted = new Runnable() {
		public void run() {
			twice = false;
			locate();
		}
	};
	/** Whether the field has answered, whether it keeps the size of the former screen, and whether it was asked twice. */
	private boolean answered, outside, twice;

	/** Gives the field some time to say where it is. One that cannot say it is believed. */
	private void locate() {
		InputConnection c = field();
		outside = false;
		answered = awaited();
		hand.postDelayed(unseen, SEEN_MS);
		if (answered && !tells(c)) stays("cannot say where it is");
	}

	/** Keeps the keys for the field, and says why: a keyboard left over another screen is understood by this line alone. */
	private void stays(String why) {
		hand.removeCallbacks(unseen);
		android.util.Log.i("Clavier", "kept once the screen has turned: its field " + why);
	}

	/** Asks the field where it is; false when it cannot say it. */
	private static boolean tells(InputConnection c) {
		int now = InputConnection.CURSOR_UPDATE_IMMEDIATE;
		return (
			(Build.VERSION.SDK_INT >= 33 &&
				c.requestCursorUpdates(now, InputConnection.CURSOR_UPDATE_FILTER_EDITOR_BOUNDS)) ||
			c.requestCursorUpdates(now)
		);
	}

	private final Runnable unseen = new Runnable() {
		public void run() {
			// A slow application has a second time to answer, or to take the new size.
			if (!twice && (outside || !answered)) {
				twice = true;
				locate();
				if (answered) return;
				hand.removeCallbacks(this);
			}
			android.util.Log.i("Clavier", "closed: no field waits for the keys once the screen has turned");
			requestHideSelf(0);
			leaves();
		}
	};

	/**
	 * Takes the window off the screen without Android. Android 16 may keep the page left behind as the one that decides of
	 * the keyboard: the home screen then answers that all is hidden, and hideWindow() only tells Android, which draws the
	 * keys on. The window itself has to go, as Android does it once a closing is over; the next opening shows it again.
	 */
	private void leaves() {
		hideWindow();
		getWindow().hide();
	}

	@Override
	public void onUpdateCursorAnchorInfo(android.view.inputmethod.CursorAnchorInfo i) {
		super.onUpdateCursorAnchorInfo(i);
		outside = outside(i);
		if (!outside) stays("is on the screen");
	}

	/** Whether the field reaches out of the screen, as that of a page made for the screen before it turned. */
	private boolean outside(android.view.inputmethod.CursorAnchorInfo i) {
		if (Build.VERSION.SDK_INT < 33 || i.getEditorBoundsInfo() == null) return false;
		android.graphics.RectF editor = i.getEditorBoundsInfo().getEditorBounds();
		if (editor == null) return false;
		android.graphics.RectF at = new android.graphics.RectF(editor);
		i.getMatrix().mapRect(at);
		android.graphics.Rect screen = getWindow().getWindow().getWindowManager().getMaximumWindowMetrics().getBounds();
		android.util.Log.i("Clavier", "field at " + at.toShortString() + " of a screen " + screen.toShortString());
		return at.right > screen.width() || at.bottom > screen.height();
	}

	/**
	 * Whether Android gave the keyboard to a window without any field, as it does on the home screen. It then says 0, where
	 * a view without a number says -1, and still lends a connection that answers.
	 */
	private static boolean nowhere(EditorInfo a) {
		return a != null && a.inputType == InputType.TYPE_NULL && a.fieldId == 0;
	}

	/** Whether a field waits for the keys. */
	private boolean awaited() {
		InputConnection c = field();
		EditorInfo a = getCurrentInputEditorInfo();
		if (c == null || nowhere(a)) return false;
		// A field of keys alone, like a terminal, may tell no text. That of an application that left answers nothing at all.
		return (
			a == null ||
			a.inputType == InputType.TYPE_NULL ||
			c.getTextBeforeCursor(1, 0) != null ||
			c.getExtractedText(new android.view.inputmethod.ExtractedTextRequest(), 0) != null
		);
	}

	/** Shows the keys, or the bar alone for a physical keyboard. */
	private void hands() {
		boolean alone = alone();
		int how = java.util.Arrays.asList(PICKS).indexOf(
			Store.prefs(this).getString(PHYSICAL_PICK, Shared.Defaults.PHYSICAL_PICK)
		);
		view.alone(!alone ? null : how >= 0 && how < PICK_NAMES.length ? PICK_NAMES[how] : "");
		if (stage != null) stage.alone(alone);
	}

	@Override
	public void raise() {
		byKeys = false;
		raised = true;
		physical.leave();
		load();
		hands();
	}

	/** A key of a physical keyboard writes: those of the screen leave, and the bar comes when it was not there. */
	private void typed() {
		words.lift();
		if (!barOnly()) return;
		if (list != null) {
			if (typing != null) return;
			closeList();
		}
		if (!byKeys) view.aims.settle();
		byKeys = true;
		raised = false;
		hands();
		if (isInputViewShown() || called || Build.VERSION.SDK_INT < 28) return;
		called = true;
		call();
	}

	/** Asks Android to show the keyboard, which takes a window that a test does not have. */
	@android.annotation.TargetApi(28)
	void call() {
		requestShowSelf(0);
	}

	/** Writes the suggestion whose number these keys are; held down, they would write the next ones too. */
	boolean picked(String name, int state, boolean again) {
		if (!view.alone || !isInputViewShown()) return false;
		String how = Store.prefs(this).getString(PHYSICAL_PICK, Shared.Defaults.PHYSICAL_PICK);
		int held = how.equals(PICKS[0])
			? KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON
			: how.equals(PICKS[1])
				? CONTROL
				: 0;
		if (state == (KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_RIGHT_ON)) state = CONTROL;
		if (state != held || how.equals(PICKS[PICKS.length - 1])) return false;
		int n = Places.number(name, how.equals(PICKS[2]));
		Tip tip = n < 0 ? null : view.numbered(n);
		if (tip == null) return false;
		if (again) return true;
		typed();
		takes(tip);
		return true;
	}

	/** A suggestion is no key, but the text it writes counts. */
	@Override
	public void takes(Tip t) {
		hush();
		notes();
		t.run();
		counts(false);
	}

	/** Backspace: the page that is written in, or what a hotstring replaced. */
	boolean erased() {
		if (typing == null && last == null) {
			pressed(true);
			return false;
		}
		back();
		return true;
	}

	/** Enter: the page that is written in, or the end of a word before the application gets the key. */
	boolean entered() {
		if (typing == null) {
			// A message is corrected too, and the key still has to send it.
			boolean line = lines(getCurrentInputEditorInfo());
			notes();
			boolean done = ends(line) && line;
			// The application writes the line itself.
			if (!done) made++;
			counts(true);
			return done;
		}
		enter();
		return true;
	}

	/** What a physical key writes. */
	void struck(String text) {
		// Its small letter says nothing of the capital the screen had ready.
		capitals.forget();
		typed();
		value(text);
	}

	/** Whether a sentence begins here, for who wants its capital from a physical keyboard too. */
	boolean starts() {
		return view.shift == 1 && Store.prefs(this).getBoolean(PHYSICAL_CAPS, Shared.Defaults.PHYSICAL_CAPS);
	}

	/** The layout of a physical keyboard: a board of big keys has none, and leaves it to the last usual one. */
	Layout layout() {
		return pressed();
	}

	/** The layout is read, and there is a view, which the bar needs although Android shows none yet. */
	void lay() {
		load();
		if (view != null) return;
		view = new KeyboardView(this, this);
		view.setLayout(layout);
	}

	private final Physical physical = new Physical(this);

	/** Whether the keys of a physical keyboard are ours: in a field that takes text, unless the user wants them as they are. */
	private boolean writes() {
		EditorInfo a = getCurrentInputEditorInfo();
		return (
			getCurrentInputConnection() != null &&
			a != null &&
			a.inputType != InputType.TYPE_NULL &&
			Store.prefs(this).getBoolean(PHYSICAL, Shared.Defaults.PHYSICAL)
		);
	}

	@Override
	public boolean onKeyDown(int code, KeyEvent e) {
		if (writes() && button(e)) return true;
		Event.Type edge = e.getRepeatCount() > 0 ? Event.Type.REPEAT : Event.Type.DOWN;
		return (writes() && physical.key(edge, e)) || super.onKeyDown(code, e);
	}

	/** With one button, any key is that button: a switch often passes for Space or Enter. */
	private boolean button(KeyEvent e) {
		if (e.getScanCode() == 0 || e.isSystem()) return false;
		lay();
		if (layout.big == null || !Scan.ID.equals(layout.big.way)) return false;
		if (e.getRepeatCount() == 0) view.scanned();
		return true;
	}

	@Override
	public boolean onKeyUp(int code, KeyEvent e) {
		return (writes() && physical.key(Event.Type.UP, e)) || super.onKeyUp(code, e);
	}
}

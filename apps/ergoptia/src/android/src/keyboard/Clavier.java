package keyboard;

import android.content.Intent;
import android.content.SharedPreferences;
import android.inputmethodservice.InputMethodService;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.InputType;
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
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Future;

/** The keyboard Android shows in every application. */
public class Clavier
	extends InputMethodService
	implements
		KeyboardView.Host,
		Emojis.Host,
		ClipPage.Host,
		Clips.Place,
		Captures.Host,
		Gifs.Host,
		Dictee.Host,
		Lecture.Host,
		Stage.Host,
		SharedPreferences.OnSharedPreferenceChangeListener
{

	private static final int UNDO_MS = 6000;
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
	private Hotstrings.Edit last;
	private long lastAt;
	private Captures captures;
	private Clips clips;
	private Future<Learned> learnedWords;
	private Dictee dictee;
	private Lecture lecture;
	private Predictor words;
	private String notice = "";

	@Override
	public void onCreate() {
		setTheme(R.style.App);
		super.onCreate();
		Known.mend(this);
		hotstrings = Store.reading(this);
		captures = new Captures(this, this);
		readEmojis();
		clips = new Clips(this, this);
		learnedWords = Learned.reading(this);
		dictee = new Dictee(this, this);
		lecture = new Lecture(this, this);
		words = new Predictor(this);
		words();
		Store.prefs(this).registerOnSharedPreferenceChangeListener(this);
		Web.clear(this);
	}

	@Override
	public void onDestroy() {
		hand.removeCallbacks(again);
		captures.close();
		clips.stop();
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
			!"captureSeen".equals(key)
		) {
			changed = true;
			// No key: everything was put back at once.
			if (key == null || key.startsWith("words")) words();
			if (key == null || key.equals("clipDays")) clips.save();
			if (LEARNED.equals(key)) {
				learnedWords = Learned.reading(this);
				words();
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
		if (dirty || layout == null) {
			SharedPreferences p = Store.prefs(this);
			String id = PerApp.get(p, app, PerApp.LAYOUT, p.getString("layout", Store.LAYOUT));
			layout = Store.layout(this, id);
			boolean off = PerApp.off(p, app, PerApp.HOT);
			if (dirty || off != hotless) hotstrings = off ? Store.none() : Store.reading(this);
			hotless = off;
			lessons = null;
			dirty = false;
			// A layout for another language: its words are unknown here, so nothing may be called a mistake.
			knownWords = Store.known(layout);
			if (view != null) view.setLayout(layout);
		}
	}

	/** The hotstrings, waited for when a word needs them while they are still being read. */
	private Hotstrings hot() {
		return Store.waited(hotstrings);
	}

	/** The learned words, waited for in the same way. */
	private Learned learned() {
		return Store.waited(learnedWords);
	}

	/** Whether a setting changed since the keys were made. */
	private boolean changed;
	/** Whether the keyboard is being shown, which never waits for what another thread still reads. */
	private boolean showing;
	/** How long until the bar looks again for what was not read yet, about two frames. */
	private static final int AGAIN_MS = 30;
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
		load();
		view.requestLayout();
		if (changed) {
			view.rebuild();
			if (stage != null) stage.refresh();
		}
		changed = false;
		fond.refresh(view.colors.back);
		frame.setBackgroundColor(view.colors.back);
		words.keys(view.neighbours());
		auto();
		tips();
		view.invalidate();
	}

	@Override
	public View onCreateInputView() {
		frame = new Frame(this);
		view = new KeyboardView(this, this);
		// The keys wrote in a page of the former view: they go back to the application.
		list = null;
		typing = null;
		if (android.os.Build.VERSION.SDK_INT >= 30) frame.setOnApplyWindowInsetsListener(
			new View.OnApplyWindowInsetsListener() {
				@Override
				public android.view.WindowInsets onApplyWindowInsets(View v, android.view.WindowInsets w) {
					((Frame) v).clear(w.getInsets(android.view.WindowInsets.Type.navigationBars()).bottom);
					return w;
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
		return frame;
	}

	/** The screen turns or unfolds: Android asks for the connection again before the new view, and must get the application's. */
	@Override
	public void onConfigurationChanged(android.content.res.Configuration c) {
		closeList();
		selected.stop();
		super.onConfigurationChanged(c);
	}

	@Override
	public android.view.inputmethod.InlineSuggestionsRequest onCreateInlineSuggestionsRequest(android.os.Bundle b) {
		if (view == null || !Store.prefs(this).getBoolean(Autofills.ON, true)) return null;
		if (autofills == null) autofills = new Autofills(this);
		return autofills.ask(view.colors, view.bar);
	}

	@Override
	public boolean onInlineSuggestionsResponse(android.view.inputmethod.InlineSuggestionsResponse r) {
		return autofills != null && autofills.show(r, frame, view.colors, view.bar);
	}

	@Override
	public void setInputView(View v) {
		super.setInputView((stage = new Stage(this, v, view, this)));
	}

	@Override
	public void onComputeInsets(Insets o) {
		super.onComputeInsets(o);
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
		String from = app;
		app = a.packageName == null ? "" : a.packageName;
		read = seen = null;
		SharedPreferences p = Store.prefs(this);
		if (!app.equals(from)) {
			dirty |= PerApp.set(p, from) || PerApp.set(p, app);
			if ((a.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) == 0) PerApp.see(p, app);
		}
		visit++;
		remember();
		last = null;
		chosen = a.initialSelStart != a.initialSelEnd;
		mails = Store.prefs(this).getBoolean(Mails.ON, true);
		mailField = mails && Mails.field(a);
		mailAlone = mails && Mails.alone(a);
		siteField = Mails.site(a);
		plain = !siteField && !mailField && (a.inputType & InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) == 0;
		refused.clear();
		mended.clear();
		learns = (a.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) == 0;
		int c = a.inputType & InputType.TYPE_MASK_CLASS,
			v = a.inputType & InputType.TYPE_MASK_VARIATION;
		locked = ((android.app.KeyguardManager) getSystemService(KEYGUARD_SERVICE)).isKeyguardLocked();
		secret =
			locked ||
			(c == InputType.TYPE_CLASS_TEXT &&
				(v == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) ||
			(c == InputType.TYPE_CLASS_NUMBER && v == InputType.TYPE_NUMBER_VARIATION_PASSWORD);
		if (view != null) view.dead = null;
		hearing = false;
		if (!restarting || secret) history.clear();
	}

	@Override
	public void onStartInputView(EditorInfo a, boolean restarting) {
		super.onStartInputView(a, restarting);
		closeList();
		view.stop();
		view.shift = view.alt = 0;
		view.byHand = false;
		view.mods.clear();
		view.aims.field(learns && !secret && Pad.of(a.inputType) == null);
		view.pad(Pad.of(a.inputType));
		numbers = Pad.of(a.inputType) != null;
		showing = true;
		try {
			refresh();
		} finally {
			showing = false;
		}
		fond.live(true);
		captures.start();
		if (micro > 0 && checkSelfPermission(Dictee.PERMISSION) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
			boolean soon = SystemClock.elapsedRealtime() - micro < MICRO_MS;
			micro = 0;
			if (soon && !secret) voice();
		}
	}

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
	/** The word just written by the keys, which is remembered when it turns out to be an address. */
	private String token = "";
	/** Whether the bar is made again because the keys just wrote. */
	private boolean wrote;

	/** Changed by the settings when they rewrote the learned words. */
	static final String LEARNED = "learnedAt";

	/** Whether the words of this field may be learned: neither a private field, nor one that takes no ordinary word. */
	private boolean studies() {
		return learns && plain;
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
		closeList();
		selected.stop();
		if (autofills != null) autofills.clear();
		remember();
		if (learnedWords.isDone()) learned().save();
		if (view != null) view.aims.save();
		clips.tidy();
		captures.stop();
		if (dictee.on()) dictee.stop();
		lecture.hush();
		view.listening = false;
		notice = "";
		if (view != null) view.stop();
		if (fond != null) fond.live(false);
	}

	@Override
	public void onUpdateSelection(int os, int oe, int s, int e, int cs, int ce) {
		super.onUpdateSelection(os, oe, s, e, cs, ce);
		chosen = s != e;
		read = null;
		if (view == null || !isInputViewShown()) return;
		// What the keys wrote comes back here: the bar already answers this very text.
		if (seen != null && seen.equals(around())) return;
		auto();
		tips();
		view.invalidate();
	}

	// ----- Text -----

	/** Where the keys write: the application, or the page over them. Whoever asks for it may write. */
	@Override
	public InputConnection getCurrentInputConnection() {
		read = null;
		return connection();
	}

	/** The same, for a question that changes nothing. */
	private InputConnection connection() {
		return typing == null ? field() : typing;
	}

	/** Lets the keys write in `s`, with no page above them; null gives them back to the application. */
	void aside(PageInput s) {
		typing = s;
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
	private static final int BEFORE = 80,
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
		if (!hearing) return;
		hearing = false;
		c.finishComposingText();
		dictee.stop();
		view.listening = false;
		notice = "";
	}

	private void put(int remove, CharSequence text) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		unhear(c);
		chosen = false;
		remember(kind(remove, text.toString()));
		c.beginBatchEdit();
		if (remove > 0) c.deleteSurroundingText(remove, 0);
		c.commitText(text, 1);
		c.endBatchEdit();
	}

	/** Looks for the hotstring that would have written the word that `ch` ends. */
	private void teach(String before, String ch) {
		if (!plain || before.isEmpty() || Character.isLetterOrDigit(ch.codePointAt(0)) || "'’-_@".contains(ch)) return;
		if (!Store.prefs(this).getBoolean(Lessons.ON, false) || ch.equals(Hotstrings.MAGIC)) return;
		if (!written.isEmpty() && before.endsWith(written)) return;
		if (lessons == null) lessons = new Lessons(hot());
		lesson = lessons.of(before);
	}

	/** Types one character through the hotstrings. True when it has been written. */
	private boolean type(String ch) {
		lesson = null;
		if (typing != null || (numbers && !ch.equals("\n"))) {
			put(0, ch);
			return true;
		}
		if (chosen) {
			// What is typed replaces the selection: the text before it is not being written, and stays.
			last = null;
			put(0, ch);
			return true;
		}
		if (!secret && mails && !ch.equals(Hotstrings.MAGIC)) {
			String w = current();
			if (mailAlone && ch.equals(" ")) return true; // An address has none.
			if (ch.equals("@") && !w.isEmpty()) {
				put(w.length(), Mails.small(w) + ch);
				last = null;
				return true;
			}
			if (mailField || w.indexOf('@') > 0) {
				last = null;
				token = w;
				if (ch.equals(" ") || ch.equals("\n")) remember();
				if (ch.equals("\n")) return false;
				put(0, ch);
				return true;
			}
		}
		if (!secret) {
			String b = before();
			Hotstrings.Edit e = hot().match(b, ch);
			if (e == null && accept(b, ch)) return true;
			if (e == null) teach(b, ch);
			if (e == null && correct(b, ch)) return true;
			if (e == null) count(b, ch);
			else written = e.insert.trim();
			if (e != null) {
				put(e.remove, e.insert);
				last = e;
				lastAt = SystemClock.uptimeMillis();
				return true;
			}
			last = null;
			int n = b.length();
			if (
				ch.equals(" ") &&
				n > 1 &&
				b.charAt(n - 1) == ' ' &&
				Character.isLetterOrDigit(b.codePointBefore(n - 1)) &&
				Store.prefs(this).getBoolean("point", true)
			) {
				put(1, ". ");
				return true;
			}
			if (ch.equals(Hotstrings.MAGIC) && !b.isEmpty()) {
				int c = b.codePointBefore(b.length());
				if (Character.isLetterOrDigit(c)) {
					put(0, new String(Character.toChars(c)));
					return true;
				}
			}
		}
		if (ch.equals("\n")) return false;
		put(0, ch);
		return true;
	}

	@Override
	public void touched(String v, float x, float y) {
		// After a dead key the letter written is not that of the key.
		if (v.length() == 1 && view.dead == null) words.touch(v, x, y);
		else words.lift();
		value(v);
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
	public void value(String v) {
		if (combined(v, 0)) return;
		if (view.dead != null) {
			Map<String, String> t = layout.dead.get(view.dead);
			view.dead = null;
			String r = t == null ? null : t.get(v);
			if (r == null) {
				String alone = t == null ? null : t.get(" ");
				r = (alone == null || Layout.isDead(alone) ? "" : alone) + (Layout.isDead(v) ? "" : v);
			}
			v = r;
		}
		if (Layout.isDead(v)) {
			view.dead = v.substring(1);
			view.used();
			view.invalidate();
			return;
		}
		if (v.equals(Hotstrings.MAGIC)) {
			if (selected.making()) {
				selected.save();
				return;
			}
			if (chosen && plain && typing == null && selected.make()) return;
		}
		for (int i = 0; i < v.length(); ) {
			int n = Character.charCount(v.codePointAt(i));
			type(v.substring(i, i + n));
			i += n;
		}
		done();
	}

	private void done() {
		token = "";
		view.used();
		auto();
		wrote = true;
		tips();
		wrote = false;
		view.invalidate();
	}

	@Override
	public void enter() {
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
		int act = a == null ? 0 : a.imeOptions & EditorInfo.IME_MASK_ACTION;
		boolean multi = a != null && (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0,
			no = a == null || (a.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0;
		remember();
		if (!secret && !numbers && !chosen && !mailField && current().indexOf('@') < 0) {
			Hotstrings.Edit e = hot().match(before(), "\n");
			if (e != null) {
				String s = e.insert;
				put(e.remove, s.endsWith("\n") ? s.substring(0, s.length() - 1) : s);
			}
		}
		last = null;
		InputConnection c = getCurrentInputConnection();
		if (
			c != null && !no && act != EditorInfo.IME_ACTION_NONE && act != EditorInfo.IME_ACTION_UNSPECIFIED
		) c.performEditorAction(act);
		else if (multi) put(0, "\n");
		else sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER);
		// Most of these fields send or search, and what was sent must not come back.
		if (!multi || !no) history.clear();
		done();
	}

	/** Whether this text is still just before the cursor, however long it is. */
	private boolean stands(String text) {
		InputConnection c = getCurrentInputConnection();
		CharSequence s = c == null ? null : c.getTextBeforeCursor(text.length(), 0);
		return s != null && text.contentEquals(s);
	}

	@Override
	public void back() {
		InputConnection c = hearing ? getCurrentInputConnection() : null;
		if (c != null) unhear(c);
		if (combined(null, Board.BACK)) return;
		if (
			last != null &&
			Store.prefs(this).getBoolean("undo", true) &&
			SystemClock.uptimeMillis() - lastAt < UNDO_MS &&
			stands(last.insert.substring(last.insert.lastIndexOf('\n') + 1))
		) {
			put(last.insert.length(), last.restore);
			if (last == corrected) refuse(last.restore.substring(0, last.restore.length() - 1));
			last = null;
		} else {
			last = null;
			words.erase();
			view.aims.erase();
			remember(History.DELETE);
			sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
		}
		done();
	}

	@Override
	public void word() {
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
		while (i > 0 && Character.isWhitespace(b.charAt(i - 1))) i--;
		int end = i;
		while (Words.letterBefore(b, i) < i) i = Words.letterBefore(b, i);
		if (i == end) while (
				i > 0 && !Character.isLetterOrDigit(b.codePointBefore(i)) && !Character.isWhitespace(b.charAt(i - 1))
			)
			i -= Character.charCount(b.codePointBefore(i));
		put(b.length() - i, "");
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
			if (i == 3) remember(History.OTHER);
			int paste = Store.prefs(this).getBoolean(PLAIN_PASTE, false) ? android.R.id.pasteAsPlainText : android.R.id.paste;
			c.performContextMenuAction(new int[] { 0, android.R.id.selectAll, android.R.id.copy, paste }[i]);
		}
	}

	/** Whether « Coller » leaves out bold, colors and sizes. */
	static final String PLAIN_PASTE = "plainPaste";
	private static final int CONTROL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON;

	private static final int SHIFTED = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON;

	/** What a gesture of several fingers, or a key on another layer, does. */
	@Override
	public void act(String a) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		if (a.startsWith(Bottom.TEXT + "=")) {
			last = null;
			put(0, a.substring(Bottom.TEXT.length() + 1));
			done();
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
		else if (a.equals("lock")) {
			view.shift = view.shift == 2 ? 0 : 2;
			view.invalidate();
		} else if (a.equals("emoji")) emojis();
		else if (a.equals("layouts")) list();
		else if (a.equals("lastlayout")) {
			String[] l = Store.prefs(this).getString("last", "").split(",");
			if (l.length > 1) Store.choose(this, l[1]);
		} else if (a.equals("globe")) nextKeyboard();
		else if (a.equals("settings")) settings();
		else if (a.equals("hide")) hide();
		else throw new IllegalArgumentException("action " + a);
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
		// Signs go together, as before the cursor: half of an emoji made of several would be another one.
		if (i == from) while (
				i < s.length() && !Character.isLetterOrDigit(s.codePointAt(i)) && !Character.isWhitespace(s.charAt(i))
			)
			i += Character.charCount(s.codePointAt(i));
		if (i == from && i < s.length()) i++;
		if (i > 0) {
			remember(History.DELETE);
			c.deleteSurroundingText(0, i);
		}
		done();
	}

	private void go(int key, int meta) {
		last = null;
		view.mods.send(getCurrentInputConnection(), key, meta);
	}

	@Override
	public void edit(String code) {}

	@Override
	public void tab() {
		if (combined(null, Board.TAB)) return;
		last = null;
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
		if (late) {
			seen = null;
			hand.postDelayed(again, AGAIN_MS);
		}
		// The next key asks again: the application may have changed its text meanwhile.
		read = null;
	}

	private void offer() {
		List<Tip> l = new ArrayList<Tip>();
		view.tips = l;
		view.ready(!secret && typing == null && usable(hotstrings) && hot().match(before(), Hotstrings.MAGIC) != null);
		if (selected.making()) {
			selected.ask(l);
			return;
		}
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
		if (captures.picture != null && !locked) {
			final boolean direct = image(captures.mime);
			l.add(
				new Tip("", direct ? "Insérer la capture" : "Copier la capture", captures.picture) {
					public void run() {
						capture(direct);
					}
				}
			);
		}
		view.likely.clear();
		if (numbers && typing == null) {
			numbers(l);
			return;
		}
		if (secret || typing != null) return;
		if (chosen && plain && selected.offer(l)) return;
		if (lesson != null) l.add(
			new Tip("", lesson.trigger + " → " + Selected.one(lesson.output) + "  −" + Lessons.saves(lesson), null) {
				public void run() {
					lesson = null;
					tips();
				}
			}
		);
		final String w = current();
		// The keys wrote it, or the cursor went to a word that was already there: whose that one is is not known.
		if (wrote) token = w;
		else if (!w.equals(token)) token = "";
		seen = around();
		view.likely.putAll(words.next(before()));
		final String copied = clips.fresh();
		if (w.isEmpty() && copied != null) l.add(
			new Tip(Icons.CLIPS, Clips.brief(copied), null) {
				public void run() {
					clips.used();
					paste(copied);
				}
			}
		);
		int most = PerApp.off(Store.prefs(this), app, PerApp.TIPS) ? 0 : Store.prefs(this).getInt("tips", 3);
		if (most == 0) return;
		if (touched(l, most)) return;
		if (mails) for (final String s : Mails.suggest(Store.prefs(this), w, mailField, most))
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
		if (!w.isEmpty() && usable(learnedWords)) for (final String s : learned().suggest(Learned.last(w), most))
			if (!words.lacksAccents(s)) l.add(
				new Word(s) {
					public void run() {
						take(Learned.last(w).length(), s);
					}
				}
			);
		if (w.isEmpty() && !before().isEmpty() && usable(learnedWords)) for (final String s : learned().next(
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
		boolean fills = Store.prefs(this).getBoolean(KeyboardView.FILLS, true);
		String b = before();
		boolean next = !b.isEmpty() && Store.prefs(this).getBoolean(Learned.NEXT, true);
		if (!w.isEmpty() || next) {
			final int typed = words.word(b).length();
			int left = fills ? Math.max(most, FULL - l.size()) : most;
			for (final String s : words.suggest(b, fills ? FULL : most + SPARE))
				if (allowed(s) && !offered(l, s) && left-- > 0) l.add(
					new Word(s) {
						public void run() {
							take(typed, s);
						}
					}
				);
		}
		int behind = Math.min(l.size(), first + AHEAD);
		for (Tip t : later) if (!offered(l, t.label)) l.add(behind++, t);
		if (emojis != null && (!w.isEmpty() || next) && Store.prefs(this).getBoolean(EMOJI_TIPS, true)) {
			final boolean apart = !w.isEmpty();
			int at = Math.min(l.size(), first + AHEAD);
			for (final Emoji e : emojis.named(Learned.last(b.trim()), emojiUses, 2))
				if (!offered(l, e.text)) l.add(
					at++,
					new Tip("", e.text, null) {
						public void run() {
							last = null;
							put(0, (apart ? " " : "") + e.text + " ");
							done();
						}
					}
				);
		}
		// The word that Space will write comes first.
		List<Tip> fixed = new ArrayList<Tip>();
		corrections(fixed);
		for (Tip x : fixed) for (int i = l.size() - 1; i >= start; i--) if (l.get(i).label.equals(x.label)) l.remove(i);
		l.addAll(!fixed.isEmpty() && fixed.get(0).sure ? start : Math.min(l.size(), first), fixed);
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
		final String copied = locked ? null : clips.fresh(),
			code = Pad.code(copied);
		if (code != null) l.add(
			new Tip(Icons.CLIPS, code, null) {
				public void run() {
					clips.used();
					put(0, code);
					done();
				}
			}
		);
		else if (copied != null && !secret && copied.trim().matches("[\\d+*#., /:()-]{1,30}")) l.add(
			new Tip(Icons.CLIPS, copied.trim(), null) {
				public void run() {
					clips.used();
					paste(copied.trim());
				}
			}
		);
	}

	/** The cursor put back inside a word, or on one that Space corrected: offers what the word could be instead. */
	private boolean touched(List<Tip> l, int most) {
		if (!knownWords || !plain) return false;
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
			new Tip("", "« " + typed + " »", null) {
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
		c.endBatchEdit();
		done();
	}

	/** A word the bar offers: a long press asks whether to forget it for good. */
	private abstract class Word extends Tip {

		Word(final String s) {
			super("", s, null);
			held = new Runnable() {
				public void run() {
					forgetting(s);
				}
			};
		}
	}

	private void forgetting(final String s) {
		List<Tip> l = new ArrayList<Tip>();
		l.add(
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
	private String mended(String before) {
		String s = words.correct(before);
		return s == null || !learned().offers(s) ? null : s;
	}

	/** As many suggestions as the widest bar shows. */
	private static final int FULL = 10;
	/** Asked for besides, since a word sent away is offered no more. */
	private static final int SPARE = 3;
	/** The words that stay before the emojis and the unfinished hotstrings. */
	private static final int AHEAD = 2;
	static final String EMOJI_TIPS = "emojiTips";
	/** The emojis by their names, once they are read; and those used the most. */
	private volatile Emoji.Catalog emojis;
	private EmojiUses emojiUses;

	private void readEmojis() {
		emojiUses = new EmojiUses(Store.prefs(this));
		new Thread("emojis") {
			@Override
			public void run() {
				emojis = Emoji.searchable(Clavier.this);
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
	static final String[] CORRECTS = { "auto", "offer", "off" },
		CORRECT_NAMES = { "Corriger à la fin du mot", "Proposer seulement", "Ne rien corriger" };
	/** What ends a word to correct; an apostrophe joins it to the next one, and an at sign makes an address. */
	private static final String ENDS = " .,;:!?…)»\u00a0\u202f";
	/** The words given back by Backspace in this field: never corrected twice. */
	private final java.util.Set<String> refused = new java.util.HashSet<String>();
	private Hotstrings.Edit corrected;
	/** What Space corrected in this field, with what was typed. */
	private final java.util.Map<String, String> mended = new java.util.HashMap<String, String>();
	private boolean knownWords;

	/** The end of the text that may be corrected, or an empty word. */
	private String doubtful(String before) {
		String w = words.word(before);
		if (!knownWords || !plain || w.isEmpty() || refused.contains(w)) return "";
		// Typed often, but only because its accents were never given back.
		if (learned().owns(w) && !words.lacksAccents(w)) return "";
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
		SharedPreferences p = Store.prefs(this);
		return PerApp.get(p, app, PerApp.CORRECT, p.getString(CORRECT, CORRECTS[0]));
	}

	/** What the end of the word will write instead of `w`, or null. */
	private String correction(String before, String w) {
		return w.isEmpty() || !corrects().equals(CORRECTS[0]) ? null : mended(before);
	}

	private boolean correct(String before, String ch) {
		if (ENDS.indexOf(ch) < 0) return false;
		String w = doubtful(before),
			good = correction(before, w);
		if (good == null) return false;
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = good + ch;
		e.restore = w + ch;
		// The application underlines it for a while, when its field can.
		android.text.SpannableString marked = new android.text.SpannableString(e.insert);
		marked.setSpan(
			new android.text.style.SuggestionSpan(
				this,
				new String[] { w },
				android.text.style.SuggestionSpan.FLAG_AUTO_CORRECTION
			),
			0,
			good.length(),
			android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
		);
		put(w.length(), marked);
		view.aims.mended(w, good, view.placed(), layout);
		if (studies()) learn(before.substring(0, before.length() - w.length()) + good);
		last = corrected = e;
		mended.put(good, w);
		lastAt = SystemClock.uptimeMillis();
		return true;
	}

	/** Remembers the word that ends a text. */
	private void learn(String before) {
		learned().typed(before);
		String w = Learned.last(before);
		String start = before.substring(0, before.length() - w.length());
		if (learned().takes(w) && (words.starts(start) || w.equals(Hotstrings.lower(w)))) words.learn(start, w);
	}

	/** Keeps a word as it was typed, and lets it be learned. */
	private void refuse(String w) {
		refused.add(w);
		if (!studies()) return;
		learned().keep(w);
		words.keep(w);
	}

	/** Offers what the word will become, and what keeps it as typed; or only what it could be. */
	private void corrections(List<Tip> l) {
		String how = corrects(),
			b = before();
		if (how.equals(CORRECTS[2]) || !usable(learnedWords)) return;
		final String w = doubtful(b),
			good = w.isEmpty() ? null : mended(b);
		if (good == null) return;
		Tip t = new Tip("", good, null) {
			public void run() {
				take(w.length(), good);
			}
		};
		t.sure = how.equals(CORRECTS[0]);
		l.add(t);
		if (t.sure) l.add(
			new Tip("", "« " + w + " »", null) {
				public void run() {
					refuse(w);
					take(0, "");
				}
			}
		);
	}

	/** Ends the word with the first learned suggestion, when the user chose this key for it. */
	private boolean accept(String before, String ch) {
		String how = Store.prefs(this).getString(Learned.TAKE, Learned.TAKES[0]);
		if (!(how.equals("star") && ch.equals(Hotstrings.MAGIC)) && !(how.equals("space") && ch.equals(" "))) return false;
		String w = Learned.last(before);
		List<String> l = learned().suggest(w, 1);
		if (l.isEmpty() || (how.equals("space") && known(w))) return false;
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = l.get(0) + (ch.equals(" ") ? ch : "");
		e.restore = w + (ch.equals(" ") ? ch : "");
		put(w.length(), e.insert);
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
		put(remove, Store.prefs(this).getBoolean("tipSpace", true) ? text + " " : text);
		done();
	}

	/** Reads the dictionaries again, for the languages the user chose. */
	private void words() {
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

	/** Whether the application takes an image straight into its field. */
	private boolean image(String mime) {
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
					if (here == visit) give(f, mime, direct, "Capture d’écran", "Capture copiée : colle-la dans le champ");
				}

				public void lost() {
					if (here == visit) said("Capture illisible");
				}
			}
		);
		done();
	}

	/** Puts a screenshot in the field when the application takes it there, else in the clipboard. */
	private void give(java.io.File f, String mime, boolean direct, String name, String copied) {
		android.net.Uri u = Partage.uri(this, f);
		android.content.ClipDescription d = new android.content.ClipDescription(name, new String[] { mime });
		InputConnection c = getCurrentInputConnection();
		if (
			direct &&
			c != null &&
			c.commitContent(
				new android.view.inputmethod.InputContentInfo(u, d),
				InputConnection.INPUT_CONTENT_GRANT_READ_URI_PERMISSION,
				null
			)
		) {
			done();
			return;
		}
		((android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(
			new android.content.ClipData(d, new android.content.ClipData.Item(u))
		);
		said(copied);
	}

	@Override
	public void picture(Clips.Clip k) {
		closeList();
		last = null;
		give(clips.picture(k), k.mime, image(k.mime), "Capture d’écran", "Capture copiée : colle-la dans le champ");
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
	public void onFinishInput() {
		super.onFinishInput();
		// With a physical keyboard alone, the view that saves them never opens.
		if (learnedWords.isDone()) learned().save();
		// What is copied from now on comes from no field.
		app = "";
		visit++;
		secret = false;
		learns = true;
	}

	@Override
	public void clips() {
		if (locked) {
			said("Déverrouille le téléphone pour voir les textes copiés");
			return;
		}
		view.stop();
		closeList();
		clips.tidy();
		list = new ClipPage(this, clips, this, view.colors, view.getWidth());
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.getHeight()));
	}

	@Override
	public void paste(String t) {
		last = null;
		closeList();
		put(0, t);
		done();
	}

	@Override
	public void voice() {
		if (secret && !dictee.on()) {
			said("La dictée est coupée dans les mots de passe");
			return;
		}
		closeList();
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
		if (!hearing) remember(History.OTHER);
		hearing = !end;
		if (!end) {
			c.setComposingText(lead(t), 1);
			return;
		}
		if (t.isEmpty()) c.finishComposingText();
		else c.commitText(lead(t), 1);
		view.listening = false;
		done();
	}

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

	private boolean led;

	/** A space before what was heard when it follows a word. */
	private String lead(String t) {
		InputConnection c = getCurrentInputConnection();
		if (!led) {
			CharSequence b = c.getTextBeforeCursor(1, 0);
			space = b != null && b.length() > 0 && !Character.isWhitespace(b.charAt(0)) ? " " : "";
		}
		led = view.listening && dictee.on();
		return t.isEmpty() ? "" : space + t;
	}

	private String space = "";

	@Override
	public void said(String message) {
		notice = message;
		toFix = false;
		if (message.isEmpty() || !dictee.on()) {
			view.listening = false;
			led = false;
		}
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

	private void auto() {
		// A Shift the user pressed waits for its letter, wherever the cursor goes.
		if (view.shift == 2 || view.held() || view.dead != null || view.kept()) return;
		InputConnection c = connection();
		EditorInfo a = getCurrentInputEditorInfo();
		boolean up =
			c != null &&
			a != null &&
			!secret &&
			typing == null &&
			!mailField &&
			!siteField &&
			a.inputType != 0 &&
			Store.prefs(this).getBoolean("caps", true) &&
			c.getCursorCapsMode(a.inputType) != 0;
		view.shift = up ? 1 : 0;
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
		list = new Chooser(
			this,
			new Chooser.Host() {
				public void chosen(String id) {
					closeList();
					Store.choose(Clavier.this, id);
				}

				public Runnable search() {
					return new Runnable() {
						public void run() {
							closeList();
							requestHideSelf(0);
							startActivity(
								new Intent(Clavier.this, Reglages.class)
									.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
									.putExtra(Reglages.CHOOSE, true)
							);
						}
					};
				}
			},
			view.colors.back,
			view.colors.special,
			view.colors.contrastOnBack(),
			Palette.readable(view.colors.accent, view.colors.back, Palette.TEXT)
		);
		over();
	}

	private void over() {
		FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(
			ViewGroup.LayoutParams.MATCH_PARENT,
			view.getHeight() - (int) view.bar
		);
		p.topMargin = (int) view.bar;
		frame.addView(list, p);
	}

	@Override
	public void emojis() {
		view.stop();
		closeList();
		list = new Emojis(this, this, view.colors, view.getWidth(), learns && !secret);
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.getHeight()));
	}

	/** The page of GIFs, on the words just written, which wait there for a touch; a private field gives none. */
	private void gifs() {
		if (locked || !Web.on(Store.prefs(this))) return;
		String words = secret || !learns || !plain ? "" : Web.asked(before());
		view.stop();
		closeList();
		list = new Gifs(this, this, view.colors, view.getWidth(), words);
		frame.addView(list, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, view.getHeight()));
	}

	@Override
	public void picture(byte[] b) {
		String mime = Web.mime(b);
		try {
			java.io.File f = Web.ready(this, b);
			close();
			give(f, mime, image(mime), "Image", "Image copiée : colle-la dans le champ");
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
		int above = s == null ? 0 : ((Page) list).height();
		frame.above = Math.max(0, above - (int) view.bar);
		list.getLayoutParams().height = s == null ? view.getHeight() : above;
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
			list = null;
			typing = null;
			frame.above = 0;
		}
	}

	// ----- A physical keyboard, Bluetooth or USB: the same layout, by the place of the keys -----

	private static final String[] SCAN = new String[128];

	static {
		String[] s = (
			"2 Digit1 3 Digit2 4 Digit3 5 Digit4 6 Digit5 7 Digit6 8 Digit7 9 Digit8 10 Digit9 11 Digit0 12 Minus 13 Equal 16 KeyQ 17 KeyW 18 KeyE 19 KeyR 20 KeyT 21 KeyY 22 KeyU 23 KeyI 24 KeyO 25 KeyP " +
			"26 BracketLeft 27 BracketRight 30 KeyA 31 KeyS 32 KeyD 33 KeyF 34 KeyG 35 KeyH 36 KeyJ 37 KeyK 38 KeyL 39 Semicolon 40 Quote 41 Backquote 43 Backslash 44 KeyZ 45 KeyX 46 KeyC 47 KeyV 48 KeyB 49 KeyN 50 KeyM " +
			"51 Comma 52 Period 53 Slash 57 Space 86 IntlBackslash"
		).split(" ");
		for (int i = 0; i < s.length; i += 2) SCAN[Integer.parseInt(s[i])] = s[i + 1];
	}

	@Override
	public boolean onKeyDown(int code, KeyEvent e) {
		if (
			e.getScanCode() == 0 ||
			getCurrentInputConnection() == null ||
			getCurrentInputEditorInfo() == null ||
			getCurrentInputEditorInfo().inputType == 0 ||
			!Store.prefs(this).getBoolean("physical", true)
		) return super.onKeyDown(code, e);
		load();
		if (view == null) {
			view = new KeyboardView(this, this);
			view.setLayout(layout);
		}
		boolean altgr = (e.getMetaState() & KeyEvent.META_ALT_RIGHT_ON) != 0;
		if (
			e.isMetaPressed() || (e.getMetaState() & KeyEvent.META_ALT_LEFT_ON) != 0 || (e.isCtrlPressed() && !altgr)
		) return super.onKeyDown(code, e);
		if (code == KeyEvent.KEYCODE_DEL && last != null) {
			back();
			return true;
		}
		int n = e.getScanCode();
		String key = n < SCAN.length ? SCAN[n] : null;
		if (key == null) return super.onKeyDown(code, e);
		String v = layout.at(key, (e.isShiftPressed() ? 1 : 0) + (altgr ? 2 : 0));
		if (v != null && e.isCapsLockOn() && !e.isShiftPressed() && Layout.letter(v)) v = Layout.isDead(v)
			? v
			: Hotstrings.upper(v);
		if (v == null) {
			if (!key.equals("Space")) return true;
			v = " ";
		}
		value(v);
		return true;
	}
}

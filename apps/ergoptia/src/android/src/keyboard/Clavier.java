package keyboard;

import android.content.Intent;
import android.content.SharedPreferences;
import android.inputmethodservice.InputMethodService;
import android.os.SystemClock;
import android.text.InputType;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.widget.AdapterView;
import android.widget.FrameLayout;
import android.widget.ListView;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** The keyboard Android shows in every application. */
public class Clavier
	extends InputMethodService
	implements
		KeyboardView.Host,
		Emojis.Host,
		ClipPage.Host,
		Captures.Host,
		Dictee.Host,
		Lecture.Host,
		SharedPreferences.OnSharedPreferenceChangeListener
{

	private static final int UNDO_MS = 6000;
	private KeyboardView view;
	private Fond fond;
	private FrameLayout frame;
	private View list;
	private Layout layout;
	private Hotstrings hot;
	private boolean secret,
		dirty = true;
	private Hotstrings.Edit last;
	private long lastAt;
	private Captures captures;
	private Clips clips;
	private Learned learned;
	private Dictee dictee;
	private Lecture lecture;
	private volatile Words[] words = new Words[0];
	private String notice = "";

	@Override
	public void onCreate() {
		setTheme(R.style.App);
		super.onCreate();
		captures = new Captures(this, this);
		clips = new Clips(this);
		learned = new Learned(this);
		dictee = new Dictee(this, this);
		lecture = new Lecture(this, this);
		words();
		Store.prefs(this).registerOnSharedPreferenceChangeListener(this);
	}

	@Override
	public void onDestroy() {
		captures.stop();
		clips.stop();
		dictee.stop();
		lecture.stop();
		Store.prefs(this).unregisterOnSharedPreferenceChangeListener(this);
		super.onDestroy();
	}

	@Override
	public void onSharedPreferenceChanged(SharedPreferences p, String key) {
		if (!"last".equals(key) && !"lastEmoji".equals(key) && !"captureSeen".equals(key)) {
			if (key != null && key.startsWith("words")) words();
			if ("clipDays".equals(key)) clips.save();
			if (LEARNED.equals(key)) learned = new Learned(this);
			if (
				key == null || key.equals("layout") || key.equals("mine") || key.startsWith("own_") || key.startsWith("family_")
			) dirty = true;
			if (view != null && isInputViewShown()) refresh();
		}
	}

	private void load() {
		if (dirty || layout == null) {
			layout = Store.layout(this);
			hot = Store.hotstrings(this);
			dirty = false;
			// A layout for another language: its words are unknown here, so nothing may be called a mistake.
			knownWords = Store.known(this);
			if (view != null) view.setLayout(layout);
		}
	}

	private void refresh() {
		load();
		view.requestLayout();
		view.rebuild();
		fond.refresh(view.colors.back);
		if (corrector != null) corrector.near = view.neighbours();
		auto();
		tips();
		view.invalidate();
	}

	@Override
	public View onCreateInputView() {
		frame = new Frame(this);
		view = new KeyboardView(this, this);
		list = null;
		fond = new Fond(this);
		frame.addView(
			fond,
			new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
		);
		frame.addView(
			view,
			new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
		);
		load();
		view.setLayout(layout);
		return frame;
	}

	@Override
	public boolean onEvaluateFullscreenMode() {
		return false;
	}

	@Override
	public void onStartInput(EditorInfo a, boolean restarting) {
		super.onStartInput(a, restarting);
		remember();
		last = null;
		mails = Store.prefs(this).getBoolean(Mails.ON, true);
		mailField = mails && Mails.field(a);
		siteField = Mails.site(a);
		plain = !siteField && !mailField && (a.inputType & InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) == 0;
		refused.clear();
		learns = (a.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) == 0;
		int c = a.inputType & InputType.TYPE_MASK_CLASS,
			v = a.inputType & InputType.TYPE_MASK_VARIATION;
		secret =
			(c == InputType.TYPE_CLASS_TEXT &&
				(v == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
					v == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) ||
			(c == InputType.TYPE_CLASS_NUMBER && v == InputType.TYPE_NUMBER_VARIATION_PASSWORD);
		if (view != null) view.dead = null;
	}

	@Override
	public void onStartInputView(EditorInfo a, boolean restarting) {
		super.onStartInputView(a, restarting);
		closeList();
		view.stop();
		view.shift = view.alt = 0;
		view.byHand = false;
		refresh();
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
	/** Whether this field takes ordinary sentences, that may be corrected. */
	private boolean plain;
	private String token = "";

	/** Changed by the settings when they rewrote the learned words. */
	static final String LEARNED = "learnedAt";

	/** Counts the word that `ch` ends. */
	private void count(String before, String ch) {
		if (!learns || before.isEmpty() || !Character.isLetter(before.codePointBefore(before.length()))) return;
		int c = ch.codePointAt(0);
		if (!Character.isLetterOrDigit(c) && "'’-_@★".indexOf(c) < 0) learned.typed(before);
	}

	/** Keeps the address just finished. */
	private void remember() {
		if (learns && !secret) Mails.learn(Store.prefs(this), token);
		token = "";
	}

	@Override
	public void onFinishInputView(boolean end) {
		super.onFinishInputView(end);
		remember();
		learned.save();
		captures.stop();
		if (dictee.on()) dictee.stop();
		view.listening = false;
		notice = "";
		if (view != null) view.stop();
		if (fond != null) fond.live(false);
	}

	@Override
	public void onUpdateSelection(int os, int oe, int s, int e, int cs, int ce) {
		super.onUpdateSelection(os, oe, s, e, cs, ce);
		if (view != null && isInputViewShown()) {
			auto();
			tips();
			view.invalidate();
		}
	}

	// ----- Text -----

	private String before() {
		InputConnection c = getCurrentInputConnection();
		CharSequence s = c == null ? null : c.getTextBeforeCursor(80, 0);
		String t = s == null ? "" : s.toString();
		return t.substring(t.lastIndexOf('\n') + 1);
	}

	private void put(int remove, String text) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		c.beginBatchEdit();
		if (remove > 0) c.deleteSurroundingText(remove, 0);
		c.commitText(text, 1);
		c.endBatchEdit();
	}

	/** Types one character through the hotstrings. True when it has been written. */
	private boolean type(String ch) {
		if (!secret && mails && !ch.equals(Hotstrings.MAGIC)) {
			String w = current();
			if (mailField && ch.equals(" ")) return true; // An address has none.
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
			Hotstrings.Edit e = hot.match(b, ch);
			if (e == null && accept(b, ch)) return true;
			if (e == null && correct(b, ch)) return true;
			if (e == null) count(b, ch);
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
	public void value(String v) {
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
		for (int i = 0; i < v.length(); ) {
			int n = Character.charCount(v.codePointAt(i));
			type(v.substring(i, i + n));
			i += n;
		}
		done();
	}

	private void done() {
		view.used();
		auto();
		tips();
		view.invalidate();
	}

	@Override
	public void enter() {
		EditorInfo a = getCurrentInputEditorInfo();
		int act = a == null ? 0 : a.imeOptions & EditorInfo.IME_MASK_ACTION;
		boolean multi = a != null && (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0,
			no = a == null || (a.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0;
		remember();
		if (!secret && !mailField && current().indexOf('@') < 0) {
			Hotstrings.Edit e = hot.match(before(), "\n");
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
		done();
	}

	@Override
	public void back() {
		if (
			last != null &&
			Store.prefs(this).getBoolean("undo", true) &&
			SystemClock.uptimeMillis() - lastAt < UNDO_MS &&
			before().endsWith(last.insert.substring(last.insert.lastIndexOf('\n') + 1))
		) {
			put(last.insert.length(), last.restore);
			if (last == corrected) refuse(Words.tail(last.restore.substring(0, last.restore.length() - 1)));
			last = null;
		} else {
			last = null;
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
			sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
			done();
			return;
		}
		while (i > 0 && Character.isWhitespace(b.charAt(i - 1))) i--;
		int end = i;
		while (i > 0 && Character.isLetterOrDigit(b.codePointBefore(i))) i -= Character.charCount(b.codePointBefore(i));
		if (i == end) while (
				i > 0 && !Character.isLetterOrDigit(b.codePointBefore(i)) && !Character.isWhitespace(b.charAt(i - 1))
			)
			i -= Character.charCount(b.codePointBefore(i));
		put(b.length() - i, "");
		done();
	}

	@Override
	public void move(int by) {
		last = null;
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
		else if (i == 8) emojis();
		else if (i == 4) clips();
		else if (i == 5) speak();
		else if (i == 6) voice();
		else c.performContextMenuAction(
			new int[] { android.R.id.undo, android.R.id.selectAll, android.R.id.copy, android.R.id.paste }[i]
		);
	}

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
		if (a.equals("back")) back();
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
		else if (a.equals("hands")) {
			SharedPreferences p = Store.prefs(this);
			(Mode.now(p, true) == Mode.WHOLE ? Mode.SPLIT : Mode.WHOLE).use(p);
		} else if (a.equals("delete")) {
			last = null;
			sendDownUpKeyEvents(KeyEvent.KEYCODE_FORWARD_DEL);
			done();
		} else if (a.equals("deleteword")) after();
		else if (a.equals("lineup") || a.equals("linedown")) {
			last = null;
			sendDownUpKeyEvents(a.equals("lineup") ? KeyEvent.KEYCODE_DPAD_UP : KeyEvent.KEYCODE_DPAD_DOWN);
		} else if (a.equals("newline")) {
			last = null;
			c.commitText("\n", 1);
			done();
		} else if (a.equals("backtab")) go(KeyEvent.KEYCODE_TAB, SHIFTED);
		else if (a.equals("selectleft")) go(KeyEvent.KEYCODE_DPAD_LEFT, SHIFTED);
		else if (a.equals("selectright")) go(KeyEvent.KEYCODE_DPAD_RIGHT, SHIFTED);
		else if (a.equals("selectup")) go(KeyEvent.KEYCODE_DPAD_UP, SHIFTED);
		else if (a.equals("selectdown")) go(KeyEvent.KEYCODE_DPAD_DOWN, SHIFTED);
		else if (a.equals("redo")) {
			last = null;
			c.performContextMenuAction(android.R.id.redo);
		} else if (a.equals("cut")) {
			last = null;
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

	/** Removes the word after the cursor, with the spaces before it. */
	private void after() {
		last = null;
		InputConnection c = getCurrentInputConnection();
		CharSequence t = c.getTextAfterCursor(80, 0);
		String s = t == null ? "" : t.toString();
		int i = 0;
		while (i < s.length() && Character.isWhitespace(s.charAt(i)) && s.charAt(i) != '\n') i++;
		int from = i;
		while (i < s.length() && Character.isLetterOrDigit(s.codePointAt(i))) i += Character.charCount(s.codePointAt(i));
		if (i == from && i < s.length()) i += Character.charCount(s.codePointAt(i));
		if (i > 0) c.deleteSurroundingText(0, i);
		done();
	}

	private void go(int key, int meta) {
		last = null;
		long t = SystemClock.uptimeMillis();
		InputConnection c = getCurrentInputConnection();
		c.sendKeyEvent(new KeyEvent(t, t, KeyEvent.ACTION_DOWN, key, 0, meta));
		c.sendKeyEvent(new KeyEvent(t, t, KeyEvent.ACTION_UP, key, 0, meta));
	}

	@Override
	public void edit(String code) {}

	@Override
	public void tab() {
		last = null;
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
		List<Tip> l = new ArrayList<Tip>();
		view.tips = l;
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
		if (captures.picture != null) {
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
		if (secret) return;
		final String w = current();
		token = w;
		expect(Words.tail(w));
		final String copied = clips.fresh();
		if (w.isEmpty() && copied != null) l.add(
			new Tip(Icons.CLIPS, copied.trim().replaceAll("\\s+", " "), null) {
				public void run() {
					clips.used();
					paste(copied);
				}
			}
		);
		int most = Store.prefs(this).getInt("tips", 3);
		if (most == 0) return;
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
		for (Hotstrings.Entry e : hot.suggest(w, most)) {
			final String text = Hotstrings.cased(e, w);
			l.add(
				new Tip(Hotstrings.shown(e, w), text, null) {
					public void run() {
						take(w.length(), text);
					}
				}
			);
		}
		final String t = Words.tail(w);
		for (final String s : learned.suggest(Learned.last(w), most))
			l.add(
				new Tip("", s, null) {
					public void run() {
						take(Learned.last(w).length(), s);
					}
				}
			);
		if (w.isEmpty()) for (final String s : learned.next(before(), most))
			l.add(
				new Tip("", s, null) {
					public void run() {
						take(0, s);
					}
				}
			);
		Words[] lists = words;
		int first = l.size();
		for (Words x : lists)
			for (final String s : x.suggest(t, lists.length > 1 ? (most + 1) / 2 : most))
				if (!offered(l, s)) l.add(
					new Tip("", s, null) {
						public void run() {
							take(t.length(), s);
						}
					}
				);
		// The word that Space will write is always in sight, after the likeliest end of the one being typed.
		List<Tip> fixed = new ArrayList<Tip>();
		corrections(fixed, most);
		for (Tip x : l)
			for (int i = fixed.size() - 1; i >= 0; i--) if (fixed.get(i).label.equals(x.label)) x.sure |= fixed
				.remove(i)
				.sure;
		l.addAll(Math.min(l.size(), first + 1), fixed);
	}

	private static boolean offered(List<Tip> l, String s) {
		for (Tip t : l) if (t.label.equals(s)) return true;
		return false;
	}

	// ----- Correction -----

	/** Whether Space and punctuation correct, or the bar only offers, or neither. */
	static final String CORRECT = "correct";
	static final String[] CORRECTS = { "auto", "offer", "off" },
		CORRECT_NAMES = { "Corriger à la fin du mot", "Proposer seulement", "Ne rien corriger" };
	/** What ends a word to correct; an apostrophe joins it to the next one, and an at sign makes an address. */
	private static final String ENDS = " .,;:!?…)»\u00a0\u202f";
	private volatile Corrector corrector;
	/** The books that correct, and those that say a word exists. */
	private volatile List<Corrector.Book> books = new ArrayList<Corrector.Book>(),
		guards = new ArrayList<Corrector.Book>();
	/** The words given back by Backspace in this field: never corrected twice. */
	private final java.util.Set<String> refused = new java.util.HashSet<String>();
	private Hotstrings.Edit corrected;
	private boolean knownWords;

	/** The end of the text that may be corrected, or an empty word. */
	private String doubtful(String before) {
		String w = Words.tail(before);
		if (corrector == null || !knownWords || !plain || w.isEmpty() || refused.contains(w) || learned.owns(w)) return "";
		int at = before.length() - w.length();
		// Part of a code, of an address or of a path: not a word.
		if (
			at > 0 &&
			!Character.isWhitespace(before.charAt(at - 1)) &&
			"'’-(«“\"\u00a0\u202f".indexOf(before.charAt(at - 1)) < 0
		) return "";
		return w;
	}

	/** Whether a capital inside a sentence makes it a name, that is offered but never changed. */
	private static boolean name(String before, String w) {
		if (!Character.isUpperCase(w.charAt(0)) || (w.length() > 1 && w.equals(Hotstrings.upper(w)))) return false;
		String b = before.substring(0, before.length() - w.length()).trim();
		return !b.isEmpty() && ".!?…:«".indexOf(b.charAt(b.length() - 1)) < 0;
	}

	/** What the end of the word will write instead of `w`, or null. */
	private String correction(String before, String w) {
		if (w.isEmpty() || name(before, w)) return null;
		if (!Store.prefs(this).getString(CORRECT, CORRECTS[0]).equals(CORRECTS[0])) return null;
		String good = corrector.correct(w, books, guards).output;
		// A word left before its end is not a longer way to write a shorter one.
		return good != null && good.length() < w.length() && begun(w) ? null : good;
	}

	/** Whether a frequent word begins this way. */
	private boolean begun(String w) {
		for (Words x : words) if (!x.suggest(w, 1).isEmpty()) return true;
		return false;
	}

	private boolean correct(String before, String ch) {
		if (ENDS.indexOf(ch) < 0) return false;
		String w = doubtful(before),
			good = correction(before, w);
		if (good == null) return false;
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = good + ch;
		e.restore = w + ch;
		put(w.length(), e.insert);
		if (learns) learned.typed(before.substring(0, before.length() - w.length()) + good);
		last = corrected = e;
		lastAt = SystemClock.uptimeMillis();
		return true;
	}

	/** Keeps a word as it was typed, and lets it be learned. */
	private void refuse(String w) {
		refused.add(w);
		if (learns) learned.typed(w);
	}

	/** Offers what the word will become, what keeps it as typed, or the nearest words when none is sure. */
	private void corrections(List<Tip> l, int most) {
		if (Store.prefs(this).getString(CORRECT, CORRECTS[0]).equals(CORRECTS[2])) return;
		String b = before();
		final String w = doubtful(b);
		if (w.isEmpty()) return;
		final String good = correction(b, w);
		if (good == null) {
			for (final String s : corrector.near(w, books, guards, most)) l.add(replace(w, s));
			return;
		}
		Tip t = replace(w, good);
		t.sure = true;
		l.add(t);
		l.add(
			new Tip("", "« " + w + " »", null) {
				public void run() {
					refuse(w);
					take(0, "");
				}
			}
		);
	}

	private Tip replace(final String w, final String by) {
		return new Tip("", by, null) {
			public void run() {
				take(w.length(), by);
			}
		};
	}

	/** Tells the keys which letters the words of the user's languages expect. */
	private void expect(String t) {
		Words[] lists = words;
		for (Words x : lists)
			for (Map.Entry<Character, Float> e : x.next(t).entrySet()) {
				Float had = view.likely.get(e.getKey());
				view.likely.put(e.getKey(), (had == null ? 0 : had) + e.getValue() / lists.length);
			}
	}

	/** Ends the word with the first learned suggestion, when the user chose this key for it. */
	private boolean accept(String before, String ch) {
		String how = Store.prefs(this).getString(Learned.TAKE, Learned.TAKES[0]);
		if (!(how.equals("star") && ch.equals(Hotstrings.MAGIC)) && !(how.equals("space") && ch.equals(" "))) return false;
		String w = Learned.last(before);
		List<String> l = learned.suggest(w, 1);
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
		if (learned.known().contains(Hotstrings.lower(w)) || learned.known().contains(w)) return true;
		for (Words x : words) if (x.has(w)) return true;
		return false;
	}

	private void take(int remove, String text) {
		last = null;
		String b = before();
		if (learns && b.length() >= remove) learned.typed(b.substring(0, b.length() - remove) + text);
		put(remove, Store.prefs(this).getBoolean("tipSpace", true) ? text + " " : text);
		done();
	}

	private void words() {
		new Thread("words") {
			@Override
			public void run() {
				List<Words> l = new ArrayList<Words>();
				List<Corrector.Book> from = new ArrayList<Corrector.Book>(),
					every = new ArrayList<Corrector.Book>();
				String[][] all = {
					{ "fr", "1" },
					{ "en", "" },
				};
				for (String[] g : all)
					try {
						String often = Store.asset(Clavier.this, "words/" + g[0] + ".txt");
						boolean on = Store.prefs(Clavier.this).getBoolean("words_" + g[0], !g[1].isEmpty());
						if (on) l.add(new Words(g[0], often));
						Corrector.Book b = new Corrector.Book(g[0], often, Store.asset(Clavier.this, "words/" + g[0] + "-all.txt"));
						every.add(b);
						if (on) from.add(b);
					} catch (java.io.IOException e) {
						throw new IllegalStateException("words", e);
					}
				words = l.toArray(new Words[0]);
				books = from;
				guards = every;
				try {
					Corrector c = new Corrector(
						Store.asset(Clavier.this, "words/charset.txt"),
						new org.json.JSONObject(Store.asset(Clavier.this, "words/correction.json"))
					);
					corrector = c;
					new android.os.Handler(getMainLooper()).post(
						new Runnable() {
							public void run() {
								if (view != null) corrector.near = view.neighbours();
							}
						}
					);
				} catch (java.io.IOException e) {
					throw new IllegalStateException("correction", e);
				} catch (org.json.JSONException e) {
					throw new IllegalStateException("correction", e);
				}
			}
		}.start();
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

	private void capture(boolean direct) {
		try {
			android.net.Uri u = captures.copy();
			android.content.ClipDescription d = new android.content.ClipDescription("Capture d’écran", new String[] {
				captures.mime,
			});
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
				captures.done();
				done();
				return;
			}
			((android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(
				new android.content.ClipData(d, new android.content.ClipData.Item(u))
			);
			captures.done();
			said("Capture copiée : colle-la dans le champ");
		} catch (java.io.IOException e) {
			captures.done();
			said("Capture illisible");
		}
	}

	@Override
	public void clips() {
		view.stop();
		closeList();
		list = new ClipPage(this, clips, this, view.colors);
		over();
	}

	@Override
	public void paste(String t) {
		last = null;
		put(0, t);
		closeList();
		done();
	}

	@Override
	public void voice() {
		closeList();
		dictee.toggle();
		view.listening = dictee.on();
		view.invalidate();
	}

	@Override
	public void heard(String t, boolean end) {
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		last = null;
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
		InputConnection c = getCurrentInputConnection();
		EditorInfo a = getCurrentInputEditorInfo();
		boolean up =
			c != null &&
			a != null &&
			!secret &&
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
		list = new Emojis(this, this, view.colors.back, view.colors.contrastOnBack());
		over();
	}

	@Override
	public void emoji(String e) {
		last = null;
		put(0, e);
	}

	@Override
	public void close() {
		closeList();
		done();
	} // Emojis and copied texts

	@Override
	public void erase() {
		back();
	}

	/** Everything has the height of the keys, or a background would fill the screen. */
	static final class Frame extends FrameLayout {

		Frame(android.content.Context c) {
			super(c);
		}

		@Override
		protected void onMeasure(int w, int h) {
			View keys = getChildAt(1);
			keys.measure(w, h);
			super.onMeasure(w, MeasureSpec.makeMeasureSpec(keys.getMeasuredHeight(), MeasureSpec.EXACTLY));
		}
	}

	private void closeList() {
		if (list != null) {
			frame.removeView(list);
			list = null;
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

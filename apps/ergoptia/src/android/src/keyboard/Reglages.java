package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.inputmethod.InputMethodInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;

/** The page of the app: a menu whose every line opens its own page; both stand side by side on a wide screen. */
public final class Reglages
	extends Activity
	implements SharedPreferences.OnSharedPreferenceChangeListener, KeyboardView.Paged, SharedPages.Slots
{

	static final int MENU = -1,
		LAYOUTS = 0,
		SHAPE = 1,
		ROW = 2,
		CENTER = 3,
		BAR = 4,
		SIZE = 5,
		THEME = 6,
		STYLE = 7,
		TYPING = 8,
		GESTURES = 9,
		LAYERS = 10,
		HOTSTRINGS = 11,
		SUGGESTIONS = 12,
		CLIPS = 13,
		VOICE = 14,
		BACKUP = 15,
		PRIVACY = 16,
		PAD = 17,
		GIFS = 18,
		APPS = 19,
		WORDS = 20,
		HELD = 21,
		PHYSICAL = 22,
		STATS = 23,
		WORKFLOWS = 24;
	static final String[] PAGES = {
		"Disposition",
		"Format et rangées",
		"Rangée du bas",
		"Centre et bord",
		"Barre du haut",
		"Taille et place",
		"Thème et fond",
		"Style des touches",
		"Frappe",
		"Gestes",
		"Touches selon la couche",
		"Hotstrings",
		"Suggestions",
		"Presse-papiers et captures",
		"Dictée et lecture",
		"Sauvegarde",
		"Vie privée et version",
		"Pavé numérique",
		"GIF et mèmes",
		"Selon l’application",
		"Mots appris",
		"Appui long",
		"Clavier physique",
		"Statistiques de frappe",
		Shared.Workflows.TITLE,
	};
	private static final String[] PAGE_ICONS = {
		Icons.GLOBE,
		Icons.GRID,
		Icons.LOW,
		Icons.MIDDLE,
		Icons.TOP,
		Icons.SIZE,
		Icons.COLORS,
		Icons.TYPE,
		Icons.SHIFT,
		Icons.MOVES,
		Icons.LAYERS,
		Icons.BOLT,
		Icons.SPARK,
		Icons.CLIPS,
		Icons.VOICE,
		Icons.SAVE,
		Icons.LOCK,
		Icons.DIALS,
		Icons.GIF,
		Icons.CARDS,
		Icons.BOOK,
		Icons.CORNER,
		Icons.KEYS,
		Icons.CHART,
		Icons.BOLT,
	};
	/** The width of the menu beside a page, and of the readable column, in dp. */
	private static final int MENU_DP = 300,
		COLUMN_DP = 680;
	private static final int GROUND = 1,
		PHOTOS = 2,
		CONTACTS = 7,
		MICRO = 3,
		LAYOUT = 4,
		EMOJIS = 7,
		PHOTO = 8,
		WALLPAPER = 9;
	private static final String VIDEO = "video";
	private static final long GROUND_MAX = 60L << 20;
	private static final int FILE_MAX = 8 << 20;

	private Ui ui;
	private Dialogues ask;
	private SharedPages settings;
	private SharedPreferences prefs;
	private int page;
	private boolean wide, seen;
	/** The mode whose settings are on screen. */
	private Mode mode;
	private LinearLayout menu, body, header;
	private ScrollView menus, scroll;
	private TextView title;
	private View right;
	private Clavier.Frame frame;
	/** The side of the floating button. */
	private static final int PEEK = 56;
	private KeyboardView picture;
	/** Whether the real keyboard is open, which takes the place of the picture. */
	private boolean typing;
	/** Whether the keyboard is drawn under the settings: hidden until the button at the corner asks for it, then remembered. */
	static final String PREVIEW = "preview";
	private FrameLayout peek;
	/** What the last change of the words or of the whole settings can be taken back with. */
	private UndoBar undo;
	private TryField tried;
	private WordsPage words;
	private SearchBox search;
	private BackupPage backup;
	/** Whether every page shows all its lines from the start. */
	static final String ALL = "allSettings";
	/** The pages whose other lines were asked for. */
	private final java.util.Set<Integer> whole = new java.util.HashSet<Integer>();
	/** The line the search opened, until its page is drawn. */
	private Finder.Aim aim;
	/** Under Android 11, what covers more than this at the bottom is a keyboard. */
	private static final int KEYBOARD_DP = 100;
	private Fond ground;
	private ThemePages looks;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		Known.mend(this);
		prefs = Store.prefs(this);
		ui = new Ui(this);
		ask = new Dialogues(ui);
		settings = new SharedPages(this, ui, again, this);
		wide = getResources().getDisplayMetrics().widthPixels / ui.dp >= Store.WIDE;
		page = b == null ? (wide ? LAYOUTS : MENU) : b.getInt("page");
		if (wide && page == MENU) page = LAYOUTS;
		mode = b == null ? Mode.now(prefs, wide) : Mode.valueOf(b.getString("mode"));
		int all = getResources().getDisplayMetrics().widthPixels,
			left = wide ? ui.px(MENU_DP) : all,
			rest = wide ? all - left : all;
		menu = column(left);
		menus = new ScrollView(this);
		LinearLayout holder = new LinearLayout(this),
			top = column(left);
		holder.setOrientation(LinearLayout.VERTICAL);
		top.setPadding(top.getPaddingLeft(), 0, top.getPaddingRight(), 0);
		holder.addView(top);
		holder.addView(menu);
		menus.addView(holder);
		ui.begin(top);
		TextView name = ui.text(label(), 24, ui.ink, true);
		name.setPadding(ui.px(6), ui.px(18), ui.px(6), ui.px(4));
		ui.put(name);
		search = new SearchBox(ui, searched());
		body = column(rest);
		looks = new ThemePages(ui, Math.min(COLUMN_DP, (int) (rest / ui.dp)), this, dressed);
		if (b != null) looks.kind = b.getString("looks", ""); // local-state: the group of themes in sight
		scroll = new ScrollView(this);
		scroll.addView(body);
		header = new LinearLayout(this);
		header.setGravity(Gravity.CENTER_VERTICAL);
		header.setPadding(ui.px(wide ? 22 : 8), ui.px(8), ui.px(16), 0);
		title = ui.text("", 22, ui.ink, true);
		title.setMinHeight(ui.px(48));
		title.setGravity(Gravity.CENTER_VERTICAL);
		if (!wide) {
			FrameLayout back = new FrameLayout(this);
			back.addView(
				new Ui.Picture(this, Icons.LEFT, ui.ink, ui.px(24)),
				new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
			);
			ui.press(back, 0, ui.px(24));
			back.setContentDescription("Retour au menu");
			Ui.tap(back, go(MENU));
			header.addView(back, new LinearLayout.LayoutParams(ui.px(48), ui.px(48)));
		}
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.leftMargin = ui.px(4);
		header.addView(title, p);
		LinearLayout r = new LinearLayout(this);
		r.setOrientation(LinearLayout.VERTICAL);
		r.addView(header, new LinearLayout.LayoutParams(-1, -2));
		r.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
		right = r;
		LinearLayout panes = new LinearLayout(this);
		panes.addView(menus, new LinearLayout.LayoutParams(left, -1));
		panes.addView(right, new LinearLayout.LayoutParams(rest, -1));
		frame = new Clavier.Frame(this);
		picture = new KeyboardView(this, this);
		ground = new Fond(this, picture);
		picture.preview(mode);
		picture.setLayout(Store.layout(this));
		frame.addView(ground, new ViewGroup.LayoutParams(-1, -1));
		frame.addView(picture, new ViewGroup.LayoutParams(-1, -2));
		LinearLayout root = new LinearLayout(this);
		root.setOrientation(LinearLayout.VERTICAL);
		root.setBackgroundColor(ui.page);
		root.setFitsSystemWindows(true);
		// The window gives its focus to this, not to the field below, which would open the keyboard over the menu.
		root.setFocusableInTouchMode(true);
		root.setDescendantFocusability(ViewGroup.FOCUS_BEFORE_DESCENDANTS);
		peek = new FrameLayout(this);
		peek.addView(
			new Ui.Picture(this, Icons.KEYS, ui.onHot, ui.px(26)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		ui.press(peek, ui.hot, ui.px(PEEK / 2));
		peek.setElevation(ui.px(6));
		Ui.tap(
			peek,
			new Act() {
				void run() {
					prefs.edit().putBoolean(PREVIEW, !prefs.getBoolean(PREVIEW, false)).apply();
					picture();
				}
			}
		);
		undo = new UndoBar(ui);
		tried = new TryField(ui);
		words = new WordsPage(
			ui,
			undo,
			new WordsPage.Host() {
				public void relearn() {
					Reglages.this.relearn();
				}

				public byte[] read(Uri u) throws IOException {
					return Reglages.this.read(u);
				}
			}
		);
		backup = new BackupPage(ui, undo, whole());
		root.addView(panes, new LinearLayout.LayoutParams(-1, 0, 1));
		root.addView(foot(all), new LinearLayout.LayoutParams(-1, -2));
		root.addView(frame, new LinearLayout.LayoutParams(-1, -2));
		root.setOnApplyWindowInsetsListener(
			new View.OnApplyWindowInsetsListener() {
				public WindowInsets onApplyWindowInsets(View v, WindowInsets w) {
					typing =
						android.os.Build.VERSION.SDK_INT >= 30
							? w.isVisible(WindowInsets.Type.ime())
							: w.getSystemWindowInsetBottom() > w.getStableInsetBottom() + ui.px(KEYBOARD_DP);
					picture();
					return v.onApplyWindowInsets(w);
				}
			}
		);
		setContentView(root);
		show(page);
		choose(getIntent());
		backup.tell();
	}

	/** What the page of the backup asks of this one. */
	private BackupPage.Host whole() {
		return new BackupPage.Host() {
			public void again() {
				recreate();
			}

			public byte[] read(Uri u) throws IOException {
				return Reglages.this.read(u);
			}

			public KeyboardView.Host picture() {
				return Reglages.this;
			}

			public Mode mode() {
				return Mode.now(prefs, wide);
			}
		};
	}

	/** What stays at the bottom of every page: what can be taken back, the field to try, and the button of the picture. */
	private View foot(int width) {
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		int side = Math.max(ui.px(12), (width - ui.px(COLUMN_DP)) / 2);
		l.setPadding(side, ui.px(6), side, ui.px(6));
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.bottomMargin = ui.px(6);
		l.addView(undo, p);
		LinearLayout line = new LinearLayout(this);
		line.setGravity(Gravity.CENTER_VERTICAL | Gravity.END);
		line.addView(tried, new LinearLayout.LayoutParams(0, -2, 1));
		p = new LinearLayout.LayoutParams(ui.px(PEEK), ui.px(PEEK));
		p.leftMargin = ui.px(8);
		line.addView(peek, p);
		l.addView(line);
		return l;
	}

	/** Asks, from the keyboard, for the list of layouts and its search. */
	static final String CHOOSE = "choose",
		PAGE = "page";

	private void choose(Intent i) {
		if (i == null) return;
		if (i.hasExtra(PAGE)) {
			// Any application may open this page: a number that is none of ours opens the menu.
			int asked = i.getIntExtra(PAGE, MENU);
			show(asked >= 0 && asked < PAGES.length ? asked : MENU);
			i.removeExtra(PAGE);
		}
		if (!i.getBooleanExtra(CHOOSE, false)) return;
		i.removeExtra(CHOOSE);
		show(LAYOUTS);
		list();
	}

	@Override
	protected void onNewIntent(Intent i) {
		super.onNewIntent(i);
		choose(i);
	}

	private LinearLayout column(int width) {
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		int side = Math.max(ui.px(16), (width - ui.px(COLUMN_DP)) / 2);
		l.setPadding(side, 0, side, ui.px(32));
		return l;
	}

	@Override
	protected void onSaveInstanceState(Bundle b) {
		super.onSaveInstanceState(b);
		b.putInt("page", page);
		b.putString("mode", mode.name());
		b.putString("looks", looks.kind); // local-state: the group of themes in sight
	}

	/** Before Android 13; later versions ask `Back` instead. */
	@Override
	public void onBackPressed() {
		if (inside()) up();
		else super.onBackPressed();
	}

	/** Whether Back stays in the settings, rather than returning to the application before. */
	private boolean inside() {
		return (
			looking() || (page == APPS && only != null) || (page == WORKFLOWS && suite != null) || (!wide && page != MENU)
		);
	}

	/** Whether the search stands in the place of the menu now. */
	private boolean looking() {
		return (wide || page == MENU) && search.on();
	}

	/** One level up: from what the search found to the menu, from one application to all of them, from a page to the menu. */
	private void up() {
		if (looking()) {
			search.clear();
			return;
		}
		boolean one = page == APPS && only != null,
			steps = page == WORKFLOWS && suite != null;
		only = suite = null;
		show(one ? APPS : steps ? WORKFLOWS : MENU);
	}

	private Back back;

	/** Takes the gesture of Back only where it has something to do, so that Android can show where it leads elsewhere. */
	private void takeBack() {
		if (android.os.Build.VERSION.SDK_INT < 33) return;
		if (back == null) back = new Back();
		back.take(inside());
	}

	/** Apart, since older versions do not know this class. */
	private final class Back implements android.window.OnBackInvokedCallback {

		private boolean taken;

		void take(boolean on) {
			if (on == taken) return;
			taken = on;
			if (on) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
				android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
				this
			);
			else getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(this);
		}

		@Override
		public void onBackInvoked() {
			up();
		}
	}

	private String label() {
		return getApplicationInfo().loadLabel(getPackageManager()).toString();
	}

	private Act go(final int i) {
		return new Act() {
			void run() {
				show(i);
			}
		};
	}

	private final Act again = new Act() {
		void run() {
			show(page);
		}
	};

	/** Opens a page. Its content is made again each time, so it always tells the current settings. */
	void show(int i) {
		final boolean same = i == page && body.getChildCount() > 0;
		final int at = scroll.getScrollY();
		boolean both = i == SHAPE || i == ROW || i == CENTER || i == SIZE;
		if (i != APPS) only = null;
		if (i != WORKFLOWS) suite = null;
		if (!same) undo.clear();
		page = i;
		takeBack();
		if (wide || i == MENU) menu();
		menus.setVisibility(wide || i == MENU ? View.VISIBLE : View.GONE);
		right.setVisibility(i == MENU ? View.GONE : View.VISIBLE);
		picture.pad(i == PAD ? sample : null);
		redraw();
		picture();
		if (!both && mode != Mode.now(prefs, wide)) state(Mode.now(prefs, wide));
		if (i == MENU) return;
		body.removeAllViews();
		LanguageFiles.changed = setup;
		EmojiStyle.changed = null;
		ui.begin(body);
		title.setText(PAGES[i]);
		if (android.os.Build.VERSION.SDK_INT >= 28) right.setAccessibilityPaneTitle(PAGES[i]);
		if (both) states();
		settings.whole = prefs.getBoolean(ALL, Shared.Defaults.ALL_SETTINGS) || whole.contains(i);
		settings.left = 0;
		ui.lines = aim;
		content(i);
		ui.lines = null;
		final View target = aim == null ? null : aim.found;
		aim = null;
		if (settings.left > 0) more(i, settings.left);
		scroll.post(
			new Runnable() {
				public void run() {
					if (target == null) scroll.scrollTo(0, same ? at : 0);
					else point(target);
				}
			}
		);
	}

	/** Opens the lines most people never change. */
	private void more(final int i, int left) {
		ui.begin(body);
		ui.button(
			Shared.Texts.SETTINGS_MORE.replace("{count}", String.valueOf(left)),
			false,
			new Act() {
				void run() {
					whole.add(i);
					show(i);
				}
			}
		);
	}

	/** How long a line found stays colored. */
	private static final int POINTED_MS = 2500;

	/** Brings a line in sight and colors it for a moment, for who comes from the search. */
	private void point(final View v) {
		android.graphics.Rect r = new android.graphics.Rect(0, 0, v.getWidth(), v.getHeight());
		// The page may have been drawn again since.
		if (!v.isAttachedToWindow()) return;
		scroll.offsetDescendantRectToMyCoords(v, r);
		scroll.scrollTo(0, Math.max(0, r.top - scroll.getHeight() / 4));
		final android.graphics.drawable.Drawable was = v.getBackground();
		v.setBackground(Ui.shape(ui.soft, ui.px(8)));
		v.postDelayed(
			new Runnable() {
				public void run() {
					v.setBackground(was);
				}
			},
			POINTED_MS
		);
		// A keyboard, a switch and a screen reader go on from this line; a finger never sees that focus.
		v.requestFocus();
	}

	/** What the search asks of the pages. */
	private SearchBox.Host searched() {
		return new SearchBox.Host() {
			public boolean read(Finder into, int i) {
				if (i >= PAGES.length) return false;
				unseen(i, into.reading(i, PAGES[i]));
				return true;
			}

			public String title(int i) {
				return PAGES[i];
			}

			public String icon(int i) {
				return PAGE_ICONS[i];
			}

			public void open(Finder.Line l) {
				ime().hideSoftInputFromWindow(menus.getWindowToken(), 0);
				if (!reached(l)) {
					// It is one of the lines the page keeps for later.
					whole.add(l.page);
					reached(l);
				}
			}

			private boolean reached(Finder.Line l) {
				Finder.Aim to = new Finder.Aim(l);
				aim = to;
				show(l.page);
				return to.found != null;
			}

			public void searching(boolean on) {
				menu.setVisibility(on ? View.GONE : View.VISIBLE);
				takeBack();
			}
		};
	}

	/** Draws a page nobody sees, for the search to read its lines; the one in sight keeps all it holds. */
	private void unseen(int i, Finder.Listener lines) {
		LinearLayout seen = body;
		Runnable changed = LanguageFiles.changed,
			styled = EmojiStyle.changed;
		String one = only;
		WordsPage list = words;
		boolean every = settings.whole;
		body = column(0);
		only = null;
		words = new WordsPage(ui, undo, null);
		ui.begin(body);
		ui.lines = lines;
		settings.whole = true;
		try {
			content(i);
		} finally {
			ui.lines = null;
			settings.whole = every;
			words = list;
			only = one;
			LanguageFiles.changed = changed;
			EmojiStyle.changed = styled;
			body = seen;
			ui.begin(body);
		}
	}

	private void content(int i) {
		switch (i) {
			case LAYOUTS:
				layouts();
				break;
			case SHAPE:
				shape();
				break;
			case ROW:
				row();
				break;
			case CENTER:
				center();
				break;
			case BAR:
				bar();
				break;
			case SIZE:
				size();
				break;
			case THEME:
				theme();
				break;
			case STYLE:
				style();
				break;
			case TYPING:
				typing();
				break;
			case PHYSICAL:
				settings.draw(mode, "physical");
				break;
			case STATS:
				settings.draw(mode, "stats");
				break;
			case GESTURES:
				gestures();
				break;
			case LAYERS:
				layers();
				break;
			case WORKFLOWS:
				new WorkflowsPage(this, ui).draw();
				break;
			case HOTSTRINGS:
				hotstrings();
				break;
			case SUGGESTIONS:
				suggestions();
				break;
			case CLIPS:
				clipboard();
				break;
			case VOICE:
				voices();
				break;
			case BACKUP:
				backup.draw();
				break;
			case APPS:
				apps();
				break;
			case WORDS:
				words.draw();
				break;
			case HELD:
				new HeldPage(ui, again).draw();
				break;
			case GIFS:
				gifs();
				break;
			case PAD:
				pad();
				break;
			default:
				privacy();
				break;
		}
	}

	private void picture() {
		boolean shown = prefs.getBoolean(PREVIEW, false);
		frame.setVisibility(shown && !typing ? View.VISIBLE : View.GONE);
		peek.setVisibility(typing ? View.GONE : View.VISIBLE);
		tried.setVisibility(prefs.getBoolean(TryField.ON, true) ? View.VISIBLE : View.GONE);
		peek.setSelected(shown);
		peek.setContentDescription(shown ? "Masquer l’aperçu du clavier" : "Afficher l’aperçu du clavier");
	}

	private void state(Mode mode) {
		this.mode = mode;
		picture.preview(mode);
		redraw();
	}

	private void redraw() {
		picture.rebuild();
		picture.requestLayout();
		picture.invalidate();
		ground.refresh(picture.colors);
	}

	// ----- The menu -----

	private InputMethodManager ime() {
		return (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
	}

	private void system() {
		startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS));
	}

	private void menu() {
		menu.removeAllViews();
		ui.begin(menu);
		boolean on = false;
		for (InputMethodInfo i : ime().getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
		String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
		boolean mine = on && now != null && now.startsWith(getPackageName() + "/");
		String coming = LanguageRows.coming(this);
		if (!mine || !coming.isEmpty()) {
			ui.card("Mise en route");
		}
		if (!mine) {
			ui.note(
				on ? "✓ Clavier activé. Il reste à le choisir." : "Deux étapes : l’activer dans Android, puis le choisir."
			);
			if (!on) ui.button(
				"1. Activer le clavier",
				true,
				new Act() {
					void run() {
						system();
					}
				}
			);
			else ui.button(
				"2. Choisir le clavier",
				true,
				new Act() {
					void run() {
						ime().showInputMethodPicker();
					}
				}
			);
		}
		setup = null;
		if (!mine || !coming.isEmpty()) languagesToCome(mine);
		if (prefs.getBoolean("captures", Shared.Defaults.CAPTURES) && !Captures.allowed(this)) {
			ui.card("À autoriser");
			ui.link(
				"Proposer les captures d’écran",
				"Une capture récente s’insère alors d’un appui. Dans la fenêtre d’Android, choisir « Toujours tout autoriser »",
				"",
				new Act() {
					void run() {
						requestPermissions(Captures.asked(), PHOTOS);
					}
				}
			);
		}
		ui.menu("Clavier");
		entry(LAYOUTS, Store.layout(this).name);
		entry(
			SHAPE,
			Store.SHAPE_NAMES[Math.max(0, Arrays.asList(Store.SHAPES).indexOf(Mode.now(prefs, wide).shape(prefs)))]
		);
		entry(ROW, "Déplacer, ajouter, créer des boutons");
		Mode set = Mode.now(prefs, wide);
		entry(CENTER, set == Mode.WHOLE ? "En mode deux mains" : Center.name(set.center(prefs)));
		entry(BAR, prefs.getBoolean("bar", Shared.Defaults.BAR) ? "Affichée" : "Masquée");
		entry(SIZE, "Hauteur, largeur, marges");
		entry(THEME, Palette.named(Palette.theme(prefs)));
		entry(
			STYLE,
			KeyboardView.LOOK_NAMES[
				Math.max(0, Arrays.asList(KeyboardView.LOOKS).indexOf(prefs.getString("look", Shared.Defaults.LOOK)))
			]
		);
		int families = 0;
		for (Store.Family f : Store.FAMILIES) if (Store.family(this, f.id)) families++;
		int own = Mine.read(Store.mine(this)).size();
		ui.menu("Écriture");
		entry(TYPING, "Majuscule, appui long, corrections");
		entry(HELD, "Accents et signes, touche par touche");
		entry(
			PHYSICAL,
			!prefs.getBoolean(Clavier.PHYSICAL, Shared.Defaults.PHYSICAL)
				? "Laissé à Android"
				: prefs.getBoolean(Roles.ON, Shared.Defaults.ROLES)
					? "Dispositions, touches à deux rôles"
					: "Bluetooth, USB, étui"
		);
		entry(PAD, prefs.getBoolean(Pad.ON, Shared.Defaults.PAD) ? "Codes, montants, téléphone, dates" : "Désactivé");
		entry(GESTURES, Gestes.any(prefs) ? "À deux et trois doigts" : "Aucun");
		entry(LAYERS, "Avec Majuscule ou AltGr");
		entry(WORKFLOWS, Shared.Workflows.SUMMARY);
		entry(HOTSTRINGS, families + " familles actives, " + own + (own > 1 ? " personnelles" : " personnelle"));
		int apart = 0;
		for (String a : PerApp.seen(prefs)) if (PerApp.set(prefs, a)) apart++;
		entry(
			APPS,
			apart == 0
				? "Une disposition, des aides à part"
				: apart + (apart > 1 ? " applications à part" : " application à part")
		);
		entry(SUGGESTIONS, prefs.getInt("tips", Shared.Defaults.TIPS) == 0 ? "Désactivées" : "Mots et hotstrings");
		entry(WORDS, "Voir, chercher, ajouter, corriger");
		ui.menu("Outils");
		entry(CLIPS, "Historique, dernière capture");
		entry(GIFS, Web.on(prefs) ? "Activés, recherche par Internet" : "Désactivés");
		entry(VOICE, "Écrire en parlant, lire à voix haute");
		entry(
			STATS,
			prefs.getBoolean(Stats.ON, Shared.Defaults.STATS) ? "Vitesse, touches, erreurs, sur cet appareil" : "Désactivées"
		);
		entry(BACKUP, "Profils, exporter, importer, revenir en arrière");
		entry(PRIVACY, internet());
		ui.menu("Android");
		ui.link(
			"Claviers d’Android",
			"",
			"",
			new Act() {
				void run() {
					system();
				}
			}
		);
		LinearLayout last = ui.column();
		last.setPadding(ui.px(16), 0, ui.px(16), 0);
		if (mine) ui.link(
			Shared.Texts.KEYBOARD_NEXT,
			"",
			"",
			new Act() {
				void run() {
					ime().showInputMethodPicker();
				}
			}
		);
		own();
	}

	/** What the application itself shows, whatever the keyboard does. */
	private void own() {
		ui.card("Cette application");
		ui.toggle(
			"Champ d’essai en bas des pages",
			"Écrire dedans montre aussitôt l’effet d’un réglage",
			TryField.ON,
			true,
			new Act() {
				void run() {
					picture();
				}
			}
		);
		ui.toggle(
			"Toujours tous les réglages",
			"Sinon, chaque page montre les plus utiles, puis « Plus de réglages »",
			ALL,
			Shared.Defaults.ALL_SETTINGS
		);
	}

	/** Tells the menu how far the words of the languages are; null when nothing is to come. */
	private Runnable setup;

	/** All that is left to choose for a first start: the layout and the languages, whose words then come by themselves. */
	private void languagesToCome(boolean mine) {
		if (!mine) ui.link(Shared.FreshWords.SETUP_LAYOUT, "", Store.layout(this).name, go(LAYOUTS));
		ui.link(Shared.FreshWords.SETUP_LANGUAGES, "", LanguageRows.chosen(this), go(SUGGESTIONS));
		final TextView left = ui.note("");
		left.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		setup = new Runnable() {
			public void run() {
				String now = LanguageRows.coming(Reglages.this);
				left.setVisibility(now.isEmpty() ? View.GONE : View.VISIBLE);
				if (!now.contentEquals(left.getText())) left.setText(now);
			}
		};
		setup.run();
		if (page == MENU) LanguageFiles.changed = setup;
	}

	private void entry(int i, String now) {
		ui.entry(PAGE_ICONS[i], PAGES[i], now, wide && i == page, go(i));
	}

	// ----- Layout -----

	private void layouts() {
		final String id = prefs.getString("layout", Shared.Defaults.LAYOUT);
		ui.card("Disposition");
		ui.link(
			"Disposition utilisée",
			"Plus de 800 : chercher, filtrer par langue, trier par performance",
			Store.layout(this).name,
			new Act() {
				void run() {
					list();
				}
			}
		);
		String rest = LanguageFiles.status(this, "layouts", FileCatalog.ALL);
		if (!rest.isEmpty()) ui.note(Shared.FreshWords.LAYOUTS.replace("{status}", rest));
		Big big = Store.layout(this).big;
		if (big != null && big.teaches()) ui.link(
			"Apprendre les gestes",
			"Une minute pour découvrir les appuis, les glissés et les majuscules",
			"",
			new Act() {
				void run() {
					Practice.open(Reglages.this);
				}
			}
		);
		ui.link(
			"Importer une disposition",
			"Un fichier .keylayout, ou .json de cette application",
			"",
			new Act() {
				void run() {
					startActivityForResult(document("*/*"), LAYOUT);
				}
			}
		);
		List<String> last = Store.used(this);
		List<Store.Item> all = Store.items(this);
		boolean head = false;
		for (String l : last)
			for (final Store.Item t : all)
				if (t.id.equals(l) && !l.equals(id)) {
					if (!head) {
						ui.card("Utilisées récemment");
						head = true;
					}
					ui.link(
						t.name,
						Rows.language(t.lang) + " · " + t.source,
						"",
						new Act() {
							void run() {
								Store.choose(Reglages.this, t.id);
								show(page);
							}
						}
					);
				}
		ui.card("Changer une touche");
		ui.note(
			"Un appui sur une touche du dessin permet de changer ce qu’elle écrit, seule, avec Majuscule, avec AltGr et avec les deux."
		);
		int n = Store.own(this, id).length();
		if (n > 0) ui.link(
			"Remettre les touches d’origine",
			n == 1 ? "1 touche changée" : n + " touches changées",
			"",
			new Act() {
				void run() {
					prefs
						.edit()
						.remove("own_" + id)
						.apply();
					show(page);
				}
			}
		);
	}

	@Override
	public void edit(String code) {
		if (page == HELD) new HeldPage(ui, again).ask(code);
		else ask.key(code);
	}

	@Override
	public void list() {
		ask.layouts(again);
	}

	// ----- Shape of the keyboard, for each state of a foldable -----

	/** The modes, each with its own settings; choosing one for a wide screen also puts it to use. */
	private void states() {
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(12);
		String[] names = new String[Mode.values().length];
		for (int i = 0; i < names.length; i++) names[i] = Mode.values()[i].title;
		body.addView(
			ui.segments(
				names,
				mode.ordinal(),
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						Mode.values()[i].use(prefs);
						state(Mode.values()[i]);
						show(page);
					}
				}
			),
			p
		);
	}

	private void shape() {
		String e = mode.key,
			shape = mode.shape(prefs);
		boolean compact = shape.equals("compact");
		ui.card("Format");
		if (mode != Mode.NARROW) ui.note(
			"Chaque réglage suit celui de l’écran étroit tant qu’il n’est pas changé ici ; « Comme l’écran étroit » y revient."
		);
		follow("Géométrie", "ISO, ANSI, colonnes, ErgoDox…", "shape", Store.SHAPES, Store.SHAPE_NAMES, mode.shape, again);
		ui.toggle(
			"Rangée des chiffres",
			"Masquée, les chiffres restent sur la touche ?⁠123",
			"digits" + e,
			mode.digits(prefs)
		);
		boolean every = settings.whole;
		for (String k : new String[] { "zero", "beyond", "edge", "middle" }) every |= prefs.contains(k + e);
		if (compact && !every) settings.left += 4;
		if (compact && every) follow(
			"À droite du 0",
			"Chaque chiffre garde alors la largeur d’une touche",
			"zero",
			Mode.ZEROS,
			Mode.ZERO_NAMES,
			Mode.ZEROS[1],
			null
		);
		String[] ids = compact ? Board.LAST : new String[] { "show", "hide" },
			names = compact ? Board.lastNames(Store.layout(this)) : new String[] { "Affichée", "Masquée" };
		follow(
			"Dernière colonne à droite",
			"L’auriculaire droit : ^ et ¨ sur Ergopti",
			"last",
			ids,
			names,
			mode.last(prefs),
			null
		);
		if (compact && every) {
			follow(
				"Une colonne de plus à droite",
				"Après les dernières lettres",
				"beyond",
				Mode.BEYONDS,
				Mode.BEYOND_NAMES,
				"",
				null
			);
			boolean own = !Arrays.asList(Mode.EDGES).contains(mode.edge(prefs));
			follow(
				"Une colonne à gauche",
				"Avant les premières lettres ; ses touches se choisissent aussi une à une, page « Au milieu et à gauche »",
				"edge",
				own ? with(Mode.EDGES, mode.edge(prefs)) : Mode.EDGES,
				own ? with(Mode.EDGE_NAMES, "Personnalisée") : Mode.EDGE_NAMES,
				mode.edge(prefs),
				null
			);
			follow(
				"Touche du milieu",
				"Entre les deux mains, K sur Ergopti",
				"middle",
				Board.MIDDLE,
				Board.MIDDLE_NAMES,
				Board.MIDDLE[0],
				null
			);
		}
		reset("shape", "digits", "zero", "last", "dead", "middle", "beyond", "edge");
		Modifiers.settings(ui, mode, again);
	}

	private static String[] with(String[] all, String more) {
		String[] r = Arrays.copyOf(all, all.length + 1);
		r[all.length] = more;
		return r;
	}

	/** A choice of the shape; on a wide screen, the first answer is to follow the narrow one. */
	private void follow(String name, String help, String key, String[] ids, String[] names, String usual, Act then) {
		if (mode == Mode.NARROW) {
			ui.choice(name, help, key + mode.key, ids, names, usual, then);
			return;
		}
		List<String> i = new ArrayList<String>(Arrays.asList(ids)),
			n = new ArrayList<String>(Arrays.asList(names));
		i.add(0, Mode.AS_NARROW);
		n.add(0, "Comme l’écran étroit");
		boolean apart = mode == Mode.SPLIT && key.equals("edge");
		ui.choice(
			name,
			help,
			key + mode.key,
			i.toArray(new String[0]),
			n.toArray(new String[0]),
			apart ? usual : Mode.AS_NARROW,
			then
		);
	}

	/** Forgets these settings for the state shown. */
	private void reset(final String... keys) {
		ui.button(
			"Remettre d’origine",
			false,
			new Act() {
				void run() {
					SharedPreferences.Editor x = prefs.edit();
					for (String k : keys) x.remove(k + mode.key);
					x.apply();
					show(page);
				}
			}
		);
	}

	private void row() {
		final String line = "row" + mode.key,
			row = mode.row(prefs);
		ui.card("Partir d’un modèle");
		ui.link(
			"Modèles",
			"Des rangées toutes prêtes",
			"",
			new Act() {
				void run() {
					ask.models(line, again);
				}
			}
		);
		ui.link(
			"Échanger Majuscule et Entrée",
			"",
			"",
			new Act() {
				void run() {
					String s = Bottom.swap(prefs.getString(line, row), "shift", "enter");
					if (s != null) prefs.edit().putString(line, s).apply();
					else ui.say("Entrée n’est pas dans la rangée du bas : il faut d’abord l’ajouter");
				}
			}
		);
		ui.link(
			"Remettre la rangée d’origine",
			"",
			"",
			new Act() {
				void run() {
					prefs.edit().remove(line).apply();
					show(page);
				}
			}
		);
		ui.card(
			"Ses touches, de gauche à droite",
			"− et + changent la largeur, les flèches déplacent. Dictée, emojis, copier, réglages ou un texte au choix : tout peut s’ajouter."
		);
		final String even = "even" + mode.key;
		final Switch[] forward = new Switch[1];
		forward[0] = ui.toggle(
			"Suppressions vers la droite",
			"Une lettre et un mot après le curseur, avec les flèches de l’autre côté pour garder Espace au centre",
			Bottom.forward(prefs.getString(line, row)),
			new Act() {
				void run() {
					prefs
						.edit()
						.putString(line, Bottom.forward(prefs.getString(line, row), forward[0].isChecked()))
						.apply();
					show(page);
				}
			}
		);
		ui.toggle("Même largeur pour toutes", "Espace reste au centre et prend la place libre", even, true, again);
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		LinearLayout card = ui.column();
		ui.put(l);
		final List<Bottom.Cell> cells = Bottom.parse(prefs.getString(line, row));
		ask.lines(
			l,
			cells,
			new Act() {
				void run() {
					// Setting one width by hand asks for keys that differ.
					List<Float> now = widths(cells),
						was = widths(Bottom.parse(prefs.getString(line, row)));
					boolean wider = now.size() == was.size() && !now.equals(was);
					SharedPreferences.Editor e = prefs.edit().putString(line, Bottom.write(cells));
					if (wider && prefs.getBoolean(even, true)) e.putBoolean(even, false);
					e.apply();
				}
			}
		);
		ui.into(card);
		ui.choice(
			"Couleurs",
			"Pour toutes les touches qui ne sont pas des lettres",
			"style",
			Dress.STYLES,
			Dress.STYLE_NAMES,
			Dress.STYLES[0],
			null
		);
		ui.choice(
			Shared.Texts.KEYBOARD_DELETE_ONE_WORD,
			"",
			"wordSign",
			KeyboardView.WORD_SIGNS,
			KeyboardView.WORD_SIGN_NAMES,
			KeyboardView.WORD_SIGNS[0],
			null
		);
		ui.choice(
			"Touche AltGr",
			"Ce qui est dessiné dessus",
			"third",
			KeyboardView.THIRDS,
			KeyboardView.THIRD_NAMES,
			KeyboardView.THIRDS[0],
			null
		);
		ui.begin(body);
	}

	/** The widths of the keys but Space, whatever their order. */
	private static List<Float> widths(List<Bottom.Cell> cells) {
		List<Float> w = new ArrayList<Float>();
		for (Bottom.Cell c : cells) if (!c.id.equals("space")) w.add(c.w);
		java.util.Collections.sort(w);
		return w;
	}

	/** The keys between the two hands: a model, then each row as the user wants it. */
	private void center() {
		final String key = "center" + mode.key;
		final String now = mode.center(prefs);
		if (mode == Mode.WHOLE) {
			ui.card("Centre du clavier");
			ui.note("Le clavier fusionné n’a pas de place au centre : ces touches vont avec le mode deux mains.");
			ui.button(
				"Passer à deux mains",
				false,
				new Act() {
					void run() {
						Mode.SPLIT.use(prefs);
						state(Mode.SPLIT);
						show(page);
					}
				}
			);
			side();
			return;
		}
		String[] names = new String[Center.MODELS.length];
		for (int i = 0; i < names.length; i++) names[i] =
			Center.MODELS[i][0] + " : " + Center.MODELS[i][1].toLowerCase(java.util.Locale.FRENCH);
		final String[] all = names;
		ui.card("Entre les deux mains", "Les moitiés du clavier s’écartent assez pour ces touches.");
		ui.link(
			"Modèle",
			"",
			Center.name(now),
			new Act() {
				void run() {
					ui.pick(
						"Centre du clavier",
						all,
						Center.model(now),
						new DialogInterface.OnClickListener() {
							public void onClick(DialogInterface d, int i) {
								d.dismiss();
								prefs.edit().putString(key, Center.MODELS[i][2]).apply();
								show(page);
							}
						}
					);
				}
			}
		);
		final List<Center.Row> rows = Center.parse(now);
		final Act save = new Act() {
			void run() {
				prefs.edit().putString(key, Center.write(rows)).apply();
			}
		};
		for (int i = 0; i < rows.size(); i++) centerRow(rows, i, save);
		ui.card("Lignes");
		ui.button(
			"Ajouter une ligne",
			true,
			new Act() {
				void run() {
					rows.add(new Center.Row(Bottom.parse("back:1.5"), 1));
					save.run();
					show(page);
				}
			}
		);
		side();
	}

	/** The column at the left edge, from top to bottom. */
	private void side() {
		if (!mode.compact(prefs)) return;
		final String key = "edge" + mode.key;
		final String now = mode.edge(prefs);
		final Switch[] shown = new Switch[1];
		ui.card(
			"Colonne du bord gauche",
			"De haut en bas, à côté des lettres. La première laisse sa place quand les chiffres sont masqués."
		);
		shown[0] = ui.toggle(
			"Afficher la colonne",
			"Annuler, couper, copier, coller, ou d’autres touches",
			!now.isEmpty(),
			new Act() {
				void run() {
					prefs
						.edit()
						.putString(key, shown[0].isChecked() ? Bottom.SIDE : "")
						.apply();
					show(page);
				}
			}
		);
		if (now.isEmpty() || now.equals(Board.AS_KEYBOARD)) return;
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		ui.put(l);
		final List<Bottom.Cell> cells = Bottom.keys(now.equals(Bottom.SIDE) ? Bottom.SIDE_CLIPS : now);
		ask.lines(
			l,
			cells,
			new Act() {
				void run() {
					prefs.edit().putString(key, Bottom.write(cells)).apply();
				}
			}
		);
		ui.begin(body);
	}

	private void centerRow(final List<Center.Row> rows, final int i, final Act save) {
		final Center.Row row = rows.get(i);
		ui.card("Ligne " + (i + 1));
		LinearLayout l = new LinearLayout(this);
		l.setOrientation(LinearLayout.VERTICAL);
		LinearLayout inside = ui.column();
		ui.put(l);
		ask.lines(l, row.cells, save);
		ui.into(inside);
		ui.slider(
			"Hauteur",
			" %",
			Math.round(row.h * 100),
			Math.round(Center.LOWEST * 100),
			Math.round(Center.HIGHEST * 100),
			10,
			new Ui.Number() {
				public void chosen(int v) {
					row.h = v / 100f;
					save.run();
				}
			}
		);
		if (i > 0) ui.link(
			"Monter cette ligne",
			"",
			"",
			new Act() {
				void run() {
					java.util.Collections.swap(rows, i, i - 1);
					save.run();
					show(page);
				}
			}
		);
		ui.link(
			"Retirer cette ligne",
			"",
			"",
			new Act() {
				void run() {
					rows.remove(i);
					save.run();
					show(page);
				}
			}
		);
		ui.begin(body);
	}

	private void bar() {
		settings.draw(mode, "bar");
	}

	private void size() {
		settings.draw(mode, "size");
	}

	// ----- Theme -----

	private void theme() {
		settings.draw(mode, "theme");
	}

	private void style() {
		settings.draw(mode, "style");
	}

	/** Lays views in rows of the same number of places. */
	private void grid(List<View> all, int across, int height) {
		LinearLayout rows = new LinearLayout(this);
		rows.setOrientation(LinearLayout.VERTICAL);
		rows.setPadding(0, ui.px(10), 0, ui.px(10));
		LinearLayout r = null;
		for (int i = 0; i < ((all.size() + across - 1) / across) * across; i++) {
			if (i % across == 0) rows.addView((r = new LinearLayout(this)));
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, height, 1);
			p.setMargins(ui.px(4), ui.px(4), ui.px(4), ui.px(4));
			r.addView(i < all.size() ? all.get(i) : new View(this), p);
		}
		ui.put(rows);
	}

	/** A theme in its own colors: a letter, the star and Enter over its name. */
	private View tile(String name, Palette p, boolean now, Act wear) {
		LinearLayout tile = new LinearLayout(this);
		tile.setOrientation(LinearLayout.VERTICAL);
		tile.setGravity(Gravity.CENTER);
		tile.setMinimumHeight(ui.px(76));
		tile.setPadding(ui.px(4), ui.px(4), ui.px(4), ui.px(4));
		GradientDrawable g = Ui.shape(p.back, ui.px(14));
		g.setStroke(ui.px(now ? 3 : 1), now ? ui.hot : ui.line);
		tile.setBackground(g);
		LinearLayout keys = new LinearLayout(this);
		int[][] looks = {
			{ p.key, p.ink },
			{ p.pale, p.paleInk },
			{ p.deep, Palette.WHITE },
		};
		String[] signs = { "a", "★", "↵" };
		for (int k = 0; k < looks.length; k++) {
			TextView t = ui.text(signs[k], 13, looks[k][1], false);
			t.setGravity(Gravity.CENTER);
			t.setBackground(Ui.shape(looks[k][0], ui.px(5)));
			LinearLayout.LayoutParams q = new LinearLayout.LayoutParams(ui.px(20), ui.px(26));
			q.setMargins(ui.px(2), 0, ui.px(2), 0);
			keys.addView(t, q);
		}
		tile.addView(keys, new LinearLayout.LayoutParams(-2, -2));
		TextView said = ui.text(name, 13, p.contrastOnBack(), now);
		said.setPadding(0, ui.px(5), 0, 0);
		said.setGravity(Gravity.CENTER);
		tile.addView(said, new LinearLayout.LayoutParams(-2, -2));
		tile.setContentDescription("Thème " + name);
		tile.setSelected(now);
		Ui.tap(tile, wear);
		return tile;
	}

	/** Asks for the picture of the wallpaper, which comes back to onActivityResult(). */
	private final Act pictured = new Act() {
		void run() {
			startActivityForResult(photo(), WALLPAPER);
		}
	};

	/** Every theme, drawn with its own colors. */
	private void themes() {
		List<View> all = new ArrayList<View>();
		for (int i = 0; i < Palette.themes(); i++) {
			final String id = Palette.THEMES[i];
			all.add(
				tile(
					Palette.THEME_NAMES[i],
					Palette.of(this, id),
					id.equals(Palette.theme(prefs)) && !Wallpaper.worn(prefs),
					new Act() {
						void run() {
							SharedPreferences.Editor e = prefs.edit().putString("theme", id).remove("cHot");
							Wallpaper.leave(Reglages.this, prefs, e);
							e.apply();
							recreate();
						}
					}
				)
			);
		}
		boolean worn = Wallpaper.worn(prefs);
		all.add(tile(Shared.Texts.THEMES_WALLPAPER_PICTURE, Palette.of(this, worn ? "custom" : "dynamic"), worn, pictured));
		// As high as the longest name of the row asks for.
		grid(all, 3, LinearLayout.LayoutParams.MATCH_PARENT);
		String said =
			Palette.themes() < Palette.THEMES.length ? Shared.Texts.THEMES_WALLPAPER_OLD : Shared.Texts.THEMES_WALLPAPER_HINT;
		ui.note(said.replace("{theme}", Palette.named("dynamic")));
		ui.note(
			Shared.Texts.THEMES_WALLPAPER_PICTURE_HINT.replace("{theme}", Shared.Texts.THEMES_WALLPAPER_PICTURE).replace(
				"{system}",
				"Android"
			)
		);
		if (Wallpaper.changed(this, prefs)) ui.link(Shared.Texts.THEMES_WALLPAPER_CHANGED, "", "", pictured);
		ui.known("Thème", Palette.THEME_NAMES, ui.column());
	}

	/** The accents to try. */
	private void accents() {
		List<View> all = new ArrayList<View>();
		int now = picture.colors.accent;
		for (int i = 0; i < Palette.ACCENTS.length; i++) {
			final int c = Palette.ACCENTS[i];
			TextView b = ui.text(c == now ? "✓" : "", 20, Palette.ink(c), true);
			b.setGravity(Gravity.CENTER);
			b.setContentDescription("Accent " + Palette.ACCENT_NAMES[i]);
			b.setSelected(c == now);
			b.setBackground(Ui.shape(c, ui.px(24)));
			Ui.tap(
				b,
				new Act() {
					void run() {
						prefs.edit().putInt("cHot", c).apply();
						recreate();
					}
				}
			);
			all.add(b);
		}
		grid(all, 5, ui.px(48));
		ui.known("Couleur d’accent", Palette.ACCENT_NAMES, ui.column());
	}

	private void presets() {
		HorizontalScrollView h = new HorizontalScrollView(this);
		h.setHorizontalScrollBarEnabled(false);
		LinearLayout l = new LinearLayout(this);
		l.setPadding(0, ui.px(12), 0, ui.px(12));
		h.addView(l);
		ui.put(h);
		for (int i = 0; i < Palette.SETS.length; i++) {
			final int[] c = Palette.SETS[i];
			TextView b = ui.text("Aa", 20, Palette.ink(c[1]), true);
			b.setGravity(Gravity.CENTER);
			b.setContentDescription("Palette " + (i + 1));
			GradientDrawable g = Ui.shape(c[1], ui.px(14));
			g.setStroke(ui.px(5), c[2]);
			b.setBackground(g);
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(ui.px(64), ui.px(56));
			p.rightMargin = ui.px(8);
			l.addView(b, p);
			Ui.tap(
				b,
				new Act() {
					void run() {
						prefs
							.edit()
							.putInt("cBack", c[0])
							.putInt("cKey", c[1])
							.putInt("cHot", c[2])
							.remove("cFn")
							.remove("cText")
							.remove("cEnter")
							.remove(Palette.TOP)
							.remove(Palette.OWN_SCENE)
							.apply();
						recreate();
					}
				}
			);
		}
	}

	private void color(final String name, final String key, final int def) {
		View dot = new View(this);
		GradientDrawable g = Ui.shape(prefs.getInt(key, def), ui.px(16));
		g.setStroke(ui.px(1), ui.dim);
		dot.setBackground(g);
		dot.setMinimumWidth(ui.px(32));
		dot.setMinimumHeight(ui.px(32));
		LinearLayout r = ui.row(name, "", dot);
		dot.setLayoutParams(new LinearLayout.LayoutParams(ui.px(32), ui.px(32)));
		Ui.tap(
			r,
			new Act() {
				void run() {
					ask.color(
						name,
						key,
						def,
						new Act() {
							void run() {
								recreate();
							}
						}
					);
				}
			}
		);
	}

	// ----- Typing -----

	private void typing() {
		settings.draw(mode, "typing");
	}

	private void gifs() {
		settings.draw(mode, "gifs");
	}

	private void key(final Web.Source s) {
		// A field goes in the current column: the window needs one of its own, or the page keeps the field.
		LinearLayout v = new LinearLayout(this);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		final EditText t = ui.field("Clé " + s.name, false);
		t.setText(prefs.getString(Web.KEY + s.key, ""));
		new AlertDialog.Builder(this)
			.setTitle("Clé " + s.name)
			.setView(v)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						prefs
							.edit()
							.putString(Web.KEY + s.key, t.getText().toString().trim())
							.apply();
						if (s.ready(prefs)) GifKeys.check(Reglages.this, ui, s);
						show(page);
					}
				}
			)
			.setNeutralButton(
				"Créer une clé",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						startActivity(new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(s.site)));
					}
				}
			)
			.setNegativeButton("Annuler", null)
			.show();
	}

	/** The field the preview of the digits stands for. */
	private Pad.Kind sample = Pad.Kind.DIGITS;

	private void pad() {
		final Pad.Kind[] kinds = { Pad.Kind.DIGITS, Pad.Kind.AMOUNT, Pad.Kind.PHONE, Pad.Kind.DATE };
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
		p.topMargin = ui.px(12);
		body.addView(
			ui.segments(
				new String[] { "Code", "Montant", "Téléphone", "Date" },
				Math.max(0, Arrays.asList(kinds).indexOf(sample)),
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						sample = kinds[i];
						show(page);
					}
				}
			),
			p
		);
		settings.draw(mode, "pad");
	}

	private void suggestions() {
		settings.draw(mode, "suggestions");
	}

	/** Tells the keyboard that the learned words changed here. */
	private void relearn() {
		prefs.edit().putLong(Clavier.LEARNED, System.currentTimeMillis()).apply();
		show(page);
	}

	// ----- For one application -----

	/** The application whose choices are shown, or null for the list. */
	private String only;
	/** The workflow whose steps are shown, or null for their list. */
	String suite;

	/** Shows the steps of one workflow, or their list without one. */
	void workflow(String id) {
		suite = id;
		show(WORKFLOWS);
	}

	private void apps() {
		if (only != null) {
			app(only);
			return;
		}
		List<String> seen = PerApp.seen(prefs);
		ui.note(
			seen.isEmpty()
				? "Les applications où le clavier a servi apparaîtront ici."
				: "Une autre disposition, ou moins d’aides, dans une seule application. Cette liste reste sur le téléphone et dans ses sauvegardes."
		);
		for (int i = 0; i < 2; i++) {
			boolean first = true;
			for (final String a : seen) {
				boolean own = PerApp.set(prefs, a);
				if (own != (i == 0)) continue;
				if (first) ui.card(own ? "À part" : "Comme partout");
				first = false;
				ui.link(
					ClipApps.label(this, a),
					"",
					"",
					new Act() {
						void run() {
							only = a;
							show(APPS);
						}
					}
				);
			}
		}
	}

	private void app(final String a) {
		ui.card(ClipApps.label(this, a));
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		ids.add(PerApp.SAME);
		names.add("Comme partout");
		String own = prefs.getString(PerApp.key(a, PerApp.LAYOUT), PerApp.SAME);
		// The layouts used lately are enough: the whole list has its own page.
		List<String> last = new ArrayList<String>(Store.recent(this));
		if (!own.isEmpty() && !last.contains(own)) last.add(0, own);
		for (Store.Item t : Store.items(this))
			if (last.contains(t.id)) {
				ids.add(t.id);
				names.add(t.name);
			}
		ui.choice(
			"Disposition",
			"Parmi les dernières utilisées",
			PerApp.key(a, PerApp.LAYOUT),
			ids.toArray(new String[0]),
			names.toArray(new String[0]),
			PerApp.SAME,
			null
		);
		String[] how = new String[Clavier.CORRECTS.length + 1],
			said = new String[how.length];
		how[0] = PerApp.SAME;
		said[0] = "Comme partout";
		System.arraycopy(Clavier.CORRECTS, 0, how, 1, Clavier.CORRECTS.length);
		System.arraycopy(Clavier.CORRECT_NAMES, 0, said, 1, Clavier.CORRECTS.length);
		ui.choice("Fautes de frappe et accents", "", PerApp.key(a, PerApp.CORRECT), how, said, PerApp.SAME, null);
		ui.choice("Suggestions", "", PerApp.key(a, PerApp.TIPS), PerApp.ONS, PerApp.ON_NAMES, PerApp.SAME, null);
		ui.choice("Hotstrings", "", PerApp.key(a, PerApp.HOT), PerApp.ONS, PerApp.ON_NAMES, PerApp.SAME, null);
		ui.button(
			"Toutes les applications",
			true,
			new Act() {
				void run() {
					only = null;
					show(APPS);
				}
			}
		);
		ui.button(
			"Remettre comme partout",
			false,
			new Act() {
				void run() {
					PerApp.clear(prefs, a);
					only = null;
					show(APPS);
				}
			}
		);
	}

	// ----- Gestures -----

	private void gestures() {
		ui.note(
			"Les doigts se posent ensemble sur les touches, puis glissent ou se lèvent. Rien n’est écrit quand un geste est reconnu."
		);
		ui.card(
			"Un doigt, sur une lettre",
			"Une action choisie ici passe avant « Glisser sur une touche », dans la page Frappe."
		);
		// A tap writes the letter.
		for (int m = 1; m < Gestes.MOVES.length; m++) gesture(Gestes.ALONE, m);
		String[] fingers = { "Deux doigts", "Trois doigts" };
		for (int n = Gestes.FEWEST; n <= Gestes.MOST; n++) {
			ui.card(fingers[n - Gestes.FEWEST]);
			for (int m = 0; m < Gestes.MOVES.length; m++) gesture(n, m);
		}
		ui.note("Un appui à deux doigts peut se confondre avec une frappe très rapide : il est libre au départ.");
		ui.card(Shared.Workflows.TITLE, Shared.Workflows.ABOUT);
		ui.link(Shared.Workflows.MINE, Workflows.told(this), "", go(WORKFLOWS));
		ui.button(
			"Remettre d’origine",
			false,
			new Act() {
				void run() {
					SharedPreferences.Editor e = prefs.edit();
					for (int n = Gestes.ALONE; n <= Gestes.MOST; n++) for (String m : Gestes.MOVES) e.remove(Gestes.key(n, m));
					e.apply();
					show(page);
				}
			}
		);
	}

	/** What the keys that write nothing do once Shift or AltGr was pressed. */
	private void layers() {
		ui.note(
			"Avec Majuscule, Effacer devient Supprimer, et la touche montre son nouveau signe. " +
				"La couche reste ouverte tant que rien n’est écrit : on peut supprimer plusieurs fois de suite."
		);
		String[] usual = Gestes.NAMES.clone();
		usual[0] = "Comme d’habitude";
		String[][] sets = {
			{ Layers.SHIFT, "Avec Majuscule" },
			{ Layers.ALT, "Avec AltGr" },
		};
		for (String[] s : sets) {
			ui.card(s[1]);
			for (String[] k : Layers.KEYS) {
				action(Bottom.name(k[0]), usual, Layers.action(prefs, s[0], k[0]), Layers.key(s[0], k[0]));
			}
		}
		ui.card("Quand");
		ui.toggle(
			"Aussi quand Majuscule est verrouillée",
			"Désactivé, Effacer corrige encore une faute de frappe en capitales",
			Layers.LOCKED,
			false
		);
		ui.note("La majuscule automatique d’un début de phrase ne change aucune touche.");
		ui.button(
			"Remettre d’origine",
			false,
			new Act() {
				void run() {
					SharedPreferences.Editor e = prefs.edit().remove(Layers.LOCKED);
					for (String[] k : Layers.KEYS) e.remove(Layers.key(Layers.SHIFT, k[0])).remove(Layers.key(Layers.ALT, k[0]));
					e.apply();
					show(page);
				}
			}
		);
	}

	private void gesture(int fingers, int move) {
		String m = Gestes.MOVES[move];
		action(Gestes.MOVE_NAMES[move], Gestes.NAMES, Gestes.action(prefs, fingers, m), Gestes.key(fingers, m));
	}

	/** A line that chooses one of the actions, with what some of them need. */
	private void action(String title, String[] names, String usual, String key) {
		ActionPick.line(ui, title, Gestes.IDS, names, usual, key, again);
	}

	// ----- Hotstrings -----

	private void keep(List<String[]> l) {
		prefs.edit().putString("mine", Mine.write(l)).apply();
		show(page);
	}

	private void hotstrings() {
		ui.card(
			"Mes hotstrings",
			"Une abréviation, puis Espace ou une ponctuation, écrit le texte complet. Finie par ★, elle part tout de suite."
		);
		List<String[]> l = Mine.read(Store.mine(this));
		for (int i = 0; i < l.size(); i++) {
			final int n = i;
			ui.link(
				l.get(i)[0],
				l.get(i)[1].replace("\n", " ⏎ "),
				"",
				new Act() {
					void run() {
						one(n);
					}
				}
			);
		}
		ui.button(
			"Ajouter une hotstring",
			true,
			new Act() {
				void run() {
					one(-1);
				}
			}
		);
		ui.card("Hotstrings fournies");
		for (Store.Family f : Store.FAMILIES)
			ui.toggle(
				f.name,
				hint(f),
				"family_" + f.id,
				Store.family(this, f.id),
				new Act() {
					void run() {
						LanguageFiles.sync(Reglages.this);
					}
				}
			);
		ui.toggle(Shared.Dates.NAME, Shared.Dates.HINT, Dates.ON, Shared.Dates.ON);
		ui.link(
			Shared.Texts.HOTSTRINGS_FIND,
			Shared.Texts.HOTSTRINGS_FIND_HINT,
			"",
			new Act() {
				void run() {
					search();
				}
			}
		);
	}

	/** What a family does, and what its file waits for while it is still to come. */
	private String hint(Store.Family f) {
		String language = Store.language(f.id);
		if (language == null || !Store.family(this, f.id)) return f.hint;
		String coming = LanguageFiles.status(this, LanguageFiles.HOTSTRINGS, language);
		return coming.isEmpty() ? f.hint : f.hint + "\n" + coming;
	}

	/** Adds a hotstring, or changes the one at `n`. */
	private void one(final int n) {
		final List<String[]> l = Mine.read(Store.mine(this));
		LinearLayout v = new LinearLayout(this);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		final EditText a = ui.field("Abréviation, par exemple adr", false),
			t = ui.field("Texte complet", true);
		a.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		if (n >= 0) {
			a.setText(l.get(n)[0]);
			t.setText(l.get(n)[1]);
		}
		AlertDialog.Builder d = new AlertDialog.Builder(this)
			.setTitle(n < 0 ? "Nouvelle hotstring" : "Changer la hotstring")
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface x, int w) {
						String k = a.getText().toString().trim(),
							s = t.getText().toString().trim();
						if (k.isEmpty() || s.isEmpty() || Mine.cut(k)) {
							ui.say(
								Mine.cut(k)
									? "Une abréviation ne peut pas contenir = entre deux espaces"
									: "Il faut une abréviation et un texte"
							);
							return;
						}
						String[] h = { k, s };
						if (n < 0) l.add(h);
						else l.set(n, h);
						keep(l);
					}
				}
			);
		if (n >= 0) d.setNeutralButton(
			"Supprimer",
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int w) {
					l.remove(n);
					keep(l);
				}
			}
		);
		d.show();
	}

	private static final int FOUND = Shared.Tuning.LESSONS_FOUND;

	private void search() {
		final List<Hotstrings.Entry> all = Store.hotstrings(this).all;
		LinearLayout v = new LinearLayout(this);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		EditText q = ui.field("Chercher", false);
		final TextView r = ui.text("", 16, ui.ink, false);
		r.setLineSpacing(ui.px(6), 1);
		r.setPadding(0, ui.px(8), 0, ui.px(8));
		r.setTextIsSelectable(true);
		ScrollView s = new ScrollView(this);
		s.addView(r);
		v.addView(s);
		Dialogues.Typed w = new Dialogues.Typed() {
			void typed(String t) {
				String k = Words.fold(t.trim());
				StringBuilder b = new StringBuilder();
				int n = 0;
				for (Hotstrings.Entry e : all)
					if (Words.fold(e.trigger).contains(k) || Words.fold(e.output).contains(k)) {
						if (n++ < FOUND) b.append(e.trigger).append("  →  ").append(e.output.replace("\n", " ⏎ ")).append('\n');
					}
				if (n == 0) b.append(Shared.Texts.HOTSTRINGS_NONE);
				if (n > FOUND) b.append(Shared.Texts.HOTSTRINGS_OTHERS.replace("{count}", String.valueOf(n - FOUND)));
				r.setText(b.toString());
			}
		};
		w.typed("");
		q.addTextChangedListener(w);
		new AlertDialog.Builder(this)
			.setTitle(Shared.Texts.HOTSTRINGS_ACTIVE.replace("{count}", String.valueOf(all.size())))
			.setView(v)
			.setPositiveButton("Fermer", null)
			.show();
	}

	// ----- What the shared pages leave to code -----

	@Override
	public void fill(String slot) {
		if (slot.equals("tools")) tools();
		else if (slot.equals("languages")) languages();
		else if (slot.equals("freshWords")) LanguageRows.fresh(this, ui);
		else if (slot.equals("learned")) learnedWords();
		else if (slot.equals("forget")) forget();
		else if (slot.equals("addresses")) addresses();
		else if (slot.equals("ai")) ai();
		else if (slot.equals("captures")) captures();
		else if (slot.equals("microphone")) microphone();
		else if (slot.equals("readers")) readers();
		else if (slot.equals("autofill")) autofill();
		else if (slot.equals("speller")) speller();
		else if (slot.equals("contacts")) contacts();
		else if (slot.equals("aims")) AimsPicture.learned(ui, AimsPicture.shown(ui, wide, this), again);
		else if (slot.equals("between")) between("", prefs);
		else if (slot.equals("betweenFlat")) between(Lying.END, Lying.of(prefs, true, false));
		else if (slot.equals("betweenUnfolded")) between(Lying.OPEN_END, Lying.of(prefs, false, true));
		else if (slot.equals("resetUnfolded")) apart("Comme les autres écrans", Lying.OPEN_END);
		else if (slot.equals("resetFlat")) apart("Comme écran debout", Lying.END);
		else if (slot.equals("resetSize")) resetSize();
		else if (slot.equals("stand")) stand();
		else if (slot.equals("themes")) themes();
		else if (slot.equals("createTheme")) new ThemeCreation(ui, ask, dressed).rows(
			new Act() {
				void run() {
					startActivityForResult(photo(), PHOTO);
				}
			}
		);
		else if (slot.equals("readyThemes")) looks.ready();
		else if (slot.equals("nightTheme")) looks.night();
		else if (slot.equals("shareTheme")) looks.share();
		else if (slot.equals("accents")) accentColors();
		else if (slot.equals("ownColors")) ownColors();
		else if (slot.equals("background")) background();
		else if (slot.equals("gifSites")) gifSites();
		else if (slot.equals("clipStorage")) new ClipSafe(this, ui, again).storage();
		else if (slot.equals("clipForget")) new ClipSafe(this, ui, again).sensitive();
		else if (slot.equals("typedForget")) new ClipSafe(this, ui, again).typed();
		else if (slot.equals("memes")) new MemesPage(this, ui, again).rows();
		else if (slot.equals("emojiStyle")) new EmojiStyles(
			ui,
			new Act() {
				void run() {
					startActivityForResult(document("*/*"), EMOJIS);
				}
			},
			again
		);
		else if (slot.equals("feel")) FeelRows.tries(ui, picture.feel);
		else if (slot.equals("keyboards")) PhysicalPage.keyboards(ui, again);
		else if (slot.equals("roles")) PhysicalPage.roles(ui, again);
		else if (slot.equals("shortcuts")) Shortcuts.rows(ui, again);
		else if (slot.equals("stats")) StatsPage.rows(ui, System.currentTimeMillis(), again);
		else if (slot.equals("navigation")) PhysicalPage.navigation(ui, again);
		else if (slot.equals("sequences")) new StrikesPage(ui, again).rows();
		else if (slot.equals("system")) PhysicalPage.system(ui);
		else throw new IllegalArgumentException("slot " + slot);
	}

	private void tools() {
		LinearLayout card = ui.column();
		Sorted list = new Sorted(
			ui,
			new Sorted.Host() {
				public void moved(int from, int to) {
					Tools.move(prefs, from, to);
					show(page);
				}
			}
		);
		ui.put(list);
		ui.into(list);
		for (int i : Tools.order(prefs)) list.handle((LinearLayout) toolRow(i).getParent(), KeyboardView.TOOL_NAMES[i]);
		ui.into(card);
		// These two keep the ends of the bar.
		toolRow(KeyboardView.KEYBOARDS_TOOL);
		toolRow(KeyboardView.HIDE_TOOL);
		if (prefs.contains(Tools.ORDER)) ui.button(
			"Remettre l’ordre d’origine",
			false,
			new Act() {
				void run() {
					prefs.edit().remove(Tools.ORDER).apply();
					show(page);
				}
			}
		);
	}

	private Switch toolRow(int i) {
		return ui.toggle(KeyboardView.TOOL_NAMES[i], "", "tool" + i, KeyboardView.TOOLS_ON.contains(i), null);
	}

	private void languages() {
		new LanguageRows(this, ui);
	}

	private void learnedWords() {
		ui.link(
			"Mots appris",
			"Voir, chercher, ajouter, corriger, exporter",
			"" + new Learned(this).known().size(),
			go(WORDS)
		);
	}

	private void forget() {
		ui.link(
			"Tout oublier",
			"Peut être annulé juste après",
			"",
			new Act() {
				void run() {
					words.forgetAll();
				}
			}
		);
	}

	private void addresses() {
		final List<String> known = Mails.known(prefs);
		for (final String s : known)
			ui.link(
				s,
				"Oublier cette adresse",
				"",
				new Act() {
					void run() {
						known.remove(s);
						Mails.keep(prefs, known);
						show(page);
					}
				}
			);
	}

	private void autofill() {
		if (android.os.Build.VERSION.SDK_INT >= Autofills.SINCE) ui.toggle(
			"Codes et mots de passe d’Android",
			"Ce que le téléphone propose pour ce champ, comme un code reçu par message. Le clavier ne le lit pas",
			Autofills.ON,
			true
		);
	}

	private void ai() {
		ui.note("Pas encore disponible sur Android. Elle aura ici son interrupteur et le choix du modèle.");
	}

	/** On only while Android lets the photos be read: a refusal leaves the wish, not a switch that says on for nothing. */
	private void captures() {
		final boolean on = Captures.allowed(this);
		ui.toggle(
			"Proposer la dernière capture",
			"Pendant 3 minutes, un appui l’insère. Android demande l’accès aux photos : choisir « Toujours autoriser »",
			on,
			new Act() {
				void run() {
					prefs.edit().putBoolean("captures", !on).apply();
					if (on) show(page);
					else requestPermissions(Captures.asked(), PHOTOS);
				}
			}
		);
	}

	private void speller() {
		String chosen = "";
		if (android.os.Build.VERSION.SDK_INT >= 31) {
			android.view.textservice.TextServicesManager all =
				(android.view.textservice.TextServicesManager) getSystemService(TEXT_SERVICES_MANAGER_SERVICE);
			// Some phones have no such service.
			if (all != null) chosen = Speller.chosen(all.getCurrentSpellCheckerInfo(), getPackageName());
		}
		ui.link(
			"Le choisir dans Android",
			"Dans « Correcteur orthographique »",
			chosen,
			new Act() {
				void run() {
					Speller.choose(Reglages.this);
				}
			}
		);
	}

	private void contacts() {
		ui.toggle(
			"Noms des contacts",
			"Android demande l’accès aux contacts. Seuls leurs noms sont lus, et aucun n’est enregistré par le clavier",
			Names.CONTACTS,
			Shared.Defaults.NAME_CONTACTS,
			new Act() {
				void run() {
					if (
						prefs.getBoolean(Names.CONTACTS, Shared.Defaults.NAME_CONTACTS) && !Names.contacts(Reglages.this)
					) requestPermissions(new String[] { Names.PERMISSION }, CONTACTS);
				}
			}
		);
	}

	private void microphone() {
		boolean micro = checkSelfPermission(Dictee.PERMISSION) == PackageManager.PERMISSION_GRANTED;
		ui.link(
			"Micro",
			"",
			micro ? "Autorisé" : "À autoriser",
			new Act() {
				void run() {
					requestPermissions(new String[] { Dictee.PERMISSION }, MICRO);
				}
			}
		);
		List<String[]> e = Dictee.engines(this);
		String[] who = new String[e.size()],
			say = new String[e.size()];
		for (int i = 0; i < who.length; i++) {
			who[i] = e.get(i)[0];
			say[i] = e.get(i)[1];
		}
		ui.choice("Moteur", "", "dictation", who, say, Dictee.engine(this), null);
		Offline.row(this, ui);
	}

	private void readers() {
		List<ResolveInfo> v = getPackageManager().queryIntentServices(new Intent("android.intent.action.TTS_SERVICE"), 0);
		String[] who = new String[v.size() + 1],
			say = new String[v.size() + 1];
		who[0] = "";
		say[0] = "Celui d’Android";
		for (int i = 0; i < v.size(); i++) {
			who[i + 1] = v.get(i).serviceInfo.packageName;
			say[i + 1] = v.get(i).loadLabel(getPackageManager()).toString();
		}
		ui.choice("Moteur", "", "voiceEngine", who, say, "", null);
	}

	/** What separates the two halves, for the names that end like this. */
	private void between(String end, SharedPreferences from) {
		String e = end + mode.key;
		if (!mode.center(prefs).isEmpty()) ui.slider(
			"Marges des touches du milieu",
			"",
			"apart" + e,
			mode.apart(from),
			from.getInt("space", Shared.Defaults.SPACE),
			150,
			1
		);
		else if (mode != Mode.WHOLE) ui.slider(
			"Écart entre les deux moitiés",
			" %",
			"gap" + e,
			from.getInt("gap" + mode.key, mode.gap),
			0,
			35,
			1
		);
	}

	/** Forgets the sizes that a kind of screen has of its own. */
	private void apart(String name, final String end) {
		ui.button(
			name,
			false,
			new Act() {
				void run() {
					Lying.forget(prefs, mode, end);
					show(page);
				}
			}
		);
	}

	private void resetSize() {
		reset("height", "width", "hand", "gap", "side", "below", "apart");
	}

	private void stand() {
		Stands.settings(ui, mode != Mode.NARROW, again);
	}

	private void accentColors() {
		if (Palette.dynamic(prefs)) return;
		accents();
		color("Autre couleur d’accent", "cHot", picture.colors.accent);
	}

	/** Makes the whole screen again, in other colors. */
	private final Act dressed = new Act() {
		void run() {
			recreate();
		}
	};

	private void ownColors() {
		presets();
		new ThemeEditor(ui, this, mode, again).draw();
		color("Touches spéciales", "cFn", picture.colors.special);
		color("Entrée", "cEnter", picture.colors.enter);
	}

	private void background() {
		boolean back = !prefs.getString("back", Shared.Defaults.BACK).isEmpty();
		ui.link(
			back ? "Changer le fond" : "Choisir un fond",
			"Image, GIF ou vidéo du téléphone",
			"",
			new Act() {
				void run() {
					startActivityForResult(
						document("*/*").putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", VIDEO + "/*" }),
						GROUND
					);
				}
			}
		);
		if (back) {
			ui.link(
				"Retirer le fond",
				"",
				"",
				new Act() {
					void run() {
						prefs.edit().remove("back").apply();
						Fond.file(Reglages.this).delete();
						show(page);
					}
				}
			);
		}
	}

	private void gifSites() {
		String last = "";
		for (final Web.Source s : Web.Source.values()) {
			if (s == Web.Source.MINE) continue;
			if (s.key != null && !s.key.equals(last)) {
				last = s.key;
				ui.link(
					"Clé " + s.name,
					s.ready(prefs) ? "Enregistrée" : "À ajouter pour chercher sur " + s.name,
					"",
					new Act() {
						void run() {
							key(s);
						}
					}
				);
			}
			if (s.ready(prefs)) ui.toggle(s.name + " : " + s.kind, "", "gif_" + s.name(), true);
		}
	}

	// ----- Extras -----

	private void clipboard() {
		settings.draw(mode, "clipboard");
	}

	private void voices() {
		settings.draw(mode, "voice");
	}

	/** What the Internet serves here, in a few words. */
	private String internet() {
		boolean gifs = Web.on(prefs);
		if (LanguageFiles.complete(this)) return gifs
			? Shared.FreshWords.ANDROID_FOR_GIFS
			: Shared.FreshWords.ANDROID_NEVER;
		return gifs ? Shared.FreshWords.ANDROID_FOR_WORDS_AND_GIFS : Shared.FreshWords.ANDROID_FOR_WORDS;
	}

	private void privacy() {
		ui.card("Vie privée");
		ui.note(
			"Rien de ce qui est tapé ne sort de l’appareil. Il garde, pour lui seul, les mots souvent écrits, les adresses e-mail, les textes copiés, les images copiées et celles ajoutées à « Mes images » ; chacun se vide ou se désactive dans sa page. Les statistiques de frappe, activées à l’origine, ne gardent que des nombres pour chaque jour : jamais le texte, ni l’application où il est écrit, ni rien d’un mot de passe ou d’un champ privé. Elles se désactivent et s’effacent dans « Statistiques de frappe ». Choisi comme correcteur d’Android, il lit le texte des autres applications pour y souligner les fautes, sans rien en garder. Les noms des contacts et des applications, si leur option est activée, restent dans sa mémoire vive et ne sont écrits nulle part. Un mot de passe copié, ou un texte qu’Android signale comme sensible, reste une heure dans l’historique, chiffré ; cette durée se change ou se coupe, et le clavier le propose dans les champs de mot de passe. Les mots de passe tapés ne sont gardés que si leur option est activée. L’écran verrouillé n’ajoute rien et ne montre rien. Hotstrings et suggestions sont coupées dans les champs de mot de passe."
		);
		ui.note(
			LanguageFiles.complete(this)
				? Shared.FreshWords.ANDROID_COMPLETE
				: Shared.FreshWords.PRIVACY + " " + Shared.FreshWords.ANDROID_STYLES
		);
		ui.card(Shared.FreshWords.ANDROID_GIF_SEARCH);
		ui.note(Shared.FreshWords.ANDROID_GIFS);
		ui.card(Shared.FreshWords.ANDROID_VOICES);
		ui.note(Shared.FreshWords.ANDROID_VOICE);
		try {
			ui.card("Version");
			ui.note(label() + " " + getPackageManager().getPackageInfo(getPackageName(), 0).versionName);
			ui.note("Autour des touches : " + Clavier.surroundings);
		} catch (PackageManager.NameNotFoundException x) {
			throw new IllegalStateException("own package", x);
		}
	}

	// ----- Files and permissions -----

	private static Intent document(String type) {
		return new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type);
	}

	/** The photos of the system, which gives the one chosen without any permission; its files before Android 13. */
	private static Intent photo() {
		return android.os.Build.VERSION.SDK_INT >= 33
			? new Intent(android.provider.MediaStore.ACTION_PICK_IMAGES).setType("image/*")
			: document("image/*");
	}

	/** Opens a file of another application, which may answer nothing or refuse. */
	private InputStream open(Uri u) throws IOException {
		InputStream in;
		try {
			in = getContentResolver().openInputStream(u);
		} catch (SecurityException e) {
			throw new IOException("accès refusé", e);
		}
		if (in == null) throw new IOException("fichier inaccessible");
		return in;
	}

	private byte[] read(Uri u) throws IOException {
		InputStream in = open(u);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		byte[] b = new byte[65536];
		int n;
		try {
			while ((n = in.read(b)) > 0) {
				o.write(b, 0, n);
				if (o.size() > FILE_MAX) throw new IOException("fichier trop gros");
			}
		} finally {
			in.close();
		}
		return o.toByteArray();
	}

	/**
	 * Puts a file behind the keys. The points of the photo a theme is made from are read first: one that cannot be read
	 * changes nothing.
	 */
	private void ground(Uri u, boolean makesTheme, boolean wallpaper) throws IOException {
		String m = getContentResolver().getType(u);
		if (m == null) m = "image/*";
		File part = new File(getFilesDir(), "fond.part");
		int[] points = null;
		try {
			ClipPictures.copy(open(u), part, GROUND_MAX);
			if (wallpaper) Wallpaper.shrink(part);
			if (makesTheme) points = ThemeCreation.points(part);
			if (!part.renameTo(Fond.file(this))) throw new IOException("copie impossible");
		} finally {
			// Refused halfway, a film would stay on the phone for nothing.
			part.delete();
		}
		SharedPreferences.Editor e = prefs
			.edit()
			.putString(
				"back",
				wallpaper ? Wallpaper.KIND : m.startsWith(VIDEO + "/") ? "video" : m.equals("image/gif") ? "gif" : "image"
			)
			.putLong("backAt", System.currentTimeMillis());
		if (wallpaper) {
			Wallpaper.straight(e);
			e.putLong(Wallpaper.KNOWN, Wallpaper.now(this));
		}
		if (prefs.getInt("solid", Shared.Defaults.SOLID) == 100) e.putInt("solid", 60);
		e.apply();
		if (points != null) ThemeCreation.taken(ui, points);
	}

	@Override
	protected void onActivityResult(int q, int r, Intent d) {
		super.onActivityResult(q, r, d);
		if (q == MemesPage.ASKED && r == RESULT_OK && d != null) {
			new MemesPage(this, ui, again).chosen(d);
			return;
		}
		if (r != RESULT_OK || d == null || d.getData() == null) return;
		try {
			if (q == LAYOUT) Store.choose(this, Store.importLayout(this, "", read(d.getData())));
			else if (q == GROUND) ground(d.getData(), false, false);
			else if (q == PHOTO || q == WALLPAPER) {
				ground(d.getData(), true, q == WALLPAPER);
				recreate();
				return;
			} else if (q == EMOJIS) {
				InputStream in = open(d.getData());
				try {
					EmojiStyle.keep(this, in);
				} finally {
					in.close();
				}
			} else if (words.chosen(q, d.getData()) || backup.chosen(q, d.getData())) return;
			show(page);
		} catch (IOException e) {
			ui.say("Rien n’a changé : " + e.getMessage());
		} catch (JSONException e) {
			ui.say("Fichier refusé : " + e.getMessage());
		}
	}

	@Override
	public void onRequestPermissionsResult(int q, String[] p, int[] r) {
		if (r.length == 0) {
			// Left without an answer: the switch goes back to what is.
			if (q == PHOTOS) show(page);
			return;
		}
		boolean ok = r[0] == PackageManager.PERMISSION_GRANTED;
		if (q == PHOTOS && !ok) {
			ui.say("Sans l’accès à toutes les photos, la capture ne peut pas être proposée");
			// Refused for good, Android does not even ask: its own page of the application opens.
			if (!shouldShowRequestPermissionRationale(Captures.PERMISSION)) startActivity(
				new Intent(
					android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
					android.net.Uri.fromParts("package", getPackageName(), null)
				)
			);
		}
		if (q == PHOTOS) show(page);
		if (q == CONTACTS) {
			if (!ok) ui.say("Sans l’accès aux contacts, leurs noms restent inconnus du clavier");
			// Written again when it is granted: the keyboard then reads them.
			prefs.edit().remove(Names.CONTACTS).apply();
			prefs.edit().putBoolean(Names.CONTACTS, ok).apply();
			show(page);
		}
		if (q == MICRO) {
			ui.say(ok ? "Micro autorisé" : "Micro refusé : la dictée ne marchera pas");
			show(page);
		}
	}

	/** Whether the page is still the one onCreate() made. */
	private boolean fresh = true;

	@Override
	protected void onResume() {
		super.onResume();
		prefs.registerOnSharedPreferenceChangeListener(this);
		LanguageFiles.sync(this);
		EmojiStyle.sync(this);
		picture.setLayout(Store.layout(this));
		redraw();
		ground.live(true);
		// The page was just made: making it again would double the opening.
		if ((page == MENU || wide) && !fresh) show(page);
		fresh = false;
	}

	@Override
	protected void onPause() {
		prefs.unregisterOnSharedPreferenceChangeListener(this);
		ground.live(false);
		super.onPause();
	}

	@Override
	public void onWindowFocusChanged(boolean f) {
		super.onWindowFocusChanged(f);
		if (f && !seen && (page == MENU || wide)) menu();
		seen = f;
	}

	@Override
	public void onSharedPreferenceChanged(SharedPreferences p, String key) {
		search.forget();
		if (key == null || key.equals("layout") || key.startsWith("own_")) picture.setLayout(Store.layout(this));
		if (Feel.concerns(key)) picture.feel.tried(Feel.Touch.LETTER);
		redraw();
	}
}

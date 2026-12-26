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
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;

/** The page of the app: a menu whose every line opens its own page; both stand side by side on a wide screen. */
public final class Reglages
	extends Activity
	implements SharedPreferences.OnSharedPreferenceChangeListener, KeyboardView.Host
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
		APPS = 19;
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
	};
	/** The width of the menu beside a page, and of the readable column, in dp. */
	private static final int MENU_DP = 300,
		COLUMN_DP = 680;
	private static final int GROUND = 1,
		PHOTOS = 2,
		MICRO = 3,
		LAYOUT = 4,
		SAVE = 5,
		RESTORE = 6;
	private static final String VIDEO = "video";
	private static final long GROUND_MAX = 60L << 20;
	private static final int FILE_MAX = 8 << 20;

	private Ui ui;
	private Dialogues ask;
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
	/** Under Android 11, what covers more than this at the bottom is a keyboard. */
	private static final int KEYBOARD_DP = 100;
	private Fond ground;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		Known.mend(this);
		prefs = Store.prefs(this);
		ui = new Ui(this);
		ask = new Dialogues(ui);
		wide = getResources().getDisplayMetrics().widthPixels / ui.dp >= Store.WIDE;
		page = b == null ? (wide ? LAYOUTS : MENU) : b.getInt("page");
		if (wide && page == MENU) page = LAYOUTS;
		mode = b == null ? Mode.now(prefs, wide) : Mode.valueOf(b.getString("mode"));
		int all = getResources().getDisplayMetrics().widthPixels,
			left = wide ? ui.px(MENU_DP) : all,
			rest = wide ? all - left : all;
		menu = column(left);
		menus = new ScrollView(this);
		menus.addView(menu);
		body = column(rest);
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
			back.setOnClickListener(go(MENU));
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
		ground = new Fond(this);
		picture = new KeyboardView(this, this);
		picture.preview(mode);
		picture.setLayout(Store.layout(this));
		frame.addView(ground, new ViewGroup.LayoutParams(-1, -1));
		frame.addView(picture, new ViewGroup.LayoutParams(-1, -2));
		LinearLayout root = new LinearLayout(this);
		root.setOrientation(LinearLayout.VERTICAL);
		root.setBackgroundColor(ui.page);
		root.setFitsSystemWindows(true);
		// The button floats over the settings, right above the picture when it is shown.
		FrameLayout over = new FrameLayout(this);
		over.addView(panes, new FrameLayout.LayoutParams(-1, -1));
		peek = new FrameLayout(this);
		peek.addView(
			new Ui.Picture(this, Icons.KEYS, ui.onHot, ui.px(26)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		ui.press(peek, ui.hot, ui.px(PEEK / 2));
		peek.setElevation(ui.px(6));
		peek.setOnClickListener(
			new Act() {
				void run() {
					prefs.edit().putBoolean(PREVIEW, !prefs.getBoolean(PREVIEW, false)).apply();
					picture();
				}
			}
		);
		FrameLayout.LayoutParams corner = new FrameLayout.LayoutParams(
			ui.px(PEEK),
			ui.px(PEEK),
			Gravity.BOTTOM | Gravity.END
		);
		corner.setMargins(0, 0, ui.px(16), ui.px(16));
		over.addView(peek, corner);
		scroll.setPadding(0, 0, 0, ui.px(PEEK + 24));
		scroll.setClipToPadding(false);
		root.addView(over, new LinearLayout.LayoutParams(-1, 0, 1));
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
	}

	/** Before Android 13; later versions ask `Back` instead. */
	@Override
	public void onBackPressed() {
		if (inside()) up();
		else super.onBackPressed();
	}

	/** Whether Back stays in the settings, rather than returning to the application before. */
	private boolean inside() {
		return (page == APPS && only != null) || (!wide && page != MENU);
	}

	/** One level up: from one application to all of them, from a page to the menu. */
	private void up() {
		boolean one = page == APPS && only != null;
		only = null;
		show(one ? APPS : MENU);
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
		ui.begin(body);
		title.setText(PAGES[i]);
		if (android.os.Build.VERSION.SDK_INT >= 28) right.setAccessibilityPaneTitle(PAGES[i]);
		if (both) states();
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
			case GESTURES:
				gestures();
				break;
			case LAYERS:
				layers();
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
				backup();
				break;
			case APPS:
				apps();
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
		scroll.post(
			new Runnable() {
				public void run() {
					scroll.scrollTo(0, same ? at : 0);
				}
			}
		);
	}

	private void picture() {
		boolean shown = prefs.getBoolean(PREVIEW, false);
		frame.setVisibility(shown && !typing ? View.VISIBLE : View.GONE);
		peek.setVisibility(typing ? View.GONE : View.VISIBLE);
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
		ground.refresh(picture.colors.back);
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
		TextView t = ui.text(label(), 24, ui.ink, true);
		t.setPadding(ui.px(6), ui.px(18), ui.px(6), 0);
		ui.put(t);
		boolean on = false;
		for (InputMethodInfo i : ime().getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
		String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
		boolean mine = on && now != null && now.startsWith(getPackageName() + "/");
		if (!mine) {
			ui.card("Mise en route");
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
		if (!wide) tryOut();
		if (prefs.getBoolean("captures", true) && !Captures.allowed(this)) {
			ui.menu("À autoriser");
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
		entry(BAR, prefs.getBoolean("bar", true) ? "Affichée" : "Masquée");
		entry(SIZE, "Hauteur, largeur, marges");
		entry(THEME, Palette.THEME_NAMES[Math.max(0, Arrays.asList(Palette.THEMES).indexOf(Palette.theme(prefs)))]);
		entry(
			STYLE,
			KeyboardView.LOOK_NAMES[
				Math.max(0, Arrays.asList(KeyboardView.LOOKS).indexOf(prefs.getString("look", KeyboardView.LOOKS[0])))
			]
		);
		int families = 0;
		for (Store.Family f : Store.FAMILIES) if (Store.family(this, f.id)) families++;
		int own = mine().size();
		ui.menu("Écriture");
		entry(TYPING, "Majuscule, appui long, corrections");
		entry(PAD, prefs.getBoolean(Pad.ON, true) ? "Codes, montants, téléphone, dates" : "Désactivé");
		entry(GESTURES, Gestes.any(prefs) ? "À deux et trois doigts" : "Aucun");
		entry(LAYERS, "Avec Majuscule ou AltGr");
		entry(HOTSTRINGS, families + " familles actives, " + own + (own > 1 ? " personnelles" : " personnelle"));
		int apart = 0;
		for (String a : PerApp.seen(prefs)) if (PerApp.set(prefs, a)) apart++;
		entry(
			APPS,
			apart == 0
				? "Une disposition, des aides à part"
				: apart + (apart > 1 ? " applications à part" : " application à part")
		);
		entry(SUGGESTIONS, prefs.getInt("tips", 3) == 0 ? "Désactivées" : "Mots et hotstrings");
		ui.menu("Outils");
		entry(CLIPS, "Historique, dernière capture");
		entry(GIFS, Web.on(prefs) ? "Activés, recherche par Internet" : "Désactivés");
		entry(VOICE, "Écrire en parlant, lire à voix haute");
		entry(BACKUP, "Exporter, importer, remettre d’origine");
		entry(PRIVACY, Web.on(prefs) ? "Internet : recherche de GIF seulement" : "Internet n’est jamais utilisé");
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
			"Changer de clavier",
			"",
			"",
			new Act() {
				void run() {
					ime().showInputMethodPicker();
				}
			}
		);
		if (wide) tryOut();
	}

	/** A field to try the keyboard, without leaving the page. */
	private void tryOut() {
		ui.card("Essai");
		ui.field("Écrire ici : bjr★, etait, mel…", true).setInputType(
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
		);
		ui.column().setPadding(ui.px(10), ui.px(2), ui.px(10), ui.px(6));
	}

	private void entry(int i, String now) {
		ui.entry(PAGE_ICONS[i], PAGES[i], now, wide && i == page, go(i));
	}

	// ----- Layout -----

	private void layouts() {
		final String id = prefs.getString("layout", Store.LAYOUT);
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
		String[] last = prefs.getString("last", "").split(",");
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
		ask.key(code);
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
		if (compact) follow(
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
		if (compact) {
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
			"Effacer un mot",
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
		final List<Bottom.Cell> cells = Bottom.keys(now);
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
		ui.card("Barre du haut");
		boolean bar = prefs.getBoolean("bar", true);
		ui.toggle(
			"Afficher la barre",
			"Sans elle, plus de suggestions ; les réglages s’ouvrent par l’icône de l’application sur l’écran d’accueil",
			"bar",
			true,
			again
		);
		if (bar) {
			ui.card("Ses boutons", "Quand il n’y a rien à proposer. La place manque ? Les premiers cèdent la leur.");
			ui.toggle("Bouton de la disposition", "", "barName", true);
			ui.toggle("Bouton des réglages", "", "barGear", true);
			ui.toggle(
				"Garder les boutons pendant la frappe",
				"Sinon, toute la barre va aux propositions ; la flèche à gauche les ramène",
				"barStay",
				false
			);
			ui.toggle(
				"Emojis toujours visibles",
				"Un bouton au bout de la barre, à côté des mots proposés",
				KeyboardView.EMOJI_STAYS,
				true
			);
			for (int i = 0; i < KeyboardView.TOOLS.length; i++) ui.toggle(
				KeyboardView.TOOL_NAMES[i],
				"",
				"tool" + i,
				KeyboardView.TOOLS_ON.contains(i)
			);
			ui.card("Taille");
			ui.slider("Hauteur de la barre", "", "barHeight", 48, 36, 64, 1);
		}
	}

	private void size() {
		String e = mode.key;
		ui.card("Taille et place");
		ui.slider("Hauteur des touches", "", "height" + e, 54, 34, 80, 1);
		ui.slider("Largeur du clavier", " %", "width" + e, 100, 55, 100, 1);
		ui.numbers(
			"Position",
			"Quand il n’occupe pas toute la largeur",
			"hand" + e,
			new int[] { 0, 1, 2 },
			new String[] { "Au centre", "À gauche", "À droite" },
			0
		);
		if (!mode.center(prefs).isEmpty()) ui.slider(
			"Marges des touches du milieu",
			"",
			"apart" + e,
			mode.apart(prefs),
			prefs.getInt("space", KeyboardView.SPACE),
			150,
			1
		);
		else if (mode != Mode.WHOLE) ui.slider("Écart entre les deux moitiés", " %", "gap" + e, mode.gap, 0, 35, 1);
		ui.slider("Marge sur les côtés", "", "side" + e, mode.side(prefs), 0, 80, 1);
		ui.slider("Marge sous le clavier", "", "below" + e, 4, 0, 80, 1);
		reset("height", "width", "hand", "gap", "side", "below", "apart");
		Stands.settings(ui, mode != Mode.NARROW, again);
	}

	// ----- Theme -----

	private void theme() {
		ui.card("Thème");
		themes();
		ui.card("Accent", "Une seule couleur ; ★, couches actives, touches mortes et réglages en prennent des teintes.");
		if (!Palette.dynamic(prefs)) {
			accents();
			color("Autre couleur d’accent", "cHot", picture.colors.accent);
		}
		ui.choice("Touche étoile", "", Dress.STAR, Dress.STARS, Dress.STAR_NAMES, Dress.STARS[0], again);
		String star = prefs.getString(Dress.STAR, Dress.STARS[0]);
		if (star.startsWith("shift") || star.equals("glow")) ui.choice(
			"Quand elle luit",
			"Sans raccourci, ★ répète la dernière lettre",
			KeyboardView.GLOW_WHEN,
			KeyboardView.GLOW_WHENS,
			KeyboardView.GLOW_WHEN_NAMES,
			KeyboardView.GLOW_WHENS[0],
			null
		);
		if (star.startsWith("shift")) ui.slider(
			"Lenteur de la lueur",
			" s",
			KeyboardView.GLOW_TURN,
			KeyboardView.GLOW_TURN_USUAL,
			6,
			60,
			2
		);
		if (star.startsWith("shift") || star.equals("glow")) ui.slider(
			"Force de la lueur",
			" %",
			KeyboardView.GLOW_FORCE,
			KeyboardView.GLOW_FORCE_USUAL,
			20,
			100,
			10
		);
		ui.choice(
			"Couleur d’Entrée",
			"L’accent reste à ★ et aux couches actives",
			Palette.ENTER,
			Palette.ENTERS,
			Palette.ENTER_NAMES,
			Palette.ENTERS[0],
			null
		);
		ui.slider("Force de la couleur d’Entrée", " %", "vivid", Palette.VIVID, Palette.VIVID_LEAST, 100, 1);
		if (!Palette.theme(prefs).equals("custom")) ui.slider(
			"Teinte des touches de commande",
			"",
			Palette.COMMANDS,
			Palette.DARKER,
			-100,
			100,
			10
		);
		if (Palette.theme(prefs).equals("custom")) {
			ui.card("Mes couleurs", "Une palette, puis chaque couleur au besoin.");
			presets();
			color("Fond", "cBack", picture.colors.back);
			color("Touches", "cKey", picture.colors.key);
			color("Touches spéciales", "cFn", picture.colors.special);
			color("Lettres", "cText", picture.colors.ink);
			color("Entrée", "cEnter", picture.colors.enter);
		}
		ui.card("Image de fond");
		boolean back = !prefs.getString("back", "").isEmpty();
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
			ui.slider("Assombrir le fond", " %", "veil", 25, 0, 90, 1);
			ui.slider("Opacité des touches", " %", "solid", 100, 0, 100, 1);
		}
	}

	private void style() {
		ui.card("Touches");
		ui.choice("Style", "", "look", KeyboardView.LOOKS, KeyboardView.LOOK_NAMES, KeyboardView.LOOKS[0], null);
		ui.slider("Arrondi", "", "round", KeyboardView.ROUND, 0, 30, 1);
		ui.choice(
			"Bordure",
			"Des touches, des suggestions et des textes copiés",
			Palette.EDGE,
			Palette.EDGES,
			Palette.EDGE_NAMES,
			Palette.EDGES[0],
			null
		);
		ui.slider("Épaisseur de la bordure", "", Palette.EDGE_WIDTH, Palette.EDGE_USUAL, 1, 4, 1);
		ui.slider("Espace entre les touches", "", "space", KeyboardView.SPACE, 0, 16, 1);
		ui.slider("Espace entre les lignes", "", "lines", KeyboardView.LINES, 0, 20, 1);
		ui.card("Lettres");
		ui.choice("Police", "", "font", KeyboardView.FONTS, KeyboardView.FONT_NAMES, KeyboardView.FONTS[0], null);
		ui.toggle("Lettres grasses", "", "heavy", false);
		ui.toggle("Toujours en capitales", "Sur le dessin seulement", "capitals", false);
		ui.slider("Taille des lettres", " %", "text", 100, 70, 140, 5);
		ui.toggle("Grossir la touche appuyée", "", "bubble", true);
		ui.toggle("Repères sous les index", "Le petit trait des claviers d’ordinateur", "bumps", false);
		ui.card(
			"Symboles dans les coins",
			"Ce que la touche écrit sur les autres couches. Moins il y en a, plus le clavier est calme."
		);
		ui.toggle("Signes avec Majuscule", "En haut à gauche, sur la ponctuation", KeyboardView.CORNER_SHIFT, true);
		ui.toggle("Signes avec AltGr", "En bas à droite", KeyboardView.CORNER_ALT, false);
		ui.toggle("Signes avec Majuscule et AltGr", "En haut à droite", KeyboardView.CORNER_BOTH, false);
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

	/** Every theme, drawn with its own colors. */
	private void themes() {
		List<View> all = new ArrayList<View>();
		for (int i = 0; i < Palette.themes(); i++) {
			final String id = Palette.THEMES[i];
			Palette p = Palette.of(this, id);
			boolean now = id.equals(Palette.theme(prefs));
			LinearLayout tile = new LinearLayout(this);
			tile.setOrientation(LinearLayout.VERTICAL);
			tile.setGravity(Gravity.CENTER);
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
			TextView name = ui.text(Palette.THEME_NAMES[i], 13, p.contrastOnBack(), now);
			name.setPadding(0, ui.px(5), 0, 0);
			tile.addView(name, new LinearLayout.LayoutParams(-2, -2));
			tile.setContentDescription("Thème " + Palette.THEME_NAMES[i]);
			tile.setSelected(now);
			tile.setOnClickListener(
				new Act() {
					void run() {
						prefs.edit().putString("theme", id).remove("cHot").apply();
						recreate();
					}
				}
			);
			all.add(tile);
		}
		grid(all, 3, ui.px(76));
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
			b.setOnClickListener(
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
			b.setOnClickListener(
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
		r.setOnClickListener(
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
		ui.card("Majuscule et AltGr", "Un appui vaut pour la touche suivante, deux appuis rapides gardent la couche.");
		ui.toggle("Couche tant que la touche est maintenue", "Relâcher Majuscule ou AltGr en sort", "momentary", false);
		ui.toggle("Majuscule en début de phrase", "", "caps", true);
		ui.card("Appui long et glissés d’un doigt");
		ui.slider("Durée de l’appui long", " ms", "hold", KeyboardView.HOLD_MS, 150, 800, 10);
		ui.toggle("Glisser sur une touche", "Vers le haut : majuscule. Vers le bas : AltGr", "swipe", false);
		ui.toggle("Glisser sur Espace", "Déplace le curseur", "glide", true);
		ui.card(
			"Précision",
			"Autour d’une lettre probable, un appui un peu à côté compte pour elle. Le centre de chaque touche reste toujours le sien."
		);
		ui.slider("Aide à la visée", " %", "reach", KeyboardView.REACH, 0, KeyboardView.REACH_MAX, 5);
		AimsPicture.settings(ui, AimsPicture.shown(ui, wide, this), again);
		ui.card("Corrections");
		ui.toggle("Deux espaces font un point", "", "point", true);
		ui.toggle("Effacer annule un remplacement", "Juste après une hotstring", "undo", true);
		ui.card("Retour");
		ui.toggle("Vibration", "", "vibrate", true);
		ui.toggle("Son des touches", "", "sound", false);
		ui.card("Clavier Bluetooth ou USB");
		ui.toggle("Même disposition sur ses touches", "", "physical", true);
	}

	private void gifs() {
		ui.card(
			"GIF et mèmes",
			"Une recherche dans la barre du haut, à côté des emojis. Elle passe par Internet : les derniers mots écrits, quatre au plus, y sont prêts, et partent vers le site choisi quand tu lances la recherche. Un champ privé, d’adresse ou de mot de passe n’en donne aucun."
		);
		ui.toggle("Activer les GIF", "", Web.ON, false, again);
		if (!Web.on(prefs)) return;
		ui.toggle("Contenu tout public", "Demandé aux sites, sans garantie", Web.SAFE, true);
		ui.card(
			"Sites",
			"Une clé gratuite se crée sur le site ; elle reste sur cet appareil et n’est pas dans la sauvegarde."
		);
		String last = "";
		for (final Web.Source s : Web.Source.values()) {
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

	private void key(final Web.Source s) {
		final EditText t = ui.field("Clé " + s.name, false);
		t.setText(prefs.getString(Web.KEY + s.key, ""));
		new AlertDialog.Builder(this)
			.setTitle("Clé " + s.name)
			.setView(t)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						prefs
							.edit()
							.putString(Web.KEY + s.key, t.getText().toString().trim())
							.apply();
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
		ui.card(
			"Pavé numérique",
			"Il s’ouvre seul quand un champ n’attend que des chiffres. « abc » revient aux lettres, et la barre propose le code qui vient d’être copié, même au milieu d’un message."
		);
		ui.toggle("L’ouvrir pour les chiffres", "", Pad.ON, true, again);
		if (!prefs.getBoolean(Pad.ON, true)) return;
		ui.choice("Ordre des chiffres", "", Pad.ORDER, Pad.ORDERS, Pad.ORDER_NAMES, Pad.ORDERS[0], again);
		ui.choice("Forme des touches", "", Pad.SHAPE, Pad.SHAPES, Pad.SHAPE_NAMES, Pad.SHAPES[0], again);
		ui.choice(
			"Colonnes des côtés",
			"Outils : lettres, presse-papiers, coller, tout sélectionner",
			Pad.SIDES,
			Pad.SIDE,
			Pad.SIDE_NAMES,
			Pad.SIDE[0],
			again
		);
		ui.choice(
			"Lettres sous les chiffres",
			"ABC, DEF…",
			Pad.LETTERS,
			Pad.LETTER,
			Pad.LETTER_NAMES,
			Pad.LETTER[0],
			again
		);
		ui.toggle(
			"Mélanger les chiffres d’un code secret",
			"Personne ne le devine à la place des doigts ; l’ordre change à chaque fois",
			Pad.MIXED,
			false
		);
		ui.card("Taille");
		ui.slider("Hauteur des touches", "", Pad.HEIGHT, Pad.HEIGHT_USUAL, 40, 90, 1);
		ui.slider("Taille des chiffres", " %", Pad.TEXT, Pad.TEXT_USUAL, 70, 180, 5);
		ui.card("Écran large");
		ui.slider("Largeur", " %", Pad.WIDTH, Pad.WIDTH_USUAL, 35, 100, 5);
		ui.choice("Place", "", Pad.PLACE, Pad.PLACES, Pad.PLACE_NAMES, Pad.PLACES[0], again);
	}

	private void suggestions() {
		ui.card(
			"Langues que j’écris",
			"La langue de la phrase est reconnue pendant la frappe : les mots proposés et les corrections la suivent."
		);
		for (String[] g : Predictor.LANGUAGES) ui.toggle(g[2], "", Predictor.LANGUAGE + g[0], Predictor.usual(this, g[0]));
		ui.card("Mots et hotstrings");
		ui.numbers(
			"Nombre de suggestions",
			"De chaque sorte",
			"tips",
			new int[] { 0, 1, 2, 3, 4, 5 },
			new String[] { "Aucune", "1", "2", "3", "4", "5" },
			3
		);
		ui.toggle("Remplir la barre", "Autant de mots que la largeur le permet", KeyboardView.FILLS, true);
		ui.toggle("Emojis du mot", "« chat » propose aussi 🐱", Clavier.EMOJI_TIPS, true);
		ui.toggle("Espace après une suggestion", "", "tipSpace", true);
		ui.toggle(
			"Agir sur le texte sélectionné",
			"Majuscules, guillemets, accents, espaces ; ★ en fait une hotstring",
			Selected.ON,
			true
		);
		if (android.os.Build.VERSION.SDK_INT >= Autofills.SINCE) ui.toggle(
			"Codes et mots de passe d’Android",
			"Ce que le téléphone propose pour ce champ, comme un code reçu par message. Le clavier ne le lit pas",
			Autofills.ON,
			true
		);
		ui.toggle("Montrer l’abréviation", "bjr★ → bonjour, au lieu de bonjour seul", "tipInput", false);
		ui.card(
			"Aspect des suggestions",
			"★ devant une hotstring : cette touche l’écrit tout de suite. ␣ devant une correction : Espace l’écrit. Les autres s’écrivent d’un appui."
		);
		ui.choice(
			"Touche qui l’écrit",
			"★ ou Espace, devant le mot",
			KeyboardView.TIP_KEY,
			KeyboardView.TIP_KEYS,
			KeyboardView.TIP_KEY_NAMES,
			KeyboardView.TIP_KEYS[0],
			null
		);
		ui.choice(
			"Suggestion seule",
			"",
			KeyboardView.TIP_PLACE,
			KeyboardView.TIP_PLACES,
			KeyboardView.TIP_PLACE_NAMES,
			KeyboardView.TIP_PLACES[0],
			null
		);
		ui.toggle(
			"Même arrondi que les touches",
			"",
			KeyboardView.TIP_AS_KEYS,
			true,
			new Act() {
				void run() {
					show(page);
				}
			}
		);
		if (!prefs.getBoolean(KeyboardView.TIP_AS_KEYS, true)) ui.slider(
			"Arrondi des suggestions",
			"",
			KeyboardView.TIP_ROUND,
			KeyboardView.ROUND,
			0,
			30,
			1
		);
		ui.card(
			"Correction automatique",
			"Un mot du dictionnaire n’est jamais changé, ni un nom propre, ni un mot que tu tapes souvent. Le mot qui sera écrit est en couleur dans la barre."
		);
		ui.choice(
			"Fautes de frappe et accents",
			"Effacer juste après rend ce qui était tapé",
			Clavier.CORRECT,
			Clavier.CORRECTS,
			Clavier.CORRECT_NAMES,
			Clavier.CORRECTS[0],
			null
		);
		ui.choice(
			"Audace",
			"Pour les corrections et les mots proposés",
			Predictor.BOLD,
			Predictor.BOLDS,
			Predictor.BOLD_NAMES,
			Predictor.BOLDS[1],
			null
		);
		ui.card(
			"Ce que je tape souvent",
			"Un mot tapé plusieurs fois est proposé ensuite. Tout reste dans l’application ; rien ne vient des mots de passe, des adresses ni des codes."
		);
		ui.toggle("Apprendre mes mots", "", Learned.ON, true, again);
		if (prefs.getBoolean(Learned.ON, true)) {
			ui.numbers(
				"Proposer un mot après",
				"",
				Learned.TIMES,
				new int[] { 1, 2, 3, 5 },
				new String[] { "1 fois", "2 fois", "3 fois", "5 fois" },
				Learned.TWICE
			);
			ui.toggle("Proposer aussi le mot suivant", "D’après ce qui suit d’habitude", Learned.NEXT, true);
			ui.choice(
				"Accepter la première proposition avec",
				"Effacer juste après rend ce qui était tapé",
				Learned.TAKE,
				Learned.TAKES,
				Learned.TAKE_NAMES,
				Learned.TAKES[0],
				null
			);
			final Learned learned = new Learned(this);
			ui.link(
				"Mots appris",
				"Voir, oublier",
				"" + learned.known().size(),
				new Act() {
					void run() {
						learned(learned);
					}
				}
			);
			if (!learned.banned().isEmpty()) ui.link(
				"Mots oubliés",
				"Plus jamais proposés, ni écrits par la correction",
				"" + learned.banned().size(),
				new Act() {
					void run() {
						banned(learned);
					}
				}
			);
		}
		ui.link(
			"Tout oublier",
			"",
			"",
			new Act() {
				void run() {
					Learned.clear(Reglages.this);
					relearn();
				}
			}
		);
		ui.card("Adresses e-mail");
		ui.toggle(
			"Reconnaître une adresse",
			"Dès le @ ou dans un champ prévu pour : ni majuscule au début, ni espace après",
			Mails.ON,
			true
		);
		ui.toggle("Proposer celles déjà tapées", "Gardées dans l’application seulement", Mails.LEARN, true);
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
		ui.card("Prédiction par IA");
		ui.note("Pas encore disponible sur Android. Elle aura ici son interrupteur et le choix du modèle.");
	}

	/** Tells the keyboard that the learned words changed here. */
	private void relearn() {
		prefs.edit().putLong(Clavier.LEARNED, System.currentTimeMillis()).apply();
		show(page);
	}

	/** The words sent away by a long press; a tap offers one again. */
	private void banned(final Learned learned) {
		final List<String> all = learned.banned();
		new AlertDialog.Builder(this)
			.setTitle("Un appui propose de nouveau le mot")
			.setItems(
				all.toArray(new String[0]),
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						learned.allow(all.get(i));
						relearn();
					}
				}
			)
			.setNegativeButton("Fermer", null)
			.show();
	}

	/** The learned words; a tap forgets one. */
	private void learned(final Learned learned) {
		final List<String> all = learned.known();
		if (all.isEmpty()) {
			ui.say("Aucun mot appris pour l’instant");
			return;
		}
		new AlertDialog.Builder(this)
			.setTitle("Un appui oublie le mot")
			.setItems(
				all.toArray(new String[0]),
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						learned.forget(all.get(i));
						relearn();
					}
				}
			)
			.setNegativeButton("Fermer", null)
			.show();
	}

	// ----- For one application -----

	/** The application whose choices are shown, or null for the list. */
	private String only;

	private void apps() {
		if (only != null) {
			app(only);
			return;
		}
		List<String> seen = PerApp.seen(prefs);
		ui.note(
			seen.isEmpty()
				? "Les applications où le clavier a servi apparaîtront ici."
				: "Une autre disposition, ou moins d’aides, dans une seule application. Cette liste reste sur le téléphone."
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
		List<String> last = new ArrayList<String>(
			Arrays.asList(prefs.getString("last", "ergopti,azerty,bepo,ergol,qwerty").split(","))
		);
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
		String[] fingers = { "Deux doigts", "Trois doigts" };
		for (int n = Gestes.FEWEST; n <= Gestes.MOST; n++) {
			ui.card(fingers[n - Gestes.FEWEST]);
			for (int m = 0; m < Gestes.MOVES.length; m++) gesture(n, m);
		}
		ui.note("Un appui à deux doigts peut se confondre avec une frappe très rapide : il est libre au départ.");
		ui.button(
			"Remettre d’origine",
			false,
			new Act() {
				void run() {
					SharedPreferences.Editor e = prefs.edit();
					for (int n = Gestes.FEWEST; n <= Gestes.MOST; n++) for (String m : Gestes.MOVES) e.remove(Gestes.key(n, m));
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
				String now = Layers.action(prefs, s[0], k[0]);
				action(
					Bottom.name(k[0]),
					now.equals(Gestes.NONE) ? usual[0] : Gestes.name(now),
					usual,
					now,
					Layers.key(s[0], k[0])
				);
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
		String now = Gestes.action(prefs, fingers, Gestes.MOVES[move]);
		action(Gestes.MOVE_NAMES[move], Gestes.name(now), Gestes.NAMES, now, Gestes.key(fingers, Gestes.MOVES[move]));
	}

	/** A line that chooses one of the actions, or a text of the user's own. */
	private void action(final String title, String shown, final String[] names, final String now, final String key) {
		ui.link(
			title,
			"",
			shown,
			new Act() {
				void run() {
					ui.pick(
						title,
						names,
						now.startsWith(Bottom.TEXT + "=") ? Gestes.IDS.length - 1 : Arrays.asList(Gestes.IDS).indexOf(now),
						new DialogInterface.OnClickListener() {
							public void onClick(DialogInterface d, int i) {
								d.dismiss();
								if (!Gestes.IDS[i].equals(Bottom.TEXT)) {
									prefs.edit().putString(key, Gestes.IDS[i]).apply();
									show(page);
								} else written(key, now);
							}
						}
					);
				}
			}
		);
	}

	/** Asks for the text an action writes. */
	private void written(final String key, String now) {
		LinearLayout v = new LinearLayout(this);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		final EditText t = ui.field("Texte à écrire", true);
		if (now.startsWith(Bottom.TEXT + "=")) t.setText(now.substring(Bottom.TEXT.length() + 1));
		new AlertDialog.Builder(this)
			.setTitle("Texte à écrire")
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						if (t.getText().length() > 0) prefs
							.edit()
							.putString(key, Bottom.TEXT + "=" + t.getText())
							.apply();
						show(page);
					}
				}
			)
			.show();
	}

	// ----- Hotstrings -----

	private List<String[]> mine() {
		List<String[]> r = new ArrayList<String[]>();
		for (String s : Store.mine(this).split("\n")) {
			int i = s.indexOf('=');
			if (i > 0) r.add(new String[] { s.substring(0, i).trim(), s.substring(i + 1).trim() });
		}
		return r;
	}

	private void keep(List<String[]> l) {
		StringBuilder b = new StringBuilder();
		for (String[] h : l) b.append(h[0]).append(" = ").append(h[1]).append('\n');
		prefs.edit().putString("mine", b.toString()).apply();
		show(page);
	}

	private void hotstrings() {
		ui.card(
			"Mes hotstrings",
			"Une abréviation, puis Espace ou une ponctuation, écrit le texte complet. Finie par ★, elle part tout de suite."
		);
		List<String[]> l = mine();
		for (int i = 0; i < l.size(); i++) {
			final int n = i;
			ui.link(
				l.get(i)[0],
				l.get(i)[1].replace("\\n", " ⏎ "),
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
		ui.toggle(
			"Entraînement",
			"Après un mot tapé en entier, la barre montre la hotstring qui l’aurait écrit et les touches gagnées",
			Lessons.ON,
			false
		);
		ui.card("Hotstrings fournies");
		for (Store.Family f : Store.FAMILIES) ui.toggle(f.name, f.hint, "family_" + f.id, Store.family(this, f.id));
		ui.link(
			"Chercher dans les hotstrings actives",
			"Par abréviation ou par texte",
			"",
			new Act() {
				void run() {
					search();
				}
			}
		);
	}

	/** Adds a hotstring, or changes the one at `n`. */
	private void one(final int n) {
		final List<String[]> l = mine();
		LinearLayout v = new LinearLayout(this);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.begin(v);
		final EditText a = ui.field("Abréviation, par exemple adr", false),
			t = ui.field("Texte complet", true);
		a.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		if (n >= 0) {
			a.setText(l.get(n)[0]);
			t.setText(l.get(n)[1].replace("\\n", "\n"));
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
						if (k.isEmpty() || s.isEmpty() || k.contains("=")) {
							ui.say(
								k.contains("=") ? "Une abréviation ne peut pas contenir =" : "Il faut une abréviation et un texte"
							);
							return;
						}
						String[] h = { k, s.replace("\n", "\\n") };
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

	private static final int FOUND = 100;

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
				r.setText(n == 0 ? "Aucune hotstring" : n > FOUND ? b + "… et " + (n - FOUND) + " autres" : b.toString());
			}
		};
		w.typed("");
		q.addTextChangedListener(w);
		new AlertDialog.Builder(this)
			.setTitle(all.size() + " hotstrings actives")
			.setView(v)
			.setPositiveButton("Fermer", null)
			.show();
	}

	// ----- Extras -----

	private void clipboard() {
		ui.card("Captures et presse-papiers");
		ui.toggle(
			"Proposer la dernière capture",
			"Pendant 3 minutes, un appui l’insère. Android demande l’accès aux photos : choisir « Toujours autoriser »",
			"captures",
			Captures.allowed(this),
			new Act() {
				void run() {
					if (prefs.getBoolean("captures", false)) requestPermissions(Captures.asked(), PHOTOS);
				}
			}
		);
		ui.toggle(
			"Coller sans mise en forme",
			"Ni gras, ni couleur, ni taille : seulement le texte",
			Clavier.PLAIN_PASTE,
			false
		);
		ui.numbers(
			"Garder les textes copiés",
			"Dans l’application seulement, sans les mots de passe signalés ; un code de 4 à 8 chiffres part après dix minutes",
			"clipDays",
			Clips.DAYS,
			Clips.NAMES,
			Clips.MONTH
		);
		ui.choice(
			"Présentation des copies",
			"Se change aussi depuis la page du presse-papiers",
			ClipPage.STYLE,
			ClipPage.STYLES,
			ClipPage.STYLE_NAMES,
			ClipPage.STYLES[0],
			null
		);
	}

	private void voices() {
		ui.card("Dictée");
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
		ui.choice(
			"Langue",
			"Aussi pour la lecture",
			"dictationLanguage",
			new String[] { "fr-FR", "en-US", "en-GB", "es-ES", "de-DE", "it-IT", "pt-PT" },
			new String[] {
				"Français",
				"Anglais (États-Unis)",
				"Anglais (Royaume-Uni)",
				"Espagnol",
				"Allemand",
				"Italien",
				"Portugais",
			},
			"fr-FR",
			null
		);
		ui.card("Lecture à voix haute");
		List<ResolveInfo> v = getPackageManager().queryIntentServices(new Intent("android.intent.action.TTS_SERVICE"), 0);
		who = new String[v.size() + 1];
		say = new String[who.length];
		who[0] = "";
		say[0] = "Celui d’Android";
		for (int i = 0; i < v.size(); i++) {
			who[i + 1] = v.get(i).serviceInfo.packageName;
			say[i + 1] = v.get(i).loadLabel(getPackageManager()).toString();
		}
		ui.choice("Moteur", "", "voiceEngine", who, say, "", null);
		ui.toggle("Voix par Internet", "Sinon, seules les voix du téléphone lisent", "voiceNetwork", false);
		ui.slider("Vitesse", " %", "voiceRate", 100, 50, 250, 10);
	}

	private void backup() {
		ui.card("Sauvegarde");
		ui.link(
			"Exporter les réglages",
			"Réglages, hotstrings et dispositions importées ; ni textes copiés, ni image de fond",
			"",
			new Act() {
				void run() {
					startActivityForResult(
						new Intent(Intent.ACTION_CREATE_DOCUMENT)
							.addCategory(Intent.CATEGORY_OPENABLE)
							.setType("application/json")
							.putExtra(Intent.EXTRA_TITLE, "reglages-clavier.json"),
						SAVE
					);
				}
			}
		);
		ui.link(
			"Importer des réglages",
			"Remplace ceux d’aujourd’hui",
			"",
			new Act() {
				void run() {
					startActivityForResult(document("*/*"), RESTORE);
				}
			}
		);
		ui.link(
			"Tout remettre d’origine",
			"",
			"",
			new Act() {
				void run() {
					new AlertDialog.Builder(Reglages.this)
						.setTitle("Tout remettre d’origine ?")
						.setMessage("Les réglages, les touches changées et les hotstrings personnelles seront effacés.")
						.setNegativeButton("Annuler", null)
						.setPositiveButton(
							"Effacer",
							new DialogInterface.OnClickListener() {
								public void onClick(DialogInterface d, int w) {
									prefs.edit().clear().apply();
									Aims.forget(Reglages.this);
									Fond.file(Reglages.this).delete();
									recreate();
								}
							}
						)
						.show();
				}
			}
		);
	}

	private void privacy() {
		ui.card("Vie privée");
		ui.note(
			"Rien de ce qui est tapé ne sort de l’appareil. Il garde, pour lui seul, les mots souvent écrits, les adresses e-mail et les textes copiés ; chacun se vide ou se désactive dans sa page. Les champs de mot de passe et l’écran verrouillé n’ajoutent rien et ne montrent rien. Internet ne sert qu’à la recherche de GIF, désactivée tant que tu ne l’actives pas : elle envoie alors les mots cherchés, et eux seuls, au site choisi. Hotstrings et suggestions sont coupées dans les champs de mot de passe."
		);
		ui.note(
			"La dictée et la lecture passent par le moteur choisi : celui d’Android et ceux des autres applications peuvent utiliser Internet."
		);
		try {
			ui.card("Version");
			ui.note(label() + " " + getPackageManager().getPackageInfo(getPackageName(), 0).versionName);
		} catch (PackageManager.NameNotFoundException x) {
			throw new IllegalStateException("own package", x);
		}
	}

	// ----- Files and permissions -----

	private static Intent document(String type) {
		return new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type);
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

	private void ground(Uri u) throws IOException {
		String m = getContentResolver().getType(u);
		if (m == null) m = "image/*";
		File part = new File(getFilesDir(), "fond.part");
		InputStream in = open(u);
		OutputStream out = new FileOutputStream(part);
		byte[] b = new byte[65536];
		int n;
		long all = 0;
		try {
			while ((n = in.read(b)) > 0) {
				all += n;
				if (all > GROUND_MAX) throw new IOException("fichier de plus de 60 Mo");
				out.write(b, 0, n);
			}
		} finally {
			in.close();
			out.close();
		}
		if (!part.renameTo(Fond.file(this))) throw new IOException("copie impossible");
		SharedPreferences.Editor e = prefs
			.edit()
			.putString("back", m.startsWith(VIDEO + "/") ? "video" : m.equals("image/gif") ? "gif" : "image")
			.putLong("backAt", System.currentTimeMillis());
		if (prefs.getInt("solid", 100) == 100) e.putInt("solid", 60);
		e.apply();
	}

	@Override
	protected void onActivityResult(int q, int r, Intent d) {
		super.onActivityResult(q, r, d);
		if (r != RESULT_OK || d == null || d.getData() == null) return;
		try {
			if (q == LAYOUT) Store.choose(this, Store.importLayout(this, "", read(d.getData())));
			else if (q == GROUND) ground(d.getData());
			else if (q == RESTORE) {
				int left = Backup.read(this, new String(read(d.getData()), "UTF-8"));
				ui.say(
					"Réglages importés" +
						(left == 0 ? "" : left == 1 ? ", sauf 1 que cette version ne connaît pas" : ", sauf " + left + " que cette version ne connaît pas")
				);
			} else if (q == SAVE) {
				OutputStream o = getContentResolver().openOutputStream(d.getData());
				if (o == null) throw new IOException("fichier inaccessible");
				try {
					o.write(Backup.write(this).getBytes("UTF-8"));
				} finally {
					o.close();
				}
				ui.say("Réglages exportés");
			}
			show(page);
		} catch (IOException e) {
			ui.say("Rien n’a changé : " + e.getMessage());
		} catch (JSONException e) {
			ui.say("Fichier refusé : " + e.getMessage());
		}
	}

	@Override
	public void onRequestPermissionsResult(int q, String[] p, int[] r) {
		if (r.length == 0) return;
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
		if (q == MICRO) {
			ui.say(ok ? "Micro autorisé" : "Micro refusé : la dictée ne marchera pas");
			show(page);
		}
	}

	@Override
	protected void onResume() {
		super.onResume();
		prefs.registerOnSharedPreferenceChangeListener(this);
		picture.setLayout(Store.layout(this));
		redraw();
		ground.live(true);
		if (page == MENU || wide) show(page);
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
		if (key == null || key.equals("layout") || key.startsWith("own_")) picture.setLayout(Store.layout(this));
		redraw();
	}

	// A picture types nothing.
	@Override
	public void touched(String v, float x, float y) {}

	@Override
	public void value(String v) {}

	@Override
	public void enter() {}

	@Override
	public void back() {}

	@Override
	public void move(int by) {}

	@Override
	public void tab() {}

	@Override
	public void nextKeyboard() {}

	@Override
	public void hide() {}

	@Override
	public void word() {}

	@Override
	public void emojis() {}

	@Override
	public void settings() {}

	@Override
	public void tool(int i) {}

	@Override
	public void voice() {}

	@Override
	public void speak() {}

	@Override
	public void clips() {}

	@Override
	public void paste(String text) {}

	@Override
	public void act(String action) {}
}

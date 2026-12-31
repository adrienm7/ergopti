package keyboard;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/** The page of copied texts: a search and filters over them, and what can be done with each. */
final class ClipPage extends Page implements ClipCell.Host, ClipChips.Host {

	interface Host extends Page.Host {
		void paste(String t);
		/** Gives a screenshot to the application. */
		void picture(Clips.Clip k);
		/** Gives several copies in their order; `join` stands between two texts that follow each other. */
		void give(List<Clips.Clip> all, String join);
		void share(Clips.Clip k);
	}

	/** Where a text the user wrote here goes. */
	private interface Answer {
		/** @param text What was written; null when it was given up. */
		void said(String text);
	}

	/** The setting of what stands between the copies pasted together, and its values. */
	static final String JOIN = "clipJoin";
	private static final String[] JOINS = Shared.Clipboard.JOINS_ID,
		JOIN_NAMES = Shared.Clipboard.JOINS_NAME,
		JOIN_TEXTS = Shared.Clipboard.JOINS_TEXT;
	private static final int LONGEST_NAME = Shared.Clipboard.LONGEST_NAME;

	/** The setting of the style, and its values in the order of ClipCell. */
	static final String STYLE = "clipStyle";
	static final String[] STYLES = Shared.Clipboard.STYLES_ID,
		STYLE_NAMES = Shared.Clipboard.STYLES_NAME;
	private static final String[] STYLE_ICONS = { Icons.CARDS, Icons.ROWS, Icons.DATES };
	/** What a search shows of the texts, and what an edit shows of the one it changes. */
	private static final int FOUND = 128,
		EDITED = 144;
	private static final int UNDO_MS = Shared.Tuning.CLIPS_UNDO_MS;

	private final Host host;
	private final Clips clips;
	private final ClipApps apps;
	private final ClipFilter filter = new ClipFilter();
	private final ClipChips chips;
	private final PageInput search, edited;
	private final Field field, editor;
	private final Picture clear, menu;
	private final LinearLayout top, editing;
	private final FrameLayout body;
	private final ListView list;
	private final TextView empty;
	private final int width;
	private ClipRows rows;
	private View undo;
	/** What becomes of the text being written over the keys; null while none is. */
	private Answer answer;
	/** The copies chosen together, in the order of the touches; and the line that pastes them. */
	private final List<Clips.Clip> several = new ArrayList<Clips.Clip>();
	private View choice;

	ClipPage(Context c, Clips clips, final Host host, Palette colors, int width) {
		super(c, colors, width);
		this.host = host;
		this.clips = clips;
		this.width = width;
		apps = new ClipApps(c);
		search = new PageInput(
			this,
			new Runnable() {
				public void run() {
					field.show();
					filter.typed(search.toString());
					found();
				}
			}
		);
		edited = new PageInput(
			this,
			new Runnable() {
				public void run() {
					editor.show();
				}
			}
		);
		top = row();
		addView(top, new LayoutParams(-1, (int) (TOUCH * dp)));
		top.addView(letters(host));
		field = new Field(search, Shared.Texts.CLIPS_SEARCH, Icons.SEARCH);
		Ui.tap(
			field,
			new OnClickListener() {
				public void onClick(View v) {
					search();
				}
			}
		);
		clear = new Picture(Icons.CROSS, Shared.Texts.KEYBOARD_CLOSE_SEARCH, colors.key);
		Ui.tap(
			clear,
			new OnClickListener() {
				public void onClick(View v) {
					browse();
				}
			}
		);
		top.addView(around(field, clear));
		top.addView(bin());
		menu = picture(
			Icons.CARDS,
			"Présentation",
			new OnClickListener() {
				public void onClick(View v) {
					options();
				}
			}
		);
		top.addView(menu);
		chips = new ClipChips(c, colors, apps, filter, gap, this);
		LayoutParams low = new LayoutParams(-1, (int) (TOUCH * dp));
		low.topMargin = low.bottomMargin = (int) ((-(TOUCH - ClipChips.HIGH) / 2) * dp);
		addView(chips, low);

		body = new FrameLayout(c);
		addView(body, new LayoutParams(-1, 0, 1));
		list = new ListView(c);
		list.setDivider(null);
		list.setDividerHeight(gap);
		list.setSelector(new android.graphics.drawable.ColorDrawable(0));
		list.setItemsCanFocus(true);
		body.addView(list, new FrameLayout.LayoutParams(-1, -1));
		empty = new TextView(c);
		empty.setTextSize(16);
		empty.setTextColor(colors.contrastOnBack());
		empty.setGravity(Gravity.CENTER);
		empty.setPadding(gap, 0, gap, 0);
		empty.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		body.addView(empty, new FrameLayout.LayoutParams(-1, -1));

		editing = new LinearLayout(c);
		editing.setOrientation(VERTICAL);
		apart(editing, gap);
		editing.setVisibility(GONE);
		addView(editing, new LayoutParams(-1, 0, 1));
		editor = new Field(edited, "Texte à modifier", null);
		editor.setOnClickListener(null);
		edit(host);
		styled();
		clips.prepare();
	}

	/** The part that changes a text: two buttons, then the text, above the keys. */
	private void edit(final Host host) {
		LinearLayout l = row();
		l.addView(
			button(
				"Annuler",
				"Annuler la modification",
				new OnClickListener() {
					public void onClick(View v) {
						edited(null);
					}
				}
			)
		);
		l.addView(new View(getContext()), new LayoutParams(0, 1, 1));
		l.addView(
			button(
				"Enregistrer",
				"Enregistrer la modification",
				new OnClickListener() {
					public void onClick(View v) {
						edited(edited.toString());
					}
				}
			)
		);
		editing.addView(l, new LayoutParams(-1, (int) (TOUCH * dp)));
		editing.addView(editor, new LayoutParams(-1, 0, 1));
	}

	private int style() {
		return Math.max(
			0,
			java.util.Arrays.asList(STYLES).indexOf(Store.prefs(getContext()).getString(STYLE, Shared.Defaults.CLIP_STYLE))
		);
	}

	/** Starts again with the style chosen. */
	private void styled() {
		rows = new ClipRows(getContext(), colors, clips, apps, style(), width - 2 * gap, gap, this);
		list.setAdapter(rows);
		fill();
	}

	private void fill() {
		found();
		chips.show(clips.all, clips.groups());
	}

	/** Shows the copies asked. The filters above them do not depend on the words typed. */
	private void found() {
		List<Clips.Clip> l = filter.of(clips.all);
		rows.show(l);
		empty.setVisibility(l.isEmpty() ? VISIBLE : GONE);
		empty.setText(
			!l.isEmpty()
				? ""
				: filter.empty()
					? "Rien de copié pour l’instant."
					: "Aucune copie ne correspond à cette recherche."
		);
	}

	@Override
	public void filtered() {
		fill();
		list.setSelection(0);
	}

	@Override
	int height() {
		int above = gap + line(TOUCH);
		return answer == null ? above + line(ClipChips.HIGH) + line(FOUND) : above + line(EDITED);
	}

	@Override
	void entered() {
		if (answer != null && lines) edited.commitText("\n", 1);
		else if (answer != null) edited(edited.toString());
		else {
			List<Clips.Clip> l = filter.of(clips.all);
			if (!l.isEmpty()) take(l.get(0));
		}
	}

	private void search() {
		if (clear.getVisibility() == VISIBLE) return;
		clear.setVisibility(VISIBLE);
		field.live(true);
		host.typing(search);
	}

	private void browse() {
		clear.setVisibility(GONE);
		field.live(false);
		search.set("");
		host.typing(null);
	}

	// ----- What a day, a style and a text offer -----

	/** Each day when something was copied, in place of the texts until one is chosen. */
	@Override
	public void pickDay() {
		final ScrollView s = new ScrollView(getContext());
		s.setBackgroundColor(colors.back);
		s.setClickable(true);
		LinearLayout l = new LinearLayout(getContext());
		l.setOrientation(VERTICAL);
		apart(l, gap);
		for (final Map.Entry<Long, Integer> d : ClipFilter.days(clips.all).entrySet()) {
			int n = d.getValue();
			String name = ClipTimes.day(d.getKey()) + " · " + n + (n > 1 ? " copies" : " copie");
			TextView t = button(
				name,
				name,
				new OnClickListener() {
					public void onClick(View v) {
						body.removeView(s);
						filter.day(d.getKey());
						filtered();
					}
				}
			);
			l.addView(t, new LayoutParams(-1, (int) (TOUCH * dp)));
		}
		s.addView(l);
		if (l.getChildCount() > 0) cover(body, s);
	}

	private void options() {
		ClipMenu m = new ClipMenu(getContext(), colors, menu);
		for (int i = 0; i < STYLES.length; i++) {
			final String id = STYLES[i];
			m.add(
				STYLE_ICONS[i],
				STYLE_NAMES[i],
				i == style(),
				new Runnable() {
					public void run() {
						Store.prefs(getContext()).edit().putString(STYLE, id).apply();
						styled();
					}
				}
			);
		}
		m.add(
			Icons.EDIT,
			"Écrire un texte à garder",
			false,
			new Runnable() {
				public void run() {
					write();
				}
			}
		);
		if (pinned().size() > 1) m.add(
			Icons.SORT,
			Shared.Texts.CLIPS_ORDER,
			false,
			new Runnable() {
				public void run() {
					order();
				}
			}
		);
		m.over(this, body);
	}

	/** Empties the clipboard at once; held, it offers to empty the pinned ones too. */
	private Picture bin() {
		final Picture p = picture(
			Icons.TRASH,
			Shared.Texts.CLIPS_EMPTY,
			new OnClickListener() {
				public void onClick(View v) {
					empty(false);
				}
			}
		);
		p.setOnLongClickListener(
			new OnLongClickListener() {
				public boolean onLongClick(View v) {
					new ClipMenu(getContext(), colors, p)
						.add(
							Icons.TRASH,
							Shared.Texts.CLIPS_EMPTY_ALL,
							false,
							new Runnable() {
								public void run() {
									empty(true);
								}
							}
						)
						.over(ClipPage.this, body);
					return true;
				}
			}
		);
		return p;
	}

	/** Empties the history and the clipboard of Android together, and offers to take both back. */
	private void empty(boolean pinned) {
		final List<Clips.Clip> l = clips.clear(pinned);
		final android.content.ClipData last = clips.leave();
		if (several.removeAll(l)) chosen();
		fill();
		if (l.isEmpty() && last == null) {
			offer(Shared.Texts.CLIPS_EMPTY_ALREADY, null);
			return;
		}
		offer(
			Shared.Texts.CLIPS_EMPTIED,
			new Runnable() {
				public void run() {
					clips.restore(l);
					if (last != null) clips.back(last);
				}
			}
		);
	}

	private List<Clips.Clip> pinned() {
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : new ClipFilter().of(clips.all)) if (k.pinned) l.add(k);
		return l;
	}

	/** The pinned ones as lines to drag, in place of the cards until the user is done. */
	private void order() {
		final View[] o = new View[1];
		TextView done = button(
			"Terminé",
			Shared.Texts.CLIPS_ORDER_DONE,
			new OnClickListener() {
				public void onClick(View v) {
					body.removeView(o[0]);
					clips.save();
					fill();
				}
			}
		);
		o[0] = new ClipOrder(getContext(), colors, pinned(), gap, done);
		cover(body, o[0]);
	}

	@Override
	public int place(Clips.Clip k) {
		return several.indexOf(k) + 1;
	}

	@Override
	public void take(Clips.Clip k) {
		if (!several.isEmpty()) {
			choose(k);
			return;
		}
		clips.used();
		if (k.picture.isEmpty()) host.paste(given(k));
		else host.picture(k);
	}

	/** The text a touch pastes: its links lose their trackers when the user chose so. */
	private String given(Clips.Clip k) {
		return ClipLinks.given(Store.prefs(getContext()), k.text);
	}

	/** Pastes this text in place of the whole copy. */
	private Runnable pastes(final String text) {
		return new Runnable() {
			public void run() {
				clips.used();
				host.paste(text);
			}
		};
	}

	/** What the copy holds, and its other form when it has trackers: each line shows what it pastes. */
	private void parts(ClipMenu m, final Clips.Clip k, final View near) {
		if (Clips.masked(Store.prefs(getContext()), k)) {
			m.add(
				Icons.SEARCH,
				"Afficher",
				false,
				new Runnable() {
					public void run() {
						k.shown = true;
						fill();
					}
				}
			);
			return;
		}
		if (!k.picture.isEmpty()) return;
		String clean = ClipLinks.clean(k.text);
		boolean cleans = !given(k).equals(k.text);
		if (!clean.equals(k.text)) m.line(
			cleans ? "Coller comme copié" : "Coller sans les traceurs",
			Clips.brief(cleans ? k.text : clean),
			false,
			pastes(cleans ? k.text : clean)
		);
		final List<ClipParts.Part> l = ClipParts.of(given(k));
		if (!l.isEmpty()) m.add(
			Icons.CUT,
			Shared.Texts.CLIPS_PASTE_PART,
			false,
			new Runnable() {
				public void run() {
					ClipMenu p = new ClipMenu(getContext(), colors, near);
					for (ClipParts.Part x : l) p.add(x.kind.icon, x.text, false, pastes(x.text));
					p.over(ClipPage.this, body);
				}
			}
		);
	}

	@Override
	public void actions(final Clips.Clip k, final View near) {
		ClipMenu m = new ClipMenu(getContext(), colors, near);
		parts(m, k, near);
		m.add(
			Icons.PIN,
			k.pinned ? Shared.Texts.CLIPS_UNPIN : "Épingler",
			false,
			new Runnable() {
				public void run() {
					pin(k);
				}
			}
		);
		m.add(
			Icons.CARDS,
			"En choisir plusieurs",
			!several.isEmpty(),
			new Runnable() {
				public void run() {
					choose(k);
				}
			}
		);
		if (k.picture.isEmpty()) m.add(
			Icons.EDIT,
			"Modifier",
			false,
			new Runnable() {
				public void run() {
					change(k);
				}
			}
		);
		m.add(
			Icons.TRASH,
			"Supprimer",
			false,
			new Runnable() {
				public void run() {
					delete(k);
				}
			}
		);
		m.add(
			Icons.SHARE,
			"Partager",
			false,
			new Runnable() {
				public void run() {
					host.share(k);
				}
			}
		);
		// Those of « Mes images » are not encrypted.
		if (!k.picture.isEmpty() && !k.sensitive) m.add(
			Icons.PICTURE,
			"Garder dans mes images",
			false,
			new Runnable() {
				public void run() {
					meme(k);
				}
			}
		);
		m.add(
			Icons.TYPE,
			k.name.isEmpty() ? "Nommer" : Shared.Texts.CLIPS_RENAME,
			false,
			new Runnable() {
				public void run() {
					sure(
						Collections.singletonList(k),
						near,
						new Runnable() {
							public void run() {
								name(k);
							}
						}
					);
				}
			}
		);
		m.add(
			Icons.FLAG,
			"Groupe",
			false,
			new Runnable() {
				public void run() {
					final List<Clips.Clip> one = new ArrayList<Clips.Clip>(Collections.singletonList(k));
					sure(
						one,
						near,
						new Runnable() {
							public void run() {
								group(one, near);
							}
						}
					);
				}
			}
		);
		m.over(this, body);
	}

	/** Keeping a sensitive copy without a limit of time is asked, whatever leads there: a pin, a name or a group. */
	private void sure(List<Clips.Clip> l, View near, final Runnable then) {
		boolean asks = false;
		for (Clips.Clip k : l) asks |= k.sensitive && !k.pinned;
		if (!asks) {
			then.run();
			return;
		}
		new ClipMenu(getContext(), colors, near)
			.title("Garder cette copie sensible sans limite de temps ?")
			.said("Elle reste chiffrée sur ce téléphone.")
			.add(Icons.PIN, "La garder", false, then)
			.add(
				Icons.CROSS,
				"Non",
				false,
				new Runnable() {
					public void run() {
						fill();
					}
				}
			)
			.over(this, body);
	}

	@Override
	public void pin(final Clips.Clip k) {
		sure(
			Collections.singletonList(k),
			menu,
			new Runnable() {
				public void run() {
					pinned(k);
				}
			}
		);
	}

	private void pinned(final Clips.Clip k) {
		k.pinned = !k.pinned;
		clips.save();
		fill();
		offer(
			k.pinned ? "Épinglé" : "Plus épinglé",
			new Runnable() {
				public void run() {
					k.pinned = !k.pinned;
					clips.save();
				}
			}
		);
	}

	@Override
	public void delete(Clips.Clip k) {
		if (several.remove(k)) chosen();
		List<Clips.Clip> l = new ArrayList<Clips.Clip>(Collections.singletonList(k));
		clips.remove(l);
		removed(l);
	}

	/** Adds a copy to those to paste together, or takes it out. */
	private void choose(Clips.Clip k) {
		if (!several.remove(k)) several.add(k);
		chosen();
		fill();
	}

	/** The line under the texts: how many are chosen, and what to do with them. */
	private void chosen() {
		if (choice != null) body.removeView(choice);
		if (undo != null) body.removeView(undo);
		choice = null;
		int high = (int) (TOUCH * dp) + 3 * gap;
		list.setPadding(0, 0, 0, several.isEmpty() ? 0 : high);
		list.setClipToPadding(false);
		if (several.isEmpty()) return;
		LinearLayout l = row();
		l.setBackground(floating(getContext(), colors));
		l.setElevation(6 * dp);
		int n = several.size();
		l.addView(
			button(
				"Annuler",
				"Ne plus rien choisir",
				new OnClickListener() {
					public void onClick(View v) {
						several.clear();
						chosen();
						fill();
					}
				}
			)
		);
		l.addView(new View(getContext()), new LayoutParams(0, 1, 1));
		final Picture more = picture(Icons.DIALS, "Autres actions sur les copies choisies", null);
		Ui.tap(
			more,
			new OnClickListener() {
				public void onClick(View v) {
					together(more);
				}
			}
		);
		l.addView(more);
		String name = n > 1 ? "Coller les " + n : "Coller";
		TextView paste = button(
			name,
			picturesChosen() > 0
				? n > 1
					? "Coller les " + n + " copies choisies"
					: "Coller l’image choisie"
				: n > 1
					? "Coller les " + n + " textes choisis. " + JOIN_NAMES[join()]
					: "Coller le texte choisi",
			new OnClickListener() {
				public void onClick(View v) {
					pasted();
				}
			}
		);
		paste.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		l.addView(paste);
		l.setPadding(gap, gap, gap, gap);
		body.addView(l, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
		choice = l;
	}

	private int picturesChosen() {
		int n = 0;
		for (Clips.Clip k : several) if (!k.picture.isEmpty()) n++;
		return n;
	}

	private int join() {
		return Math.max(
			0,
			java.util.Arrays.asList(JOINS).indexOf(Store.prefs(getContext()).getString(JOIN, Shared.Defaults.CLIP_JOIN))
		);
	}

	/** What else can be done with the copies chosen: what stands between them, their group, and their end. */
	private void together(View near) {
		ClipMenu m = new ClipMenu(getContext(), colors, near);
		// Nothing stands between pictures.
		boolean texts = picturesChosen() < several.size();
		if (texts) m.title("Coller ensemble");
		for (int i = 0; texts && i < JOINS.length; i++) {
			final String id = JOINS[i];
			m.line(
				JOIN_NAMES[i],
				"",
				i == join(),
				new Runnable() {
					public void run() {
						Store.prefs(getContext()).edit().putString(JOIN, id).apply();
						chosen();
					}
				}
			);
		}
		final List<Clips.Clip> l = new ArrayList<Clips.Clip>(several);
		m.title("Ranger");
		m.add(
			Icons.FLAG,
			"Groupe",
			false,
			new Runnable() {
				public void run() {
					sure(
						l,
						choice,
						new Runnable() {
							public void run() {
								group(l, choice);
							}
						}
					);
				}
			}
		);
		m.add(
			Icons.TRASH,
			"Supprimer",
			false,
			new Runnable() {
				public void run() {
					clips.remove(l);
					removed(l);
				}
			}
		);
		m.over(this, body);
	}

	private void pasted() {
		List<Clips.Clip> l = new ArrayList<Clips.Clip>(several);
		clips.used();
		several.clear();
		host.give(l, JOIN_TEXTS[join()]);
	}

	private void removed(final List<Clips.Clip> l) {
		if (several.removeAll(l)) chosen();
		fill();
		if (l.isEmpty()) return;
		offer(
			l.size() == 1 ? "Copie supprimée" : l.size() + " copies supprimées",
			new Runnable() {
				public void run() {
					clips.restore(l);
				}
			}
		);
	}

	/** Changes the text of a copy. */
	private void change(final Clips.Clip k) {
		ask(
			"Texte à modifier",
			k.text,
			true,
			new Answer() {
				public void said(String text) {
					final String was = k.text;
					if (text.trim().isEmpty() || text.equals(was)) return;
					k.write(text);
					clips.save();
					offer(
						"Copie modifiée",
						new Runnable() {
							public void run() {
								k.write(was);
								clips.save();
							}
						}
					);
				}
			}
		);
	}

	/** Writes a text to keep, without copying it anywhere. */
	private void write() {
		ask(
			"Texte à garder",
			"",
			true,
			new Answer() {
				public void said(String text) {
					if (!text.trim().isEmpty()) name(clips.keep(text));
				}
			}
		);
	}

	/** Gives a copy the name that finds it from the suggestions. */
	private void name(final Clips.Clip k) {
		ask(
			Shared.Texts.CLIPS_NAMED,
			k.name,
			false,
			new Answer() {
				public void said(String text) {
					sorted(k, cut(text), k.group);
				}
			}
		);
	}

	/** Keeps a copied picture among the user's own, under the words that will find it (Memes). */
	private void meme(final Clips.Clip k) {
		ask(
			"Mots pour retrouver l’image, comme « chat content »",
			"",
			false,
			new Answer() {
				public void said(final String words) {
					final android.os.Handler hand = new android.os.Handler(android.os.Looper.getMainLooper());
					new Thread("picture") {
						@Override
						public void run() {
							String wrong = null;
							try {
								Memes.add(getContext(), new java.io.FileInputStream(clips.picture(k)), words);
							} catch (java.io.IOException e) {
								wrong = "Rien n’a changé : " + e.getMessage();
							}
							final String said = wrong == null ? "Gardée dans « Mes images »" : wrong;
							hand.post(
								new Runnable() {
									public void run() {
										offer(said, null);
									}
								}
							);
						}
					}.start();
				}
			}
		);
	}

	private void newGroup(final List<Clips.Clip> l) {
		ask(
			"Nom du groupe",
			"",
			false,
			new Answer() {
				public void said(String text) {
					grouped(l, cut(text));
				}
			}
		);
	}

	private static String cut(String name) {
		String s = name.trim();
		return s.length() > LONGEST_NAME ? s.substring(0, LONGEST_NAME).trim() : s;
	}

	private void sorted(Clips.Clip k, String name, String group) {
		k.sort(name, group);
		clips.save();
		fill();
	}

	private void grouped(List<Clips.Clip> l, String group) {
		for (Clips.Clip k : l) k.sort(k.name, group);
		if (!clips.groups().contains(filter.group)) filter.group = null;
		several.clear();
		chosen();
		clips.save();
		fill();
	}

	/** The groups there are, one to make, and none. */
	private void group(final List<Clips.Clip> l, View near) {
		ClipMenu m = new ClipMenu(getContext(), colors, near).title("Groupe");
		String now = l.size() == 1 ? l.get(0).group : "";
		for (final String g : clips.groups())
			m.add(
				Icons.FLAG,
				g,
				g.equals(now),
				new Runnable() {
					public void run() {
						grouped(l, g);
					}
				}
			);
		m.add(
			Icons.EDIT,
			"Nouveau groupe",
			false,
			new Runnable() {
				public void run() {
					newGroup(l);
				}
			}
		);
		if (!now.isEmpty() || l.size() > 1) m.add(
			Icons.CROSS,
			"Aucun groupe",
			false,
			new Runnable() {
				public void run() {
					grouped(l, "");
				}
			}
		);
		m.over(this, body);
	}

	/** Whether Enter starts a line in what is written, or ends it. */
	private boolean lines;

	/** Lets the keys write a text here, above them. */
	private void ask(String what, String text, boolean lines, Answer then) {
		answer = then;
		this.lines = lines;
		show(false);
		editor.hint(what);
		edited.set(text);
		editor.live(true);
		host.typing(edited);
	}

	/** Leaves the edit, with the new text or without any change. */
	private void edited(String text) {
		Answer to = answer;
		answer = null;
		editor.live(false);
		show(true);
		boolean searching = clear.getVisibility() == VISIBLE;
		host.typing(searching ? search : null);
		if (text != null) to.said(text);
		fill();
	}

	private void show(boolean all) {
		int v = all ? VISIBLE : GONE;
		top.setVisibility(v);
		chips.setVisibility(v);
		body.setVisibility(v);
		editing.setVisibility(all ? GONE : VISIBLE);
	}

	/** Says what was done, with a button that takes it back for some seconds; none when `back` is null. */
	private void offer(String done, final Runnable back) {
		if (undo != null) body.removeView(undo);
		final LinearLayout l = row();
		l.setBackground(floating(getContext(), colors));
		l.setElevation(6 * dp);
		TextView t = new TextView(getContext());
		t.setText(done);
		t.setTextSize(16);
		t.setTextColor(Palette.readable(colors.ink, colors.key, Palette.TEXT));
		t.setPadding(0, 0, 0, 0);
		t.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		l.addView(t, new LayoutParams(0, -2, 1));
		if (back != null) l.addView(
			button(
				"Annuler",
				"Annuler : " + done,
				new OnClickListener() {
					public void onClick(View v) {
						body.removeView(l);
						back.run();
						fill();
					}
				}
			)
		);
		l.setPadding(gap, gap, gap, gap);
		body.addView(l, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
		undo = l;
		l.postDelayed(
			new Runnable() {
				public void run() {
					body.removeView(l);
				}
			},
			UNDO_MS
		);
	}
}

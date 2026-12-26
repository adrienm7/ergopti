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
		void share(Clips.Clip k);
	}

	/** The setting of the style, and its values in the order of ClipCell. */
	static final String STYLE = "clipStyle";
	static final String[] STYLES = { "cards", "lines", "days" },
		STYLE_NAMES = { "Cartes", "Liste compacte", "Par jour" };
	private static final String[] STYLE_ICONS = { Icons.CARDS, Icons.ROWS, Icons.DATES };
	/** What a search shows of the texts, and what an edit shows of the one it changes. */
	private static final int FOUND = 128,
		EDITED = 144;
	private static final int UNDO_MS = 6000;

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
	private Clips.Clip changing;
	/** The texts chosen together, in the order of the touches; and the line that pastes them. */
	private final List<Clips.Clip> several = new ArrayList<Clips.Clip>();
	private View choice;

	ClipPage(Context c, Clips clips, final Host host, Palette colors, int width) {
		super(c, colors);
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
					fill();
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
		addView(top, new LayoutParams(-1, (int) (TOP * dp)));
		top.addView(letters(host));
		field = new Field(search, "Rechercher une copie", Icons.SEARCH);
		field.setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					search();
				}
			}
		);
		clear = new Picture(Icons.CROSS, "Fermer la recherche", colors.key);
		clear.setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					browse();
				}
			}
		);
		top.addView(around(field, clear));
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
		chips = new ClipChips(c, colors, apps, filter, this);
		addView(chips, new LayoutParams(-1, (int) (TOUCH * dp)));

		body = new FrameLayout(c);
		addView(body, new LayoutParams(-1, 0, 1));
		list = new ListView(c);
		list.setDivider(null);
		list.setSelector(new android.graphics.drawable.ColorDrawable(0));
		list.setItemsCanFocus(true);
		body.addView(list, new FrameLayout.LayoutParams(-1, -1));
		empty = new TextView(c);
		empty.setTextSize(16);
		empty.setTextColor(colors.contrastOnBack());
		empty.setGravity(Gravity.CENTER);
		empty.setPadding((int) (24 * dp), 0, (int) (24 * dp), 0);
		empty.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		body.addView(empty, new FrameLayout.LayoutParams(-1, -1));

		editing = new LinearLayout(c);
		editing.setOrientation(VERTICAL);
		editing.setVisibility(GONE);
		addView(editing, new LayoutParams(-1, 0, 1));
		editor = new Field(edited, "Texte à modifier", null);
		editor.setOnClickListener(null);
		edit(host);
		styled();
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
		editing.addView(l, new LayoutParams(-1, (int) (TOP * dp)));
		LayoutParams p = margins(new LayoutParams(-1, 0, 1));
		p.bottomMargin = (int) (4 * dp);
		editing.addView(editor, p);
	}

	private int style() {
		return Math.max(0, java.util.Arrays.asList(STYLES).indexOf(Store.prefs(getContext()).getString(STYLE, STYLES[0])));
	}

	/** Starts again with the style chosen. */
	private void styled() {
		rows = new ClipRows(getContext(), colors, clips, apps, style(), width, this);
		list.setAdapter(rows);
		fill();
	}

	private void fill() {
		List<Clips.Clip> l = filter.of(clips.all);
		rows.show(l);
		chips.show(clips.all);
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
		return (int) ((TOP + (changing == null ? TOUCH + FOUND : EDITED)) * dp);
	}

	@Override
	void entered() {
		if (changing != null) edited.commitText("\n", 1);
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
			LayoutParams p = margins(new LayoutParams(-1, (int) (TOUCH * dp)));
			p.bottomMargin = (int) (4 * dp);
			l.addView(t, p);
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
			Icons.TRASH,
			"Tout effacer sauf les épinglés",
			false,
			new Runnable() {
				public void run() {
					removed(clips.clear());
				}
			}
		);
		m.over(this, body);
	}

	@Override
	public int place(Clips.Clip k) {
		return several.indexOf(k) + 1;
	}

	@Override
	public void take(Clips.Clip k) {
		if (!several.isEmpty() && k.picture.isEmpty()) {
			choose(k);
			return;
		}
		clips.used();
		if (k.picture.isEmpty()) host.paste(k.text);
		else host.picture(k);
	}

	@Override
	public void actions(final Clips.Clip k, View near) {
		ClipMenu m = new ClipMenu(getContext(), colors, near);
		m.add(
			Icons.PIN,
			k.pinned ? "Ne plus épingler" : "Épingler",
			false,
			new Runnable() {
				public void run() {
					pin(k);
				}
			}
		);
		if (k.picture.isEmpty()) m.add(
			Icons.CARDS,
			"En choisir plusieurs",
			!several.isEmpty(),
			new Runnable() {
				public void run() {
					choose(k);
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
		m.over(this, body);
	}

	@Override
	public void pin(final Clips.Clip k) {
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

	/** Adds a text to those to paste together, or takes it out. */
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
		int high = (int) ((TOP + 8) * dp);
		list.setPadding(0, 0, 0, several.isEmpty() ? 0 : high);
		list.setClipToPadding(false);
		if (several.isEmpty()) return;
		LinearLayout l = row();
		l.setBackground(floating(colors, dp));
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
		String name = n > 1 ? "Coller les " + n : "Coller";
		TextView paste = button(
			name,
			n > 1 ? "Coller les " + n + " textes choisis, un par ligne" : "Coller le texte choisi",
			new OnClickListener() {
				public void onClick(View v) {
					pasted();
				}
			}
		);
		paste.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		l.addView(paste);
		FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(-1, (int) (TOP * dp), Gravity.BOTTOM);
		p.setMargins((int) (8 * dp), 0, (int) (8 * dp), (int) (8 * dp));
		body.addView(l, p);
		choice = l;
	}

	private void pasted() {
		StringBuilder b = new StringBuilder();
		for (Clips.Clip k : several) b.append(b.length() == 0 ? "" : "\n").append(k.text);
		clips.used();
		several.clear();
		host.paste(b.toString());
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

	private void change(Clips.Clip k) {
		changing = k;
		show(false);
		edited.set(k.text);
		editor.live(true);
		host.typing(edited);
	}

	/** Leaves the edit, with the new text or without any change. */
	private void edited(String text) {
		final Clips.Clip k = changing;
		final String was = k.text;
		changing = null;
		editor.live(false);
		show(true);
		boolean searching = clear.getVisibility() == VISIBLE;
		host.typing(searching ? search : null);
		if (text != null && !text.trim().isEmpty() && !text.equals(was)) {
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
		fill();
	}

	private void show(boolean all) {
		int v = all ? VISIBLE : GONE;
		top.setVisibility(v);
		chips.setVisibility(v);
		body.setVisibility(v);
		editing.setVisibility(all ? GONE : VISIBLE);
	}

	/** Says what was done, with a button that takes it back for some seconds. */
	private void offer(String done, final Runnable back) {
		if (undo != null) body.removeView(undo);
		final LinearLayout l = row();
		l.setBackground(floating(colors, dp));
		l.setElevation(6 * dp);
		TextView t = new TextView(getContext());
		t.setText(done);
		t.setTextSize(16);
		t.setTextColor(Palette.readable(colors.ink, colors.key, Palette.TEXT));
		t.setPadding((int) (16 * dp), 0, (int) (8 * dp), 0);
		t.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		l.addView(t, new LayoutParams(0, -2, 1));
		l.addView(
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
		FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(-1, (int) (TOP * dp), Gravity.BOTTOM);
		p.setMargins((int) (8 * dp), 0, (int) (8 * dp), (int) (8 * dp));
		body.addView(l, p);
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

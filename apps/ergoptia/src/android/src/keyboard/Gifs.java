package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.graphics.drawable.Animatable;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.FrameLayout;
import android.widget.GridView;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** The page of GIFs and memes: a search, the sources, and what they answer. */
final class Gifs extends Page {

	interface Host extends Page.Host {
		/** Gives a picture to the application: its bytes, as they were received. */
		void picture(byte[] b);
		/** Opens the page of a site. */
		void open(String address);
	}

	/** Nothing is asked before the typing pauses this long. */
	private static final int PAUSE_MS = 450,
		CELL = 108,
		FOUND_ROWS = 2,
		KEPT_MOST = 8 << 20;
	private final Host host;
	private final SharedPreferences prefs;
	private final PageInput search;
	private final Field field;
	private final Picture clear;
	private final TextView state, credit;
	private final LinearLayout chips;
	private final GridView grid;
	private final FrameLayout body;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private final ExecutorService work = Executors.newFixedThreadPool(4);
	private List<Web.Item> items = new ArrayList<Web.Item>();
	private Web.Source source;
	/** The pictures of this page, so that a cell seen again asks nothing: in memory, and gone with the page. */
	private final android.util.LruCache<String, byte[]> kept = new android.util.LruCache<String, byte[]>(KEPT_MOST) {
		@Override
		protected int sizeOf(String address, byte[] b) {
			return b.length;
		}
	};
	/** The number of the last question: an older answer is dropped. */
	private int asked;

	Gifs(Context c, final Host host, Palette colors, int width, String first) {
		super(c, colors, width);
		this.host = host;
		prefs = Store.prefs(c);
		List<Web.Source> all = Web.sources(prefs);
		for (Web.Source s : all) if (source == null || s.name().equals(prefs.getString(Web.SOURCE, ""))) source = s;
		search = new PageInput(
			this,
			new Runnable() {
				public void run() {
					field.show();
					later();
				}
			}
		);
		LinearLayout top = row();
		addView(top, new LayoutParams(-1, (int) (TOUCH * dp)));
		top.addView(letters(host));
		field = new Field(search, "", Icons.SEARCH);
		Ui.tap(
			field,
			new OnClickListener() {
				public void onClick(View v) {
					write(true);
				}
			}
		);
		clear = new Picture(Icons.CROSS, Shared.Texts.KEYBOARD_CLOSE_SEARCH, colors.key);
		Ui.tap(
			clear,
			new OnClickListener() {
				public void onClick(View v) {
					search.set("");
					write(false);
				}
			}
		);
		top.addView(around(field, clear));

		HorizontalScrollView bar = new HorizontalScrollView(c);
		bar.setHorizontalScrollBarEnabled(false);
		LinearLayout sources = row();
		addView(sources, new LayoutParams(-1, (int) (TOUCH * dp)));
		sources.addView(bar, new LayoutParams(0, -1, 1));
		credit = new TextView(c);
		credit.setTextSize(12);
		credit.setGravity(Gravity.CENTER);
		credit.setMinHeight((int) (TOUCH * dp));
		credit.setTextColor(colors.contrastOnBack());
		Ui.tap(
			credit,
			new OnClickListener() {
				public void onClick(View v) {
					host.open(source.home);
				}
			}
		);
		sources.addView(credit, new LayoutParams(-2, -1));
		chips = new LinearLayout(c);
		chips.setGravity(Gravity.CENTER_VERTICAL);
		apart(chips, gap);
		bar.addView(chips);
		for (final Web.Source s : all) {
			TextView t = button(
				s.kind.isEmpty() ? s.name : s.name + " · " + s.kind,
				s.kind.isEmpty() ? s.name : s.name + ", " + s.kind,
				new OnClickListener() {
					public void onClick(View v) {
						source = s;
						prefs.edit().putString(Web.SOURCE, s.name()).apply();
						chosen();
						ask();
					}
				}
			);
			t.setTextSize(14);
			t.setTag(s);
			chips.addView(t);
		}

		body = new FrameLayout(c);
		addView(body, new LayoutParams(-1, 0, 1));
		grid = new GridView(c);
		grid.setNumColumns(Math.max(2, (int) ((width - gap) / (140 * dp + gap))));
		grid.setHorizontalSpacing(gap);
		grid.setVerticalSpacing(gap);
		grid.setAdapter(cells);
		body.addView(grid, new FrameLayout.LayoutParams(-1, -1));
		state = new TextView(c);
		state.setTextSize(16);
		state.setGravity(Gravity.CENTER);
		state.setPadding(gap, 0, gap, 0);
		state.setTextColor(colors.contrastOnBack());
		state.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		body.addView(state, new FrameLayout.LayoutParams(-1, -1));
		chosen();
		search.set(first);
		field.show();
		clear.setVisibility(first.isEmpty() ? GONE : VISIBLE);
		Ui.tap(
			state,
			new OnClickListener() {
				public void onClick(View v) {
					if (waiting) ask();
					else if (!items.isEmpty()) show(items, "");
				}
			}
		);
		// The user's own pictures are searched on the phone: no word leaves it, and nothing waits.
		if (source == Web.Source.MINE) ask();
		else if (first.isEmpty() || source == null) ask();
		else {
			// The words come from the text being written: the user decides whether they leave the phone.
			hand.removeCallbacks(asking);
			waiting = true;
			show(items, "Toucher pour chercher « " + first + " » sur " + source.name);
		}
	}

	/** Whether the words filled in at the start still wait for a touch. */
	private boolean waiting;

	/** The source chosen is filled, and said to a screen reader; its credit stands beside, always in sight. */
	private void chosen() {
		// Klipy asks for these words in the field of its search.
		field.hint(
			source != null && "klipy".equals(source.key)
				? "Search KLIPY"
				: source == Web.Source.MINE
					? "Rechercher dans mes images"
					: "Rechercher un GIF"
		);
		boolean site = source != null && source != Web.Source.MINE;
		credit.setText(site ? source.credit : "");
		credit.setVisibility(site ? VISIBLE : GONE);
		for (int i = 0; i < chips.getChildCount(); i++) {
			TextView t = (TextView) chips.getChildAt(i);
			boolean on = t.getTag() == source;
			int fill = on ? colors.chosen(colors.special) : colors.special;
			t.setSelected(on);
			t.setBackground(colors.edged(fill, round, dp));
			t.setTextColor(on ? colors.chosenInk(colors.special) : Palette.readable(colors.ink, fill, Palette.TEXT));
		}
	}

	@Override
	int height() {
		return gap + 2 * line(TOUCH) + FOUND_ROWS * line(CELL);
	}

	@Override
	void entered() {
		write(false);
	}

	/** Lets the keys write in the search, or gives the whole page back to the pictures. */
	private void write(boolean on) {
		field.live(on);
		clear.setVisibility(on || search.length() > 0 ? VISIBLE : GONE);
		host.typing(on ? search : null);
		if (!on) ask();
	}

	private final Runnable asking = new Runnable() {
		public void run() {
			ask();
		}
	};

	private void later() {
		hand.removeCallbacks(asking);
		hand.postDelayed(asking, PAUSE_MS);
	}

	private void ask() {
		hand.removeCallbacks(asking);
		waiting = false;
		final int mine = ++asked;
		if (source == null) {
			show(new ArrayList<Web.Item>(), "Aucune source : une clé s’ajoute dans les réglages, page « GIF et mèmes »");
			return;
		}
		final String words = search.toString().trim();
		final Web.Source from = source;
		show(items, items.isEmpty() ? "Recherche…" : "");
		work.execute(
			new Runnable() {
				public void run() {
					List<Web.Item> found = new ArrayList<Web.Item>();
					String said = "";
					try {
						boolean mine = from == Web.Source.MINE;
						found = mine ? Memes.find(getContext(), words) : Web.search(from, prefs, words);
						if (found.isEmpty()) said =
							"Rien pour « " + words + " » " + (mine ? "dans mes images" : "chez " + from.name);
					} catch (Web.Refused e) {
						said =
							e.code == 429
								? from.name + " limite le nombre de recherches : elle reprendra plus tard"
								: e.code == 401 || e.code == 403 || (e.code == 404 && from.key != null)
									? from.name + " refuse la clé : à vérifier dans les réglages"
									: from.name + " ne répond pas (" + e.code + ")";
					} catch (IOException e) {
						said = "Pas de réponse de " + from.name + " : la connexion fonctionne-t-elle ?";
					}
					final List<Web.Item> l = found;
					final String s = said;
					hand.post(
						new Runnable() {
							public void run() {
								if (mine == asked) show(l, s);
							}
						}
					);
				}
			}
		);
	}

	private void show(List<Web.Item> l, String said) {
		boolean other = l != items;
		items = l;
		state.setText(said);
		state.setVisibility(said.isEmpty() ? GONE : VISIBLE);
		if (!other) return;
		cells.notifyDataSetChanged();
		grid.setSelection(0);
	}

	@Override
	protected void onDetachedFromWindow() {
		super.onDetachedFromWindow();
		asked++;
		hand.removeCallbacks(asking);
		work.shutdownNow();
	}

	/** The longest side drawn, in pixels: a site may answer with a picture of any size. */
	private static final int SIDE_MOST = 1024;

	/** How many times smaller a picture of this size is read. */
	private static int smaller(int width, int height) {
		return Math.max(1, (Math.max(width, height) + SIDE_MOST - 1) / SIDE_MOST);
	}

	static Drawable read(Context c, byte[] b) throws IOException {
		if (Build.VERSION.SDK_INT >= 28) return ImageDecoder.decodeDrawable(
			ImageDecoder.createSource(ByteBuffer.wrap(b)),
			new ImageDecoder.OnHeaderDecodedListener() {
				@Override
				public void onHeaderDecoded(ImageDecoder d, ImageDecoder.ImageInfo i, ImageDecoder.Source s) {
					d.setTargetSampleSize(smaller(i.getSize().getWidth(), i.getSize().getHeight()));
				}
			}
		);
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeByteArray(b, 0, b.length, o);
		o.inJustDecodeBounds = false;
		o.inSampleSize = smaller(o.outWidth, o.outHeight);
		android.graphics.Bitmap still = BitmapFactory.decodeByteArray(b, 0, b.length, o);
		if (still == null) throw new IOException("no picture");
		return new BitmapDrawable(c.getResources(), still);
	}

	private final BaseAdapter cells = new BaseAdapter() {
		@Override
		public int getCount() {
			return items.size();
		}

		@Override
		public Object getItem(int i) {
			return items.get(i);
		}

		@Override
		public long getItemId(int i) {
			return i;
		}

		@Override
		public View getView(int i, View old, ViewGroup parent) {
			final Web.Item item = items.get(i);
			final ImageView v = old == null ? new ImageView(getContext()) : (ImageView) old;
			v.setLayoutParams(new GridView.LayoutParams(-1, (int) (CELL * dp)));
			// A picture of the user's own is seen whole: a sticker cut at its edges says little.
			v.setScaleType(Memes.is(item.full) ? ImageView.ScaleType.FIT_CENTER : ImageView.ScaleType.CENTER_CROP);
			v.setBackground(colors.edged(colors.key, 8 * dp, dp));
			v.setClipToOutline(true);
			v.setContentDescription(item.title.isEmpty() ? "GIF" : item.title);
			v.setFocusable(true);
			if (item == v.getTag()) return v;
			v.setTag(item);
			v.setImageDrawable(null);
			Ui.tap(
				v,
				new OnClickListener() {
					public void onClick(View x) {
						take(item);
					}
				}
			);
			if (Memes.is(item.full)) v.setOnLongClickListener(
				new OnLongClickListener() {
					public boolean onLongClick(View x) {
						actions(item, v);
						return true;
					}
				}
			);
			else {
				v.setOnLongClickListener(null);
				v.setLongClickable(false);
			}
			load(
				item.preview,
				new Taken() {
					public void got(byte[] b, Drawable d) {
						if (v.getTag() != item) return;
						v.setImageDrawable(d);
						if (d instanceof Animatable && android.animation.ValueAnimator.areAnimatorsEnabled()) (
							(Animatable) d
						).start();
					}

					/** Its cell stays empty, with its name for a screen reader. */
					public void lost() {}
				}
			);
			return v;
		}
	};

	/** What can be done with a picture of the user's own. */
	private void actions(final Web.Item item, final View near) {
		new ClipMenu(getContext(), colors, near)
			.add(
				Icons.CUT,
				"En faire un autocollant",
				false,
				new Runnable() {
					public void run() {
						sticker(item);
					}
				}
			)
			.add(
				Icons.TRASH,
				"Retirer",
				false,
				new Runnable() {
					public void run() {
						// It exists nowhere else, perhaps: one touch is not enough.
						new ClipMenu(getContext(), colors, near)
							.title("Retirer cette image du clavier ?")
							.add(
								Icons.TRASH,
								"Retirer",
								false,
								new Runnable() {
									public void run() {
										change(
											new Change() {
												public void run() throws IOException {
													Memes.remove(getContext(), Memes.file(item.full));
												}
											}
										);
									}
								}
							)
							.add(
								Icons.CROSS,
								"Garder",
								false,
								new Runnable() {
									public void run() {}
								}
							)
							.over(Gifs.this, body);
					}
				}
			)
			.over(this, body);
	}

	/** Keeps a sticker made of this picture beside it, under the same words. */
	private void sticker(final Web.Item item) {
		show(items, "Découpage…");
		change(
			new Change() {
				public void run() throws IOException {
					byte[] b = Memes.read(getContext(), item.full);
					android.graphics.Bitmap p = android.graphics.BitmapFactory.decodeByteArray(b, 0, b.length, half(b));
					if (p == null) throw new IOException("cette image ne se lit pas");
					Memes.add(
						getContext(),
						new java.io.ByteArrayInputStream(Sticker.of(p)),
						(item.title + " autocollant").trim()
					);
				}
			}
		);
	}

	/** As many times smaller as leaves twice the side of a sticker: a photo whole would take fifty megabytes. */
	private static BitmapFactory.Options half(byte[] b) {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeByteArray(b, 0, b.length, o);
		o.inJustDecodeBounds = false;
		o.inSampleSize = Math.max(1, Math.max(o.outWidth, o.outHeight) / SIDE_MOST);
		return o;
	}

	private interface Change {
		void run() throws IOException;
	}

	/** Changes the user's pictures away from the thread that draws, then shows them again. */
	private void change(final Change what) {
		if (work.isShutdown()) return;
		work.execute(
			new Runnable() {
				public void run() {
					String wrong = null;
					try {
						what.run();
					} catch (IOException e) {
						wrong = "Rien n’a changé : " + e.getMessage();
					}
					final String said = wrong;
					hand.post(
						new Runnable() {
							public void run() {
								if (said == null) ask();
								else show(items, said);
							}
						}
					);
				}
			}
		);
	}

	private interface Taken {
		void got(byte[] b, Drawable d);
		void lost();
	}

	private void load(final String address, final Taken then) {
		if (work.isShutdown()) return;
		work.execute(
			new Runnable() {
				public void run() {
					try {
						byte[] known = kept.get(address);
						final byte[] b =
							known != null ? known : Memes.is(address) ? Memes.read(getContext(), address) : Web.picture(address);
						if (known == null) kept.put(address, b);
						final Drawable d = read(getContext(), b);
						hand.post(
							new Runnable() {
								public void run() {
									then.got(b, d);
								}
							}
						);
					} catch (IOException e) {
						android.util.Log.w("Clavier", "picture", e);
						hand.post(
							new Runnable() {
								public void run() {
									then.lost();
								}
							}
						);
					}
				}
			}
		);
	}

	private void take(Web.Item item) {
		load(
			item.full,
			new Taken() {
				public void got(byte[] b, Drawable d) {
					// The page was left meanwhile: the field in use now is not the one the picture was chosen for.
					if (getParent() != null) host.picture(b);
				}

				public void lost() {
					show(
						items,
						source == Web.Source.MINE
							? "Cette image ne se lit plus"
							: "L’image n’arrive pas : la connexion fonctionne-t-elle ?"
					);
				}
			}
		);
	}
}

package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.DialogInterface;
import android.content.Intent;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.AdapterView;
import android.widget.BaseAdapter;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

/** The rows of the settings for the user's own pictures: adding some, and changing their words or taking them out. */
final class MemesPage {

	/** The code of the choice of pictures, among the answers the settings receive. */
	static final int ASKED = 40;
	private static final int ROW = 64;
	private final Activity a;
	private final Ui ui;
	/** Draws the page again. */
	private final Act again;
	private final Handler hand = new Handler(Looper.getMainLooper());

	MemesPage(Activity a, Ui ui, Act again) {
		this.a = a;
		this.ui = ui;
		this.again = again;
	}

	void rows() {
		ui.link(
			"Ajouter des images",
			"Du téléphone, une ou plusieurs à la fois",
			"",
			new Act() {
				void run() {
					a.startActivityForResult(
						new Intent(Intent.ACTION_OPEN_DOCUMENT)
							.addCategory(Intent.CATEGORY_OPENABLE)
							.setType("image/*")
							.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
						ASKED
					);
				}
			}
		);
		if (!Memes.any(Store.prefs(a))) return;
		ui.link(
			"Mes images",
			"Voir, changer les mots, retirer",
			"" + Store.prefs(a).getInt(Memes.COUNT, 0),
			new Act() {
				void run() {
					all();
				}
			}
		);
	}

	/** The pictures chosen: the same words for all, which each may change later. */
	void chosen(Intent d) {
		final List<Uri> l = new ArrayList<Uri>();
		ClipData several = d.getClipData();
		if (several != null) for (int i = 0; i < several.getItemCount(); i++) l.add(several.getItemAt(i).getUri());
		else if (d.getData() != null) l.add(d.getData());
		if (l.isEmpty()) return;
		words(
			l.size() == 1 ? "Mots pour la retrouver" : "Mots pour ces " + l.size() + " images",
			null,
			"",
			new Said() {
				public void words(final String words) {
					away(
						new Work() {
							public String run() {
								int added = 0;
								String wrong = "";
								for (Uri u : l)
									try {
										InputStream in = Captures.open(a.getContentResolver(), u);
										Memes.add(a, in, words);
										added++;
									} catch (IOException e) {
										wrong = e.getMessage();
									}
								if (added == l.size()) return added == 1 ? "Image ajoutée" : added + " images ajoutées";
								return added + " sur " + l.size() + " : " + wrong;
							}
						}
					);
				}
			},
			null
		);
	}

	private interface Said {
		void words(String words);
	}

	private interface Work {
		/** @return What to say once it is done; empty for nothing. */
		String run();
	}

	private void away(final Work w) {
		new Thread("pictures") {
			@Override
			public void run() {
				final String said = w.run();
				hand.post(
					new Runnable() {
						public void run() {
							if (a.isFinishing()) return;
							if (!said.isEmpty()) ui.say(said);
							again.run();
						}
					}
				);
			}
		}.start();
	}

	/** Asks for the words of a picture, which is shown when it is one; `remove` takes it out. */
	private void words(String title, Memes.Meme m, String now, final Said then, final Runnable remove) {
		LinearLayout v = new LinearLayout(a);
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		if (m != null) {
			ImageView p = new ImageView(a);
			p.setImageBitmap(BitmapFactory.decodeFile(Memes.small(a, m).getPath()));
			p.setAdjustViewBounds(true);
			p.setMaxHeight(ui.px(200));
			v.addView(p, new LinearLayout.LayoutParams(-1, -2));
		}
		ui.begin(v);
		final EditText t = ui.field("Par exemple : chat content", false);
		t.setText(now);
		AlertDialog.Builder b = new AlertDialog.Builder(a)
			.setTitle(title)
			.setView(v)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						then.words(t.getText().toString());
					}
				}
			)
			.setNegativeButton("Annuler", null);
		if (remove != null) b.setNeutralButton(
			"Retirer",
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface d, int i) {
					remove.run();
				}
			}
		);
		b.show();
	}

	/** Every picture with its words; a touch changes them. */
	private void all() {
		final List<Memes.Meme> l = Memes.all(a);
		ListView v = new ListView(a);
		v.setAdapter(
			new BaseAdapter() {
				public int getCount() {
					return l.size();
				}

				public Object getItem(int i) {
					return l.get(i);
				}

				public long getItemId(int i) {
					return i;
				}

				public View getView(int i, View old, ViewGroup g) {
					LinearLayout r = old == null ? line() : (LinearLayout) old;
					Memes.Meme m = l.get(i);
					((ImageView) r.getChildAt(0)).setImageBitmap(BitmapFactory.decodeFile(Memes.small(a, m).getPath()));
					((TextView) r.getChildAt(1)).setText(m.words.isEmpty() ? "Sans mot" : m.words);
					return r;
				}
			}
		);
		final AlertDialog d = new AlertDialog.Builder(a)
			.setTitle("Mes images")
			.setView(v)
			.setNegativeButton("Fermer", null)
			.show();
		v.setOnItemClickListener(
			new AdapterView.OnItemClickListener() {
				public void onItemClick(AdapterView<?> g, View x, int i, long id) {
					d.dismiss();
					one(l.get(i));
				}
			}
		);
	}

	private LinearLayout line() {
		LinearLayout r = new LinearLayout(a);
		r.setGravity(Gravity.CENTER_VERTICAL);
		r.setPadding(ui.px(20), ui.px(4), ui.px(20), ui.px(4));
		ImageView p = new ImageView(a);
		p.setScaleType(ImageView.ScaleType.CENTER_CROP);
		r.addView(p, new LinearLayout.LayoutParams(ui.px(ROW), ui.px(ROW)));
		TextView t = ui.text("", 16, ui.ink, false);
		t.setPadding(ui.px(12), 0, 0, 0);
		r.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
		return r;
	}

	private void one(final Memes.Meme m) {
		words(
			"Mots pour la retrouver",
			m,
			m.words,
			new Said() {
				public void words(final String words) {
					away(
						new Work() {
							public String run() {
								try {
									Memes.name(a, m.file, words);
									return "";
								} catch (IOException e) {
									return e.getMessage();
								}
							}
						}
					);
				}
			},
			new Runnable() {
				public void run() {
					away(
						new Work() {
							public String run() {
								try {
									Memes.remove(a, m.file);
									return "Image retirée";
								} catch (IOException e) {
									return e.getMessage();
								}
							}
						}
					);
				}
			}
		);
	}
}

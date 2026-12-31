package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.view.Gravity;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.IOException;
import java.util.List;

/** The choice of the style of the emojis: each is seen by six of its emojis, with who drew it. */
final class EmojiStyles {

	private static final String SAID_PHONE = "Celui du téléphone",
		SAID_APPLICATION = "Comme l’application",
		SAID_OWN = "Mon fichier de police";
	/** The emojis of the pictures of the sets, in their order: make-emoji-fonts.mjs draws the same. */
	static final String[] SHOWN = {
		"\uD83D\uDE00",
		"\uD83D\uDE0D",
		"\uD83D\uDC4D",
		"\u2764\uFE0F",
		"\uD83D\uDC31",
		"\uD83C\uDF89",
	};
	private static final int DRAWN = 36;

	private final Ui ui;
	private final Act browse, again;
	private final TextView status;

	/** @param browse Opens a font file. @param again Draws the page again. */
	EmojiStyles(final Ui ui, Act browse, Act again) {
		this.ui = ui;
		this.browse = browse;
		this.again = again;
		String id = EmojiStyle.chosen(ui.a),
			name = id.equals(EmojiStyle.PHONE) ? SAID_PHONE : id.equals(EmojiStyle.APPLICATION) ? SAID_APPLICATION : SAID_OWN;
		for (EmojiStyle.Set s : EmojiStyle.sets(ui.a)) if (s.id.equals(id)) name = s.name;
		ui.link(
			"Style des emojis",
			"Dans le clavier ; chaque application dessine à sa façon ceux qu’elle reçoit",
			name,
			new Act() {
				void run() {
					choose();
				}
			}
		);
		status = ui.text("", 13.5f, ui.dim, false);
		ui.put(status);
		tell();
		EmojiStyle.changed = new Runnable() {
			public void run() {
				tell();
			}
		};
	}

	private void tell() {
		String s = EmojiStyle.status(ui.a);
		status.setText(s);
		status.setVisibility(s.isEmpty() ? View.GONE : View.VISIBLE);
	}

	private void choose() {
		final AlertDialog[] d = new AlertDialog[1];
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setPadding(ui.px(12), ui.px(8), ui.px(12), 0);
		String now = EmojiStyle.chosen(ui.a);
		l.addView(line(d, EmojiStyle.PHONE, SAID_PHONE, Shared.FreshWords.ANDROID_PHONE_STYLE, now, written()));
		l.addView(
			line(
				d,
				EmojiStyle.APPLICATION,
				SAID_APPLICATION,
				"Noto Color là où l’application dit dessiner ainsi tous ses emojis. La plupart ne disent rien au clavier : c’est alors le style du téléphone",
				now,
				null
			)
		);
		List<EmojiStyle.Set> sets = EmojiStyle.sets(ui.a);
		Bitmap sheet = sheet();
		int side = sheet.getHeight() / sets.size();
		for (int i = 0; i < sets.size(); i++) {
			EmojiStyle.Set s = sets.get(i);
			ImageView seen = new ImageView(ui.a);
			seen.setImageBitmap(Bitmap.createBitmap(sheet, 0, i * side, sheet.getWidth(), side));
			seen.setScaleType(ImageView.ScaleType.FIT_START);
			seen.setAdjustViewBounds(true);
			seen.setMaxHeight(ui.px(DRAWN));
			// What it weighs matters to who downloads it.
			String said =
				(LanguageFiles.complete(ui.a) ? "" : s.size() + ", ") +
				Shared.FreshWords.ANDROID_SHARE.replace("{share}", "" + s.share);
			l.addView(line(d, s.id, s.name, said + "\n" + s.credit, now, seen));
		}
		l.addView(line(d, EmojiStyle.OWN, SAID_OWN, "Une police d’emojis en couleurs (.ttf)", now, null));
		ScrollView all = new ScrollView(ui.a);
		all.addView(l);
		d[0] = new AlertDialog.Builder(ui.a)
			.setTitle("Style des emojis")
			.setMessage("Un emoji absent d’un style est dessiné par le téléphone.")
			.setView(all)
			.setNegativeButton("Fermer", null)
			.setNeutralButton(
				"Licences",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface x, int i) {
						licenses();
					}
				}
			)
			.create();
		d[0].show();
	}

	/** Who drew each set, and the license that lets the keyboard use it. */
	private void licenses() {
		String said = new String(carried("emoji-styles-license.txt"), java.nio.charset.StandardCharsets.UTF_8);
		TextView t = ui.text(said, 13.5f, ui.ink, false);
		t.setPadding(ui.px(20), ui.px(12), ui.px(20), ui.px(12));
		t.setTextIsSelectable(true);
		ScrollView all = new ScrollView(ui.a);
		all.addView(t);
		new AlertDialog.Builder(ui.a).setTitle("Licences des emojis").setView(all).setNegativeButton("Fermer", null).show();
	}

	/** The six emojis, as the phone draws them. */
	private TextView written() {
		StringBuilder b = new StringBuilder();
		for (String s : SHOWN) b.append(s);
		TextView t = ui.text(b.toString(), 24, ui.ink, false);
		t.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
		return t;
	}

	private Bitmap sheet() {
		byte[] b = carried("emoji-styles.webp");
		return BitmapFactory.decodeByteArray(b, 0, b.length);
	}

	private byte[] carried(String file) {
		try {
			return Store.bytes(ui.a, file);
		} catch (IOException e) {
			throw new IllegalStateException(file, e);
		}
	}

	private View line(final AlertDialog[] d, final String id, String name, String help, String now, View seen) {
		final boolean on = id.equals(now);
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setGravity(Gravity.CENTER_VERTICAL);
		l.setMinimumHeight(ui.px(Page.TOUCH));
		l.setPadding(ui.px(12), ui.px(10), ui.px(12), ui.px(10));
		l.addView(ui.text((on ? "✓ " : "") + name, 16, ui.ink, true));
		if (seen != null) l.addView(seen, new LinearLayout.LayoutParams(-2, -2));
		l.addView(ui.text(help, 13.5f, ui.dim, false));
		l.setSelected(on);
		l.setContentDescription(name + (on ? ", choisi" : "") + ", " + help.replace("\n", ", "));
		Ui.tap(
			l,
			new Act() {
				void run() {
					d[0].dismiss();
					if (id.equals(EmojiStyle.OWN)) browse.run();
					else take(id);
				}
			}
		);
		return l;
	}

	private void take(String id) {
		ui.prefs.edit().putString(EmojiStyle.STYLE, id).apply();
		EmojiStyle.sync(ui.a);
		again.run();
	}
}

package keyboard;

import android.content.DialogInterface;
import android.view.Gravity;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.Arrays;

/**
 * The page of the widgets: each as it looks now, with its choices and the button that puts it on the home screen. Where
 * nothing was typed yet, example numbers show what it will be, and say that they are.
 */
final class WidgetsPage {

	/** The widest a picture gets, in dp: that of a launcher. */
	private static final int WIDEST = Faces.CELLS[Faces.CELLS.length - 1];

	private WidgetsPage() {}

	static void rows(final Ui ui, int width, Act again) {
		Say say = Say.of(ui.a);
		ui.note(say.get("page.intro"));
		if (!Widgets.adds(ui.a)) ui.note(say.get("page.by_hand"));
		Figures f = Figures.of(ui.a, System.currentTimeMillis());
		final Figures example = Example.figures(f);
		// Beside the page, which does not wait for the picker of the launcher.
		new Thread() {
			@Override
			public void run() {
				Widgets.previews(ui.a.getApplicationContext(), example);
			}
		}.start();
		for (String group : Shared.Widgets.GROUPS) {
			// Those the user composes have their own list (ComposedPage).
			if (group.equals(Shared.Widgets.WIDGETS_GROUP[Widgets.index(Composed.WIDGET)])) continue;
			ui.menu(say.get("group." + group));
			for (int i = 0; i < Shared.Widgets.WIDGETS_ID.length; i++) if (Shared.Widgets.WIDGETS_GROUP[i].equals(group)) one(
				ui,
				say,
				Shared.Widgets.WIDGETS_ID[i],
				f,
				width / ui.dp,
				again
			);
		}
	}

	private static void one(final Ui ui, final Say say, final String widget, Figures f, float room, final Act again) {
		int i = Widgets.index(widget);
		final Choice o = Widgets.model(ui.a, widget);
		String name = say.get("name." + widget);
		ui.card(name, say.get("about." + widget));
		LinearLayout shown = new LinearLayout(ui.a);
		shown.setGravity(Gravity.CENTER);
		shown.setPadding(0, ui.px(8), 0, ui.px(8));
		boolean example = picture(ui, say, o, f, Math.min(WIDEST, room - 32), shown);
		ui.put(shown);
		if (example) ui.note(say.get("page.example"));
		if (Shared.Widgets.WIDGETS_PRIVATE[i]) ui.note(say.get("page.private"));
		if (!Shared.Widgets.WIDGETS_COUNTS[i].isEmpty()) ui.note(say.get("page.counting"));
		for (final String option : o.options()) {
			final String[] ids = Choice.values(option),
				names = new String[ids.length];
			for (int k = 0; k < ids.length; k++) names[k] = named(say, option, ids[k]);
			final String title = say.get("option." + option);
			final int at = Arrays.asList(ids).indexOf(o.get(option));
			ui.link(
				title,
				"",
				names[at],
				new Act() {
					void run() {
						ui.pick(
							title,
							names,
							at,
							new DialogInterface.OnClickListener() {
								public void onClick(DialogInterface d, int k) {
									d.dismiss();
									Widgets.model(ui.a, o.set(option, ids[k]));
									again.run();
								}
							}
						);
					}
				}
			);
		}
		if (!Widgets.adds(ui.a)) return;
		TextView add = ui.button(
			say.get("page.add"),
			false,
			new Act() {
				void run() {
					Widgets.add(ui.a, widget);
				}
			}
		);
		add.setContentDescription(say.get("page.add") + ", " + name);
	}

	/** Draws a widget as large as its best design allows; whether its numbers are only an example. */
	private static boolean picture(Ui ui, Say say, Choice o, Figures f, float room, LinearLayout into) {
		String[] sizes = Shared.Widgets.WIDGETS_SIZES[Widgets.index(o.widget)];
		int[] place = Widgets.place(sizes[sizes.length - 1]);
		for (String size : sizes) if (size.equals("4x2")) place = Widgets.place(size);
		return picture(ui, say, o, f, room, place, into);
	}

	/** The same, over this place. */
	static boolean picture(Ui ui, Say say, Choice o, Figures f, float room, int[] place, LinearLayout into) {
		float w = Math.min(room, place[0]);
		org.json.JSONObject d = Widgets.shows(ui.a, o, say, f);
		boolean example = d.optString(Figures.STATE).equals(Figures.EMPTY) && Example.has(o.widget);
		if (example) d = Widgets.shows(ui.a, o, say, Example.figures(f));
		Faces.Shown s = Faces.draw(
			ui.a,
			say,
			o,
			d,
			Widgets.tones(ui.a, o),
			w,
			place[1],
			ui.dp,
			Math.max(1, ui.a.getResources().getConfiguration().fontScale)
		);
		ImageView v = new ImageView(ui.a);
		v.setImageBitmap(s.picture);
		v.setContentDescription(s.spoken);
		into.addView(v, new LinearLayout.LayoutParams(ui.px(Math.round(w)), ui.px(place[1])));
		return example;
	}

	static String named(Say say, String option, String id) {
		if (option.equals("period")) return id.equals("365")
			? say.get("text.year")
			: say.get("text.days", "count", say.number(Integer.parseInt(id)));
		if (option.equals("goal")) return say.number(Integer.parseInt(id)) + " " + say.get("unit.words");
		if (option.equals("layer") && !id.equals("base")) return id.equals("shift") ? "Shift" : "AltGr";
		if (option.equals("transparency")) return say.get(
			"option.transparency_" + (id.equals("0") ? "none" : id.equals("50") ? "half" : "most")
		);
		if (!option.equals("metric")) return say.get("option." + option + "_" + id);
		return say.get(id.equals("speed") ? "text.speed" : id.equals("time") ? "name.typing_time" : "name." + id);
	}
}

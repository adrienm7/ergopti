package keyboard;

import android.widget.TextView;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/** Chooses what a key of the layer does: what Ergopti advises, nothing, its letter, or an action of the keyboard. */
final class LayerPick {

	private LayerPick() {}

	/** The choices, in the order of the list. */
	static List<String> ids() {
		List<String> ids = new ArrayList<String>();
		ids.add(Navigation.ADVISED);
		ids.add(Gestes.NONE);
		ids.add(Navigation.LETTER);
		for (String id : Gestes.IDS) if (!id.equals(Gestes.NONE)) ids.add(id);
		return ids;
	}

	private static String[] names(Ui ui, String code) {
		List<String> names = new ArrayList<String>();
		String advised = Navigation.said(ui.a, new HeldLayer(Navigation.advised(ui.a)).of(code, false));
		names.add(Shared.Navigation.ADVISED.replace("{action}", advised));
		names.add(Shared.Navigation.NOTHING);
		names.add(Shared.Navigation.LETTER);
		for (int i = 0; i < Gestes.IDS.length; i++) if (!Gestes.IDS[i].equals(Gestes.NONE)) names.add(Gestes.NAMES[i]);
		return names.toArray(new String[0]);
	}

	/** The choice a key follows now. */
	static String now(Ui ui, String layout, String code) {
		HeldLayer layer = Navigation.of(ui.a, layout);
		if (
			Navigation.same(layer.binding(code), new HeldLayer(Navigation.advised(ui.a)).binding(code))
		) return Navigation.ADVISED;
		HeldLayer.Deed d = layer.of(code, false);
		return d == null ? Navigation.LETTER : d.action;
	}

	/** A line of settings for one key. */
	static void line(final Ui ui, final String title, final String layout, final String code, final Act again) {
		final TextView[] shown = new TextView[1];
		shown[0] = ui.link(
			title,
			"",
			said(ui, layout, code),
			new Act() {
				void run() {
					open(
						ui,
						title,
						layout,
						code,
						new Act() {
							void run() {
								shown[0].setText(said(ui, layout, code));
								if (again != null) again.run();
							}
						}
					);
				}
			}
		);
	}

	private static String said(Ui ui, String layout, String code) {
		return Navigation.ADVISED.equals(now(ui, layout, code))
			? names(ui, code)[0]
			: Navigation.said(ui.a, Navigation.of(ui.a, layout).of(code, false));
	}

	/** Opens the list, then writes the choice in the layer of the layout. */
	static void open(final Ui ui, String title, final String layout, final String code, final Act done) {
		final String now = now(ui, layout, code);
		ActionPick.open(
			ui,
			title,
			ids().toArray(new String[0]),
			names(ui, code),
			now == null ? Navigation.ADVISED : now,
			new ActionPick.Chosen() {
				void chosen(String action) {
					try {
						choose(ui.a, layout, code, action);
						done.run();
					} catch (IOException e) {
						ui.say(Shared.Navigation.UNWRITTEN);
					}
				}
			}
		);
	}

	/** Writes a choice. */
	static void choose(android.content.Context c, String layout, String code, String action) throws IOException {
		LayerFile.Binding advised = new HeldLayer(Navigation.advised(c)).binding(code);
		Navigation.change(
			c,
			layout,
			code,
			!action.equals(Navigation.ADVISED) ? Navigation.what(action) : advised == null ? null : advised.written
		);
	}
}

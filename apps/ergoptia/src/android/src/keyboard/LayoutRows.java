package keyboard;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.json.JSONException;

/** The layouts of the user in the settings: what brings one, what changes one, and a line for each. */
final class LayoutRows {

	/** What the activity hears when the page of the Lab closes. */
	static final int PAGE = 4; // system-api: the request codes of onActivityResult

	private final Ui ui;
	private final Act again;

	/** @param again Draws the page again. */
	LayoutRows(Ui ui, Act again) {
		this.ui = ui;
		this.again = again;
	}

	/** The two lines that follow the layout in use. */
	void begin() {
		ui.link(
			Shared.Texts.OWN_LAYOUTS_BRING,
			Shared.Texts.OWN_LAYOUTS_BRING_HELP,
			"",
			new Act() {
				void run() {
					ui.a.startActivityForResult(LayoutPage.brings(ui.a), PAGE);
				}
			}
		);
		final Layout l = Store.layout(ui.a);
		// The big keys and the boards of signals are drawn apart: a page of keys would show none of them.
		if (l.big == null) ui.link(
			Shared.Texts.OWN_LAYOUTS_CHANGE,
			OwnLayouts.is(l.id) ? Shared.Texts.OWN_LAYOUTS_CHANGE_HELP : Shared.Texts.OWN_LAYOUTS_CHANGE_COPY_HELP,
			"",
			opens(l.id, false)
		);
	}

	/** The card of the layouts of the user, for who has some. */
	void draw() {
		Map<String, String> names = OwnLayouts.names(ui.a);
		if (names.isEmpty()) return;
		String now = ui.prefs.getString("layout", Shared.Defaults.LAYOUT);
		ui.card(Shared.Texts.OWN_LAYOUTS_MINE);
		for (final Map.Entry<String, String> n : names.entrySet())
			ui.link(
				n.getKey(),
				Rows.language(Store.layout(ui.a, n.getValue()).lang),
				n.getValue().equals(now) ? Shared.Texts.OWN_LAYOUTS_NOW : "",
				new Act() {
					void run() {
						manage(n.getValue(), n.getKey());
					}
				}
			);
	}

	private Act opens(final String id, final boolean export) {
		return new Act() {
			void run() {
				ui.a.startActivityForResult(LayoutPage.changes(ui.a, id, export), PAGE);
			}
		};
	}

	private abstract static class Does {

		abstract void run() throws IOException, JSONException;
	}

	/** Changes the files, then draws the page again; what a phone without room refuses is said. */
	private Act does(final Does what) {
		return new Act() {
			void run() {
				try {
					what.run();
				} catch (IOException e) {
					ui.say(Shared.Texts.APP_PAGES_FAILED.replace("{why}", String.valueOf(e.getMessage())));
				} catch (JSONException e) {
					throw new IllegalStateException("layout", e);
				}
				again.run();
			}
		};
	}

	/** Everything that can be done to one of them. */
	private void manage(final String id, final String name) {
		List<String> names = new ArrayList<String>();
		List<Act> acts = new ArrayList<Act>();
		if (!ui.prefs.getString("layout", Shared.Defaults.LAYOUT).equals(id)) {
			names.add(Shared.Texts.OWN_LAYOUTS_USE);
			acts.add(
				new Act() {
					void run() {
						Store.choose(ui.a, id);
						again.run();
					}
				}
			);
		}
		names.add(Shared.Texts.OWN_LAYOUTS_EDIT);
		acts.add(opens(id, false));
		names.add(Shared.Texts.OWN_LAYOUTS_NAME);
		acts.add(
			new Act() {
				void run() {
					ActionPick.write(
						ui,
						Shared.Texts.OWN_LAYOUTS_NAME,
						Shared.Texts.OWN_LAYOUTS_NAME_HELP,
						name,
						false,
						false,
						new ActionPick.Written() {
							String wrong(final String text) {
								if (text.trim().isEmpty()) return Shared.Texts.OWN_LAYOUTS_NAMELESS;
								if (OwnLayouts.taken(ui.a, text, id)) return Shared.Texts.OWN_LAYOUTS_TAKEN;
								does(
									new Does() {
										void run() throws IOException, JSONException {
											OwnLayouts.rename(ui.a, id, text);
										}
									}
								).run();
								return null;
							}
						}
					);
				}
			}
		);
		names.add(Shared.Texts.OWN_LAYOUTS_COPY);
		acts.add(
			does(
				new Does() {
					void run() throws IOException, JSONException {
						OwnLayouts.copy(ui.a, id);
					}
				}
			)
		);
		names.add(Shared.Texts.OWN_LAYOUTS_EXPORT);
		acts.add(opens(id, true));
		names.add(Shared.Texts.OWN_LAYOUTS_REMOVE);
		acts.add(
			new Act() {
				void run() {
					remove(id, name);
				}
			}
		);
		ActionPick.manage(ui, name, names.toArray(new String[0]), acts.toArray(new Act[0]));
	}

	private void remove(final String id, String name) {
		new android.app.AlertDialog.Builder(ui.a)
			.setTitle(Shared.Texts.OWN_LAYOUTS_REMOVE)
			.setMessage(
				Shared.Texts.OWN_LAYOUTS_REMOVE_ASK.replace("{name}", name).replace(
					"{other}",
					Store.name(ui.a, Shared.Defaults.LAYOUT)
				)
			)
			.setNegativeButton(Shared.Texts.OWN_LAYOUTS_CANCEL, null)
			.setPositiveButton(
				Shared.Texts.OWN_LAYOUTS_REMOVE,
				new android.content.DialogInterface.OnClickListener() {
					public void onClick(android.content.DialogInterface d, int w) {
						does(
							new Does() {
								void run() throws IOException {
									OwnLayouts.remove(ui.a, id);
								}
							}
						).run();
					}
				}
			)
			.show();
	}
}

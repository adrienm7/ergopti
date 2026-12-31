package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import java.util.ArrayList;
import java.util.List;

/** The keyboards of the user in the settings: each is a line, whose window changes all of it. */
final class OwnRows {

	private final Ui ui;
	private final Act again;

	/** @param again Draws the page again. */
	OwnRows(Ui ui, Act again) {
		this.ui = ui;
		this.again = again;
	}

	/** The card of the list, for who has one. */
	void draw() {
		final OwnKeyboards all = InUse.all(ui.a);
		String now = all.of(InUse.now(ui.prefs)).id;
		ui.card(Shared.Texts.KEYBOARDS_MINE, Shared.Texts.KEYBOARDS_HOW);
		for (final OwnKeyboards.One k : all.all)
			ui.link(
				InUse.title(ui.a, k),
				InUse.told(ui.a, k),
				k.id.equals(now) ? Shared.Texts.KEYBOARDS_USED : "",
				new Act() {
					void run() {
						change(k.id);
					}
				}
			);
		add();
	}

	/** The line that adds one: all that is seen of the list by who has a single keyboard. */
	void add() {
		if (InUse.all(ui.a).full()) return;
		ui.link(
			Shared.Texts.KEYBOARDS_ADD,
			Shared.Texts.KEYBOARDS_ADD_HELP,
			"",
			new Act() {
				void run() {
					Dialogues.layouts(
						ui,
						null,
						new Dialogues.Chosen() {
							public void chosen(final String layout) {
								final OwnKeyboards all = InUse.all(ui.a);
								speak(
									all.of(InUse.now(ui.prefs)).languages,
									new Spoken() {
										void spoken(List<String> languages) {
											all.add(layout, languages);
											keep(all, InUse.now(ui.prefs));
										}
									}
								);
							}
						}
					);
				}
			}
		);
	}

	private void keep(OwnKeyboards all, String now) {
		InUse.write(ui.a, all, now);
		Languages.sync(ui.a);
		again.run();
	}

	// ----- One keyboard -----

	private abstract static class Spoken {

		abstract void spoken(List<String> languages);
	}

	/** Asks for the languages typed on a keyboard. Those chosen before keep their order: the first one is spoken. */
	private void speak(final List<String> now, final Spoken then) {
		final int n = Languages.ALL.length;
		String[] names = new String[n];
		final boolean[] on = new boolean[n];
		for (int i = 0; i < n; i++) {
			names[i] = Languages.ALL[i][1];
			on[i] = now.contains(Languages.ALL[i][0]);
		}
		new AlertDialog.Builder(ui.a)
			.setTitle(Shared.Texts.KEYBOARDS_LANGUAGES_TITLE)
			.setMultiChoiceItems(
				names,
				on,
				new DialogInterface.OnMultiChoiceClickListener() {
					public void onClick(DialogInterface d, int i, boolean yes) {
						on[i] = yes;
					}
				}
			)
			.setNegativeButton(Shared.Texts.KEYBOARDS_CANCEL, null)
			.setPositiveButton(
				Shared.Texts.KEYBOARDS_KEEP,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						List<String> all = new ArrayList<String>();
						for (String l : now) if (!Languages.has(l) || on[Languages.place(l)]) all.add(l);
						for (int i = 0; i < n; i++) if (on[i] && !all.contains(Languages.ALL[i][0])) all.add(Languages.ALL[i][0]);
						then.spoken(all);
					}
				}
			)
			.show();
	}

	/** Everything that can be done to one of them. */
	private void change(final String id) {
		final OwnKeyboards all = InUse.all(ui.a);
		final OwnKeyboards.One k = all.of(id);
		final String now = InUse.now(ui.prefs);
		final int at = all.all.indexOf(k);
		List<String> names = new ArrayList<String>();
		List<Act> acts = new ArrayList<Act>();
		if (!all.of(now).id.equals(id)) {
			names.add(Shared.Texts.KEYBOARDS_USE);
			acts.add(
				new Act() {
					void run() {
						keep(all, id);
					}
				}
			);
		}
		names.add(Shared.Texts.KEYBOARDS_LAYOUT);
		acts.add(
			new Act() {
				void run() {
					Dialogues.layouts(
						ui,
						null,
						new Dialogues.Chosen() {
							public void chosen(String layout) {
								all.change(new OwnKeyboards.One(id, layout, k.languages, k.name));
								keep(all, now);
							}
						}
					);
				}
			}
		);
		names.add(Shared.Texts.KEYBOARDS_LANGUAGES);
		acts.add(
			new Act() {
				void run() {
					speak(
						k.languages,
						new Spoken() {
							void spoken(List<String> languages) {
								all.change(new OwnKeyboards.One(id, k.layout, languages, k.name));
								keep(all, now);
							}
						}
					);
				}
			}
		);
		if (k.languages.size() > 1) {
			names.add(Shared.Texts.KEYBOARDS_MAIN);
			acts.add(
				new Act() {
					void run() {
						main(all, k, now);
					}
				}
			);
		}
		names.add(Shared.Texts.KEYBOARDS_NAME);
		acts.add(
			new Act() {
				void run() {
					ActionPick.write(
						ui,
						Shared.Texts.KEYBOARDS_NAME,
						Shared.Texts.KEYBOARDS_NAME_HELP,
						k.name == null ? "" : k.name,
						false,
						false,
						new ActionPick.Written() {
							String wrong(String text) {
								String name = text.trim();
								all.change(new OwnKeyboards.One(id, k.layout, k.languages, name.isEmpty() ? null : name));
								keep(all, now);
								return null;
							}
						}
					);
				}
			}
		);
		if (at > 0) moves(names, acts, Shared.Texts.KEYBOARDS_UP, all, id, at - 1);
		if (at < all.all.size() - 1) moves(names, acts, Shared.Texts.KEYBOARDS_DOWN, all, id, at + 1);
		if (!all.full()) {
			names.add(Shared.Texts.KEYBOARDS_COPY);
			acts.add(
				new Act() {
					void run() {
						all.copy(id);
						keep(all, now);
					}
				}
			);
		}
		if (all.all.size() > 1) {
			names.add(Shared.Texts.KEYBOARDS_REMOVE);
			acts.add(
				new Act() {
					void run() {
						keep(all, all.remove(id, all.of(now).id));
					}
				}
			);
		}
		ActionPick.manage(ui, InUse.title(ui.a, k), names.toArray(new String[0]), acts.toArray(new Act[0]));
	}

	private void moves(
		List<String> names,
		List<Act> acts,
		String name,
		final OwnKeyboards all,
		final String id,
		final int to
	) {
		names.add(name);
		acts.add(
			new Act() {
				void run() {
					String now = all.of(InUse.now(ui.prefs)).id;
					all.move(id, to);
					keep(all, now);
				}
			}
		);
	}

	/** Asks which language is dictated and read aloud on it. */
	private void main(final OwnKeyboards all, final OwnKeyboards.One k, final String now) {
		String[] names = new String[k.languages.size()];
		for (int i = 0; i < names.length; i++) names[i] = InUse.named(k.languages.get(i));
		ActionPick.list(
			ui,
			Shared.Texts.KEYBOARDS_MAIN,
			names,
			new ActionPick.Item() {
				void chosen(int i) {
					List<String> languages = new ArrayList<String>(k.languages);
					languages.add(0, languages.remove(i));
					all.change(new OwnKeyboards.One(k.id, k.layout, languages, k.name));
					keep(all, now);
				}
			}
		);
	}
}

package keyboard;

import android.content.SharedPreferences;
import java.util.List;

/** What the bar offers of a copy just made: the whole of it, then what it holds. */
final class ClipTips {

	interface To {
		void paste(String text);
		/** Whether the field takes pictures of this type. */
		boolean takes(String mime);
		void picture(Clips.Clip k);
		/** Writes this text in place of the last letters. */
		void instead(int letters, String text);
	}

	private static final int PARTS = 3;

	private ClipTips() {}

	/** Adds the text copied last, as it will be pasted, and its parts; nothing when it is old or already pasted. */
	static void add(List<Tip> l, SharedPreferences p, final Clips clips, To to) {
		String copied = clips.fresh();
		if (copied == null) {
			picture(l, clips, to);
			return;
		}
		String whole = ClipLinks.given(p, copied);
		l.add(tip(clips, Clips.brief(whole), whole, Icons.CLIPS, to));
		if (!p.getBoolean(ClipParts.ON, true)) return;
		int left = PARTS;
		for (ClipParts.Part x : clips.parts(whole)) if (left-- > 0) l.add(tip(clips, x.text, x.text, x.kind.icon, to));
	}

	/** The least letters of a name before its text is offered, and how much of the text is shown. */
	private static final int NAMED = 2,
		SEEN = 24;

	/** The saved texts whose name begins like the word being written. Costs nothing while no copy has a name. */
	static void named(List<Tip> l, Clips clips, final String word, final To to) {
		if (word.length() < NAMED || clips.named().isEmpty()) return;
		String w = Words.fold(word);
		int left = PARTS;
		for (final Clips.Clip k : clips.named()) {
			if (left == 0 || !Words.fold(k.name).startsWith(w) || !k.picture.isEmpty()) continue;
			left--;
			String s = Clips.brief(k.text);
			Tip t = new Tip(Icons.PIN, k.name + " → " + (s.length() > SEEN ? s.substring(0, SEEN).trim() + "…" : s), null) {
				public void run() {
					to.instead(word.length(), k.text);
				}
			};
			t.icon = Icons.PIN;
			l.add(t);
		}
	}

	/** The picture just copied, where it can be written; elsewhere the paste of the application does as well. */
	private static void picture(List<Tip> l, final Clips clips, final To to) {
		final Clips.Clip k = clips.freshPicture();
		if (k == null || !to.takes(k.mime)) return;
		l.add(
			new Tip("", "Insérer l’image", clips.look()) {
				public void run() {
					clips.used();
					to.picture(k);
				}
			}
		);
	}

	/** The same for a field of digits: the code of a message, the part this field asks for, or a copy made of digits. */
	static void digits(List<Tip> l, final Clips clips, boolean secret, Pad.Kind field, To to) {
		String copied = clips.fresh(),
			code = Pad.code(copied);
		if (copied == null) return;
		if (code != null) l.add(tip(clips, code, code, Icons.CLIPS, to));
		else if (secret) return;
		else if (copied.trim().matches("[\\d+*#., /:()-]{1,30}")) l.add(
			tip(clips, copied.trim(), copied.trim(), Icons.CLIPS, to)
		);
		else for (ClipParts.Part x : clips.parts(copied)) {
			if (!x.kind.name().equals(field.name())) continue;
			// The field has its own currency.
			String s = x.kind == ClipKind.AMOUNT ? x.text.replaceAll("[^\\d.,]", "") : x.text;
			l.add(tip(clips, s, s, x.kind.icon, to));
			return;
		}
	}

	private static Tip tip(final Clips clips, String label, final String text, String icon, final To to) {
		Tip t = new Tip(icon, label, null) {
			public void run() {
				clips.used();
				to.paste(text);
			}
		};
		t.icon = icon;
		return t;
	}
}

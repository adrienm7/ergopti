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
		/** A copied text that the bar offers was held. */
		void held(String text);
	}

	private static final int PARTS = 3;
	private static final String DIGITS = "[\\d+*#., /:()-]{1,30}";

	private ClipTips() {}

	/** The copy the bar offers, small: its drawing alone, after the words; null for none. */
	static Tip small(SharedPreferences p, final Clips clips, To to) {
		List<Tip> l = new java.util.ArrayList<Tip>();
		add(l, p, clips, to);
		if (l.isEmpty()) return null;
		Tip t = l.get(0);
		if (t.picture == null && t.icon == null) t.icon = Icons.PICTURE;
		t.small = t.behind = true;
		return t;
	}

	/** The cross beside a copy offered whole. */
	static Tip refuse(final Runnable then) {
		Tip t = new Tip("", Shared.Texts.CLIPS_REFUSE, null) {
			public void run() {
				then.run();
			}
		};
		t.icon = Icons.CROSS;
		t.small = t.behind = true;
		return t;
	}

	/** Adds the text copied last, as it will be pasted, and its parts; nothing when it is old or already pasted. */
	static void add(List<Tip> l, SharedPreferences p, final Clips clips, To to) {
		String copied = clips.fresh();
		if (copied == null) {
			picture(l, p, clips, to);
			return;
		}
		Clips.Clip k = clips.freshest();
		if (k.sensitive) {
			if (p.getBoolean(SECRETS, Shared.Defaults.CLIP_SENSITIVE_TIPS)) l.add(secret(p, clips, k, to));
			return;
		}
		String whole = ClipLinks.given(p, copied);
		l.add(tip(clips, Clips.brief(whole), whole, Icons.CLIPS, to));
		if (!p.getBoolean(ClipParts.ON, Shared.Defaults.CLIP_PARTS)) return;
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
	private static void picture(List<Tip> l, SharedPreferences p, final Clips clips, final To to) {
		final Clips.Clip k = clips.freshPicture();
		if (!to.takes(k.mime) || (k.sensitive && !p.getBoolean(SECRETS, Shared.Defaults.CLIP_SENSITIVE_TIPS))) return;
		l.add(
			new Tip("", "Insérer l’image", Clips.masked(p, k) ? null : clips.look()) {
				public void run() {
					clips.used();
					to.picture(k);
				}
			}
		);
	}

	/** Whether the bar offers the sensitive copies and the passwords typed. */
	static final String SECRETS = "clipSensitiveTips";
	private static final int SECRETS_MOST = 3;

	private static Tip secret(SharedPreferences p, Clips clips, Clips.Clip k, To to) {
		return tip(clips, Clips.brief(Clips.seen(p, k)), k.text, Icons.LOCK, to);
	}

	/** For a password field: the passwords typed in this application, then the sensitive copies still in their time; `digits` for one that takes no letter. */
	static void secrets(List<Tip> l, SharedPreferences p, Clips clips, List<Clips.Clip> typed, boolean digits, To to) {
		if (!p.getBoolean(SECRETS, Shared.Defaults.CLIP_SENSITIVE_TIPS)) return;
		List<String> said = new java.util.ArrayList<String>();
		List<Clips.Clip> all = new java.util.ArrayList<Clips.Clip>(typed);
		all.addAll(clips.secrets());
		for (Clips.Clip k : all) {
			if (said.size() == SECRETS_MOST || said.contains(k.text)) continue;
			if (digits && !k.text.trim().matches(DIGITS)) continue;
			said.add(k.text);
			l.add(secret(p, clips, k, to));
		}
	}

	/** The same for a field of digits: the code of a message, the part this field asks for, or a copy made of digits. */
	static void digits(List<Tip> l, SharedPreferences p, final Clips clips, boolean secret, Pad.Kind field, To to) {
		String copied = clips.fresh(),
			code = Pad.code(copied);
		boolean plain = copied != null && !clips.freshest().sensitive;
		// The sensitive ones are offered there already (secrets).
		if (secret) {
			if (plain && code != null) l.add(tip(clips, code, code, Icons.CLIPS, to));
			return;
		}
		// A code marked as sensitive is offered for all its time, and not only just after its copy.
		if (p.getBoolean(SECRETS, Shared.Defaults.CLIP_SENSITIVE_TIPS)) for (Clips.Clip k : clips.secrets())
			if (k.text.trim().matches(DIGITS)) {
				l.add(secret(p, clips, k, to));
				return;
			}
		if (!plain) return;
		if (code != null) l.add(tip(clips, code, code, Icons.CLIPS, to));
		else if (copied.trim().matches(DIGITS)) l.add(tip(clips, copied.trim(), copied.trim(), Icons.CLIPS, to));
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
		t.whole = icon.equals(Icons.CODE);
		// A code serves once, and nothing private is written by an abbreviation.
		if (!t.whole && !icon.equals(Icons.LOCK)) t.held = new Runnable() {
			public void run() {
				to.held(text);
			}
		};
		return t;
	}
}

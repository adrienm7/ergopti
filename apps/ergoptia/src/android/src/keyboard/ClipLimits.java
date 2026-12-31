package keyboard;

import android.content.Context;
import android.content.SharedPreferences;

/** When each copy leaves the history, as the settings say. They are read once for a whole list. */
final class ClipLimits {

	/** The settings, in minutes: of the copies marked as sensitive, of the codes, and of the passwords typed. */
	static final String SENSITIVE = "clipSensitive",
		CODES = "clipCodes",
		TYPED = "typedSecrets";
	/** Kept as long as any other copy; and never kept. */
	static final int LIKE_OTHERS = -1,
		NEVER = 0;
	private static final int MINUTE_MS = 60000;
	private static final long DAY = 86400000L;
	/** No code with the spaces around it is longer: what is, is not judged each time the list is saved. */
	private static final int CODE_LONGEST = 64;
	private final int days, pictures, sensitive, codes, typed;

	ClipLimits(Context c) {
		SharedPreferences p = Store.prefs(c);
		days = Clips.days(c);
		pictures = ClipPictures.days(c);
		sensitive = sensitive(p);
		codes = p.getInt(CODES, Shared.Defaults.CLIP_CODES);
		typed = typed(p);
	}

	static int sensitive(SharedPreferences p) {
		return p.getInt(SENSITIVE, Shared.Defaults.CLIP_SENSITIVE);
	}

	static int typed(SharedPreferences p) {
		return p.getInt(TYPED, Shared.Defaults.TYPED_SECRETS);
	}

	/** What was written before this moment is kept no more; the beginning of time when copies stay for ever. */
	long ago(long now) {
		return days < 0 ? Long.MAX_VALUE : days == 0 ? Long.MIN_VALUE : now - days * DAY;
	}

	/** The moment this copy leaves; the end of time for one that stays. */
	long end(Clips.Clip k) {
		if (days < 0) return Long.MIN_VALUE;
		if (k.pinned) return Long.MAX_VALUE;
		long end = days > 0 ? k.at + days * DAY : Long.MAX_VALUE;
		if (k.sensitive && sensitive != LIKE_OTHERS) return after(k, sensitive);
		if (pictures > 0 && ClipPictures.is(k)) end = Math.min(end, k.at + pictures * DAY);
		if (codes != LIKE_OTHERS && k.text.length() < CODE_LONGEST && k.kind() == ClipKind.CODE) end = Math.min(
			end,
			after(k, codes)
		);
		return end;
	}

	/** The same for a password typed. */
	long typedEnd(Clips.Clip k) {
		return after(k, typed);
	}

	private static long after(Clips.Clip k, int minutes) {
		return minutes == NEVER ? Long.MIN_VALUE : k.at + (long) minutes * MINUTE_MS;
	}
}

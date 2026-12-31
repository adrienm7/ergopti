package keyboard;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The rules of the files of the languages: which come, which leave, which serve meanwhile, when to look for newer ones
 * and on which network. language-file-keeper.cjs is their reference, and FileKeeperTest replays the cases both keyboards
 * answer. Nothing here reads a file or a network: LanguageFiles.java does what this says.
 */
final class FileKeeper {

	/** What became of a transfer. The first two end it well. */
	static final String WHOLE = "whole",
		UNWANTED = "unwanted",
		CUT = "cut",
		TOO_LONG = "too_long",
		ALTERED = "altered";
	/** Why a file cannot be downloaded. */
	static final String NOT_PUBLISHED = "not_published",
		NEEDS_APP = "needs_app";
	static final long NEVER = Long.MAX_VALUE;

	/** What to do with the files of the phone. */
	static final class Plan {

		/** Those to copy from the application, and those to download, in order. */
		final List<FileCatalog.Entry> take = new ArrayList<FileCatalog.Entry>(),
			fetch = new ArrayList<FileCatalog.Entry>();
		final List<String> remove = new ArrayList<String>();
		/** For each need, the file that serves now, and why none can come. */
		final Map<String, String> serve = new LinkedHashMap<String, String>(),
			lacks = new LinkedHashMap<String, String>();
	}

	/** The network there is, and whether the user asked by hand. */
	static final class Network {

		final boolean asked, saving, metered;

		Network(boolean asked, boolean saving, boolean metered) {
			this.asked = asked;
			this.saving = saving;
			this.metered = metered;
		}

		/** A first file comes at once, a newer one waits for a network that costs nothing. */
		boolean lets(boolean serves) {
			return asked || (!saving && !(metered && serves));
		}
	}

	private final String key;
	/** What the user needs now, as « words.fr », in the order it comes. */
	private List<String> wanted;
	FileCatalog catalog;
	/** The files on the phone, whole. */
	List<String> held = new ArrayList<String>();
	/** What the files of the application are. */
	private List<FileCatalog.Entry> inside = Collections.emptyList();
	/** Whether the application carries its files: it then asks the network for nothing. */
	boolean complete;
	private boolean busy;
	/** The file on its way; null for the catalog. */
	FileCatalog.Entry running;
	/** The files that did not come: the others go before them. */
	private final Set<String> failed = new HashSet<String>();

	FileKeeper(String key, List<String> wanted) {
		this.key = key;
		this.wanted = wanted;
	}

	/**
	 * What the user needs, in the order it comes.
	 * @param languages For each kind that has a file for each language, those the user chose: the words of a language are
	 *   turned off without the hotstrings of that language, which have switches of their own.
	 */
	static List<String> wanted(Map<String, List<String>> languages) {
		List<String> r = new ArrayList<String>();
		String[] kinds = Shared.LanguageFiles.KINDS_ID;
		for (int i = 0; i < kinds.length; i++) {
			List<String> chosen = Shared.LanguageFiles.KINDS_BY_LANGUAGE[i]
				? languages.get(kinds[i])
				: Collections.singletonList(FileCatalog.ALL);
			if (chosen != null) for (String l : chosen) r.add(kinds[i] + "." + l);
		}
		return r;
	}

	static Plan plan(FileCatalog catalog, Collection<String> held, List<String> wanted, List<FileCatalog.Entry> inside) {
		Plan p = new Plan();
		List<String> mine = new ArrayList<String>(held);
		Collections.sort(mine);
		for (String name : mine) {
			FileCatalog.Named n = FileCatalog.named(name);
			if (n != null && !wanted.contains(n.slot())) p.remove.add(name);
		}
		for (String slot : wanted) one(p, slot, catalog, mine, inside);
		return p;
	}

	private static void one(Plan p, String slot, FileCatalog catalog, List<String> mine, List<FileCatalog.Entry> inside) {
		FileCatalog.Entry target = null;
		boolean offered = false;
		if (catalog != null) for (FileCatalog.Entry e : catalog.files) {
			if (!e.slot().equals(slot)) continue;
			offered = true;
			if (target == null && e.known()) target = e;
		}
		List<String> own = new ArrayList<String>();
		String old = null;
		for (String name : mine) {
			FileCatalog.Named n = FileCatalog.named(name);
			if (n == null || !n.slot().equals(slot)) continue;
			own.add(name);
			if (old == null && n.known()) old = name;
		}
		if (target != null && own.contains(target.file)) {
			p.serve.put(slot, target.file);
			own.remove(target.file);
			p.remove.addAll(own);
			return;
		}
		if (old != null) p.serve.put(slot, old);
		FileCatalog.Entry carried = null;
		for (FileCatalog.Entry e : inside) if (carried == null && e.slot().equals(slot) && e.known()) carried = e;
		// Older words of the application serve too, when the phone has none and the newest are still to come.
		boolean is = carried != null && target != null && carried.file.equals(target.file);
		if (is || (carried != null && old == null)) p.take.add(carried);
		if (is) return;
		if (target != null) p.fetch.add(target);
		else if (catalog != null) p.lacks.put(slot, offered ? NEEDS_APP : NOT_PUBLISHED);
	}

	Plan plan() {
		return plan(catalog, held, wanted, inside);
	}

	/** Forgets what no longer serves; the caller deletes those files. */
	private void tidy() {
		held.removeAll(plan().remove);
	}

	/**
	 * Takes the catalog an application carries, when it is newer than the one known.
	 * @param text Null for a light application, which carries none.
	 * @param names The files it carries: all of those of its catalog, or some languages.
	 * @return What its catalog is worth, « kept » when the one known stays, or « light ».
	 */
	String install(byte[] text, Collection<String> names) {
		busy = false;
		inside = Collections.emptyList();
		// Even one whose own catalog is refused: what is wrong with it is mended by the next application.
		complete = text != null;
		if (!complete) return "light";
		// Its own files are listed by its own catalog, even once a newer one is known.
		FileCatalog.Opened o = FileCatalog.open(text, key, 0);
		if (o.catalog == null) return o.verdict;
		inside = new ArrayList<FileCatalog.Entry>();
		for (FileCatalog.Entry e : o.catalog.files) if (names.contains(e.file)) inside.add(e);
		boolean newer = o.catalog.sequence > known();
		if (newer) catalog = o.catalog;
		tidy();
		return newer ? FileCatalog.NEWER : "kept";
	}

	private int known() {
		return catalog == null ? 0 : catalog.sequence;
	}

	/** Starts again after a wait: what failed is tried once more. */
	void again(List<String> now) {
		failed.clear();
		choose(now);
	}

	void choose(List<String> now) {
		wanted = now;
		tidy();
	}

	/** The files that may be downloaded on this network, in order. */
	private List<FileCatalog.Entry> allowed(Network n) {
		Plan p = plan();
		List<FileCatalog.Entry> r = new ArrayList<FileCatalog.Entry>();
		if (complete) return r;
		for (FileCatalog.Entry e : p.fetch) if (n.lets(p.serve.containsKey(e.slot()))) r.add(e);
		return r;
	}

	/** Whether every file that may come was tried and failed: they wait before they are tried again. */
	boolean tired(Network n) {
		List<FileCatalog.Entry> all = plan().take;
		all.addAll(allowed(n));
		for (FileCatalog.Entry e : all) if (!failed.contains(e.file)) return false;
		return !all.isEmpty();
	}

	/** Starts to look at the catalog; false while something else comes, and in an application that asks for nothing. */
	boolean look() {
		if (busy || complete) return false;
		busy = true;
		running = null;
		return true;
	}

	/** Starts to copy the next file from the application; null when there is none, or while something comes. */
	FileCatalog.Entry copy() {
		return busy ? null : next(plan().take);
	}

	/** Starts to download the next file. */
	FileCatalog.Entry fetch(Network n) {
		return busy ? null : next(allowed(n));
	}

	boolean busy() {
		return busy;
	}

	private FileCatalog.Entry next(List<FileCatalog.Entry> all) {
		if (all.isEmpty()) return null;
		FileCatalog.Entry first = null;
		for (FileCatalog.Entry e : all) if (first == null && !failed.contains(e.file)) first = e;
		// One file that never comes must not hold back the others: it waits until each was tried.
		if (first == null) {
			failed.clear();
			first = all.get(0);
		}
		busy = true;
		return (running = first);
	}

	/** Ends the look with what answered; what it is worth. */
	String looked(byte[] came) {
		busy = false;
		FileCatalog.Opened o = FileCatalog.open(came, key, known());
		if (o.catalog != null) catalog = o.catalog;
		tidy();
		return o.verdict;
	}

	/** Whether what came is the file of the catalog. */
	static String judge(FileCatalog.Entry e, long bytes, String digest) {
		if (bytes < e.bytes) return CUT;
		if (bytes > e.bytes) return TOO_LONG;
		return digest.equals(e.digest) ? WHOLE : ALTERED;
	}

	/** Ends the transfer of a file with what it is worth: it is held from now on when it is whole. */
	String came(String verdict) {
		busy = false;
		if (!verdict.equals(WHOLE)) {
			failed.add(running.file);
			return verdict;
		}
		// The user may have changed their mind while it came.
		if (!wanted.contains(running.slot())) return UNWANTED;
		held.add(running.file);
		tidy();
		return verdict;
	}

	/** Ends what was on its way without anything: no network, no room, or a refusal. */
	void lost() {
		busy = false;
		if (running != null) failed.add(running.file);
	}

	/** What the look at the catalog goes by. All moments are in seconds. */
	static final class Looks {

		long looked = NEVER,
			tried = NEVER;
		int failures;
		/** The switch of the user, and whether the phone has a catalog. */
		boolean automatic = true,
			held;

		/** How long until the next look, in seconds; NEVER for never. */
		long before(long now) {
			// Without a catalog no language has any words: it is needed as they are, switched off or not.
			if (!held) return 0;
			if (!automatic) return NEVER;
			long from = failures > 0 ? tried : looked;
			// Never yet, or a clock set back since: a date to come would silence the keyboard for years.
			if (from > now) return 0;
			int[] retries = Shared.LanguageFiles.LOOK_RETRY_SECONDS;
			int wait =
				failures > 0 ? retries[Math.min(failures, retries.length) - 1] : Shared.LanguageFiles.LOOK_EVERY_SECONDS;
			return Math.max(0, from + wait - now);
		}
	}
}

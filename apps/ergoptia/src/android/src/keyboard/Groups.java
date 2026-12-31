package keyboard;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/**
 * The titled groups of a list of layouts: the one in use and the recent ones, those of the user, then the languages, then
 * the ways of typing that are not a layout of letters. The rules are those of LayoutList.swift; both replay
 * layout_groups_vectors.json.
 */
final class Groups {

	static final class Group {

		/** Nothing for the results of a search or of a sort, which are one list. */
		final String title;
		final List<Store.Item> items = new ArrayList<Store.Item>();

		Group(String title) {
			this.title = title;
		}
	}

	private Groups() {}

	/** One list without a title. */
	static List<Group> whole(List<Store.Item> items) {
		List<Group> r = new ArrayList<Group>();
		add(r, new Group(""), items);
		return r;
	}

	/**
	 * @param items In the order that each group keeps.
	 * @param current The one in use.
	 * @param recent The identities of those used, the last one first.
	 * @param language That of the phone, whose layouts come before the others.
	 */
	static List<Group> of(List<Store.Item> items, String current, List<String> recent, String language) {
		List<Store.Item> first = new ArrayList<Store.Item>(),
			mine = new ArrayList<Store.Item>(),
			others = new ArrayList<Store.Item>();
		List<String> ids = new ArrayList<String>(recent);
		ids.add(0, current);
		Set<String> seen = new HashSet<String>();
		for (String id : ids) for (Store.Item t : items) if (t.id.equals(id) && seen.add(id)) first.add(t);
		Map<String, List<Store.Item>> languages = new TreeMap<String, List<Store.Item>>(String.CASE_INSENSITIVE_ORDER);
		List<Store.Item> own = new ArrayList<Store.Item>();
		for (Store.Item t : items) {
			if (seen.contains(t.id)) continue;
			List<Store.Item> to = OwnLayouts.is(t.id) ? mine : Rows.isBig(t) ? others : t.lang.equals(language) ? own : null;
			if (to == null) {
				String name = Rows.language(t.lang);
				to = languages.get(name);
				if (to == null) languages.put(name, (to = new ArrayList<Store.Item>()));
			}
			to.add(t);
		}
		List<Group> r = new ArrayList<Group>();
		add(r, new Group(Shared.Texts.LAYOUTS_RECENT), first);
		add(r, new Group(Shared.Texts.OWN_LAYOUTS_MINE), mine);
		add(r, new Group(Rows.language(language)), own);
		for (Map.Entry<String, List<Store.Item>> e : languages.entrySet()) add(r, new Group(e.getKey()), e.getValue());
		add(r, new Group(Shared.Texts.LAYOUTS_OTHERS), others);
		return r;
	}

	private static void add(List<Group> all, Group g, List<Store.Item> items) {
		if (items.isEmpty()) return;
		g.items.addAll(items);
		all.add(g);
	}
}

// packages/features/shortcuts/src/android/engine/ReleaseChord.java
package ergopti.shortcuts;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Two modifier keys pressed together and let go with nothing in between. It only watches: both reach the application. The Java
 * of release_chord.lua; both replay release_chord_vectors.json.
 */
public final class ReleaseChord {

	private final List<List<String>> pairs;
	private final int mostMs;
	private final Map<String, Long> down = new HashMap<>();
	private final Set<String> pressed = new HashSet<>();
	private int count;
	private boolean clean;

	/** @param mostMs The longest press of each key. */
	public ReleaseChord(List<List<String>> pairs, int mostMs) {
		if (mostMs < 1) throw new IllegalArgumentException("release chord: " + mostMs + " ms");
		this.pairs = pairs;
		this.mostMs = mostMs;
	}

	public void down(String key, long now) {
		if (down.isEmpty()) {
			pressed.clear();
			count = 0;
			clean = true;
		}
		down.put(key, now);
		pressed.add(key);
		count++;
	}

	/** The pair this release completes, or null. */
	public List<String> up(String key, long now) {
		Long since = down.remove(key);
		if (since == null) return null;
		if (now - since > mostMs) clean = false;
		if (!down.isEmpty() || !clean || count != 2) return null;
		return pair();
	}

	private List<String> pair() {
		for (List<String> pair : pairs) if (pressed.containsAll(pair)) return pair;
		return null;
	}

	/** Whether the two keys of a pair are down with nothing else, so that letting them go now completes it. */
	public boolean waits(long now) {
		if (!clean || count != 2 || down.size() != 2) return false;
		for (long since : down.values()) if (now - since > mostMs) return false;
		return pair() != null;
	}

	/** Any other key went down. */
	public void spoil() {
		clean = false;
	}
}

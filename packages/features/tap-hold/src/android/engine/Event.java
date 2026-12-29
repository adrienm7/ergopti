// packages/features/tap-hold/src/android/engine/Event.java
package ergopti.taphold;

/** One thing an application, or the keyboard around the engine, receives. */
public final class Event {
	/** What an event is. The three first are the edges of a key. */
	public enum Type {
		DOWN,
		UP,
		REPEAT,
		/** A catalog action a tap runs. */
		ACTION,
		/** Text the layout has no strokes for, to insert as it is. */
		TEXT,
		/** A layer entered or left. */
		LAYER,
		/** A key of the held layer. */
		LAYER_KEY,
		/** The place where the computers tap F24, so that a lone Alt opens no menu. */
		MASK,
		/** The one-shot Shift is armed. */
		ONE_SHOT_SHIFT
	}

	public final Type type;
	/** The key, the action, the text or the layer. */
	public final String what;
	/** The layer and the edge of a LAYER_KEY; whether a LAYER is entered; how long a one-shot stays. */
	public final String layer;
	public final Type edge;
	public final boolean active;
	public final long until;

	private Event(Type type, String what, String layer, Type edge, boolean active, long until) {
		this.type = type;
		this.what = what;
		this.layer = layer;
		this.edge = edge;
		this.active = active;
		this.until = until;
	}

	static Event key(Type edge, String key) {
		return new Event(edge, key, null, null, false, 0);
	}

	static Event action(String id) {
		return new Event(Type.ACTION, id, null, null, false, 0);
	}

	static Event text(String text) {
		return new Event(Type.TEXT, text, null, null, false, 0);
	}

	static Event layer(String layer, boolean active) {
		return new Event(Type.LAYER, null, layer, null, active, 0);
	}

	static Event layerKey(String layer, String key, Type edge) {
		return new Event(Type.LAYER_KEY, key, layer, edge, false, 0);
	}

	static Event mask() {
		return new Event(Type.MASK, null, null, null, false, 0);
	}

	static Event oneShot(long until) {
		return new Event(Type.ONE_SHOT_SHIFT, null, null, null, false, until);
	}

	/** As the parity test writes it: one word for the type, then what the type has. */
	@Override
	public String toString() {
		String name = type.name().toLowerCase(java.util.Locale.ROOT);
		switch (type) {
			case LAYER:
				return name + ' ' + layer + ' ' + active;
			case LAYER_KEY:
				return name + ' ' + layer + ' ' + what + ' ' + edge.name().toLowerCase(java.util.Locale.ROOT);
			case MASK:
				return name;
			case ONE_SHOT_SHIFT:
				return name + ' ' + (until == OneShot.NO_LIMIT ? "none" : String.valueOf(until));
			default:
				return name + ' ' + what;
		}
	}
}

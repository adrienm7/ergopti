// packages/features/shortcuts/src/android/engine/Session.java
package ergopti.shortcuts;

import java.util.List;

/**
 * The shortcuts of one keyboard at work: it hears every key, tells the modifiers struck alone from those that serve, and runs
 * what was asked. The Java of session.lua, without the first presses kept from the application, which a phone does not offer.
 */
public final class Session {

	public interface Host {
		/** Runs an action. */
		void fire(String action);

		/** A shortcut waits for its next step, or no longer does. */
		void waits(boolean waiting);
	}

	private final Sequences engine;
	private final ReleaseChord chord;
	private final Host host;
	private final int aloneMs;
	private String down;
	private long at;
	private boolean clean;

	/** @param aloneMs The longest press of a modifier that is still a tap. */
	public Session(Sequences engine, int aloneMs, Host host) {
		this.engine = engine;
		this.host = host;
		this.aloneMs = aloneMs;
		chord = new ReleaseChord(engine.releases(), aloneMs);
	}

	public Sequences engine() {
		return engine;
	}

	/** When tick() has something to say, or -1. */
	public long due() {
		long at = engine.due();
		return at < 0 ? at : at + 1;
	}

	private boolean apply(Sequences.Decision d) {
		if (d == null) return false;
		if (d.waiting || d.ended != null || d.fire != null) host.waits(engine.waits());
		if (d.fire != null) host.fire(d.fire.action);
		return d.consume;
	}

	public void tick(long now) {
		apply(engine.tick(now));
	}

	/** A key that is no modifier went down, whatever it is: a modifier held now is not struck alone. */
	public void used() {
		clean = false;
		chord.spoil();
	}

	/** One step; whether the application must not get it. A step that is no key of a shortcut is null. */
	public boolean press(String step, long now, String app, boolean again) {
		if (step != null && engine.starts(step)) return apply(engine.press(step, now, app, again));
		if (engine.idle() || again) return false;
		// A key that no step names ends a wait as any other does.
		if (engine.waits()) return apply(engine.press("", now, app, false));
		apply(engine.interrupt());
		return false;
	}

	/**
	 * A modifier key went down or up.
	 *
	 * @param role What it is in a step.
	 * @param claimed Whether the key already does something when it is tapped.
	 */
	public void modifier(String key, String role, boolean pressed, long now, String app, boolean claimed) {
		if (pressed) {
			clean = down == null;
			down = role;
			at = now;
			chord.down(key, now);
			return;
		}
		List<String> pair = chord.up(key, now);
		Shortcut s = pair == null || engine.waits() ? null : engine.released(pair, app);
		if (s != null) {
			apply(engine.interrupt());
			host.fire(s.action);
		}
		if (!role.equals(down)) return;
		boolean alone = clean && now - at <= aloneMs;
		down = null;
		clean = false;
		if (!alone) return;
		if (claimed) apply(engine.interrupt());
		else press(role, now, app, false);
	}

	/** Another field, or a setting changed. */
	public void stop() {
		apply(engine.cancel());
		down = null;
		clean = false;
	}
}

package probe;

/** The same field in a page that Android makes anew when the screen turns, as it does for most applications. */
public final class Remade extends Field {

	@Override
	String action() {
		return "probe.REMADE";
	}
}

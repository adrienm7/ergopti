package keyboard;

/** The colors and the shape of a key that is not a letter: several styles, each made of shades of the one accent. */
final class Dress {

	static final String[] STYLES = { "glow", "quiet", "gradient", "floating", "plain" };
	static final String[] STYLE_NAMES = {
		"Lueur : Entrée en accent, le reste teinté",
		"Discret : icônes en couleur, fond des lettres",
		"Dégradé : l’accent monte vers la droite",
		"Flottant : icônes sans touche, pastilles rondes",
		"Sobre : touches grises, ★ en accent",
	};
	final int fill, ink;
	/** Drawn as a pill, or only as its sign. */
	final boolean pill, bare;

	private Dress(int fill, int ink, boolean pill, boolean bare) {
		this.fill = fill;
		this.ink = ink;
		this.pill = pill;
		this.bare = bare;
	}

	private static Dress on(Palette p, int fill, boolean pill) {
		return new Dress(
			fill,
			Palette.readable(Palette.contrast(p.ink, fill) >= Palette.TEXT ? p.ink : Palette.ink(fill), fill, Palette.SIGN),
			pill,
			false
		);
	}

	/** How to draw a key of this kind, `at` telling where it stands from the left, 0, to the right, 1. */
	static Dress of(String style, Palette p, int kind, float at, boolean active) {
		boolean star = kind == Board.STAR,
			enter = kind == Board.ENTER,
			space = kind == Board.SPACE;
		if (style.equals("plain")) return active
			? new Dress(p.ink, p.back, false, false)
			: star
				? new Dress(p.accent, p.accentInk, false, false)
				: enter
					? new Dress(p.enter, p.enterInk, false, false)
					: new Dress(space ? p.key : p.special, p.ink, false, false);
		if (style.equals("glow")) {
			if (enter || active) return new Dress(p.accent, p.accentInk, false, false);
			if (star) return new Dress(
				Palette.mix(p.key, p.accent, .24f),
				Palette.readable(p.accent, Palette.mix(p.key, p.accent, .24f), Palette.SIGN),
				false,
				false
			);
			return space ? new Dress(p.key, p.ink, false, false) : on(p, Palette.mix(p.special, p.accent, .09f), false);
		}
		if (style.equals("quiet")) {
			if (active) return new Dress(p.accent, p.accentInk, false, false);
			return new Dress(p.key, space ? p.ink : p.mark, false, false);
		}
		if (style.equals("gradient")) {
			if (active) return new Dress(p.ink, p.back, false, false);
			if (enter) return new Dress(p.accent, p.accentInk, false, false);
			return on(p, Palette.mix(p.special, p.accent, .05f + .5f * at * at), false);
		}
		if (active || enter) return new Dress(p.accent, p.accentInk, true, false);
		if (star) return new Dress(
			Palette.mix(p.key, p.accent, .3f),
			Palette.readable(p.accent, Palette.mix(p.key, p.accent, .3f), Palette.SIGN),
			true,
			false
		);
		return space ? new Dress(p.key, p.ink, true, false) : new Dress(p.back, p.contrastOnBack(), true, true);
	}
}

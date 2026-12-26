package keyboard;

/** The colors and the shape of a key that is not a letter: several styles, each made of shades of the one accent. */
final class Dress {

	static final String[] STYLES = { "glow", "quiet", "gradient", "floating", "plain" };
	static final String[] STYLE_NAMES = {
		"Lueur : ★ pâle, Entrée en couleur, le reste teinté",
		"Discret : icônes en couleur, fond des lettres",
		"Dégradé : l’accent monte vers la droite",
		"Flottant : icônes sans touche, pastilles rondes",
		"Sobre : touches grises, ★ en accent",
	};
	final int fill, ink;
	/** Drawn as a pill, or only as its sign. */
	final boolean pill, bare;

	/** How the star key is drawn, whatever the style of the others. */
	static final String STAR = "starStyle";
	static final String[] STARS = {
		"shift",
		"shift_edge",
		"glow",
		"blue",
		"plain",
		"night",
		"outline",
		"gold",
		"gradient",
		"style",
	};
	static final String[] STAR_NAMES = {
		"Étoile bleue, lueur qui va du bleu au rouge",
		"La même, avec le contour",
		"Étoile bleue, lueur bleue fixe",
		"Étoile bleue, sans lueur",
		"Comme Effacer",
		"Fond bleu nuit",
		"Contour bleu",
		"Étoile dorée",
		"Étoile en dégradé bleu et rouge",
		"Selon le style des touches",
	};
	private static final int GOLD = 0xffffd166;

	/** The star key in one of STARS; the last one leaves it to the style of the keys. */
	static Dress star(String how, String style, Palette p) {
		if (how.equals("style")) return of(style, p, Board.STAR, 0, false);
		int fill = how.equals("night") ? Palette.mix(p.deep, Palette.BLACK, .45f) : p.special,
			ink = how.equals("plain") ? p.ink : how.equals("gold") ? GOLD : p.accent;
		return new Dress(fill, Palette.readable(ink, fill, Palette.SIGN), false, false);
	}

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
			? new Dress(p.ink, p.onInk, false, false)
			: star
				? new Dress(p.accent, p.accentInk, false, false)
				: enter
					? new Dress(p.enter, p.enterInk, false, false)
					: new Dress(space ? p.key : p.special, space ? p.ink : p.specialInk, false, false);
		if (style.equals("glow")) {
			if (active) return new Dress(p.deep, Palette.WHITE, false, false);
			if (enter) return on(p, p.vivid, false);
			if (star) return new Dress(p.pale, p.paleInk, false, false);
			return space ? new Dress(p.key, p.ink, false, false) : on(p, Palette.mix(p.special, p.accent, .04f), false);
		}
		if (style.equals("quiet")) {
			if (active) return new Dress(p.deep, Palette.WHITE, false, false);
			return new Dress(p.key, space ? p.ink : p.mark, false, false);
		}
		if (style.equals("gradient")) {
			if (active) return new Dress(p.ink, p.onInk, false, false);
			if (enter) return on(p, p.vivid, false);
			return on(p, Palette.mix(p.special, p.accent, .05f + .5f * at * at), false);
		}
		if (active) return new Dress(p.deep, Palette.WHITE, true, false);
		if (enter) return on(p, p.vivid, true);
		if (star) return new Dress(p.pale, p.paleInk, true, false);
		return space ? new Dress(p.key, p.ink, true, false) : new Dress(p.back, p.contrastOnBack(), true, true);
	}
}

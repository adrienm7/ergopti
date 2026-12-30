package keyboard;

/** All the words this phone knows: those of the languages, those the user typed, and the names. */
interface Lexicon {
	Predictor words();
	/** The learned words, waited for when they are still being read. */
	Learned learned();
	Names names();
}

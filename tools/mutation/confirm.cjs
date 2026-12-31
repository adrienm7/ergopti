// tools/mutation/confirm.cjs

/**
 * ==============================================================================
 * MODULE: A Failure That Is The Mutant's
 * DESCRIPTION:
 * Decides whether a test that failed under a mutant failed because of it.
 *
 * FEATURES & RATIONALE:
 * 1. A test can fail by itself on a loaded host, or take too long there. Believed
 *    once, it kills a mutant no test notices, and the kill is kept from run to run.
 *    So a kill needs three runs: the test fails, fails again with the mutant, and
 *    passes without it.
 * 2. That a test passes without the mutant is asked once in a run, so a kill costs
 *    one more run of the one test that gave it. A test red there is given a second
 *    chance: what the host's load did once must not silence it for the whole run.
 * ==============================================================================
 */

'use strict';

const RED = ['killed', 'timeout'];
const FAILED_ONCE = 'failed once with a mutant, then passed with the same one';

/** What a run says of the mutant. */
const outcomeOf = ({ status, timedOut }) => {
	if (timedOut) return 'timeout';
	return status === 0 ? 'survived' : 'killed';
};

/** The failures of the tests of one lane, confirmed one by one. */
class Confirmations {
	constructor() {
		this.green = new Map();
		this.told = new Set();
	}

	/** Says once why a test is not believed. */
	tell(name, why) {
		const line = `  not believed, ${name}: ${why}`;
		if (!this.told.has(line)) console.log(line);
		this.told.add(line);
	}

	/** Whether these tests were asked, and are red without any mutant: a run of theirs stops there. */
	refused(name) {
		return this.green.get(name) === false;
	}

	/**
	 * The verdict of a mutant no test noticed. One that is red without any mutant judged
	 * nothing and is told apart; repaired, it ends the kept verdict all the same.
	 * @param {{unrun?: string[]}} mutant The mutant, which is told the tests left out.
	 * @param {string[]} tests Those asked.
	 * @param {(test: string) => string} hashOf The state of a test.
	 */
	survivor(mutant, tests, hashOf) {
		const blind = tests.filter((test) => this.refused(test));
		if (blind.length === 0) return { state: 'survived', tests };
		const told = blind.map((test) => `${test} (red without any mutant)`);
		mutant.unrun = [...(mutant.unrun || []), ...told];
		return {
			state: 'survived',
			tests: tests.filter((test) => !blind.includes(test)),
			killers: tests.map((test) => [test, hashOf(test)])
		};
	}

	/**
	 * Whether a test that failed once kills the mutant.
	 * @param {string} name The test, or the tests, that failed.
	 * @param {() => Promise<string>} again Runs it once more with the mutant.
	 * @param {() => Promise<boolean>} passes Whether it passes without; asked once by name.
	 * @returns {Promise<string|null>} « killed » or « timeout », as the second run
	 *   ended; null when the failure is not the mutant's.
	 */
	async confirm(name, again, passes) {
		const state = await again();
		if (!RED.includes(state)) {
			this.tell(name, FAILED_ONCE);
			return null;
		}
		if (!this.green.has(name)) this.green.set(name, (await passes()) || (await passes()));
		if (this.green.get(name)) return state;
		this.tell(name, 'fails without any mutant too');
		return null;
	}
}

module.exports = { Confirmations, FAILED_ONCE, outcomeOf };

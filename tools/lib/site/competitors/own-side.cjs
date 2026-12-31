// tools/lib/site/competitors/own-side.cjs

/**
 * ==============================================================================
 * MODULE: Our Side Of The Comparisons
 * DESCRIPTION:
 * Answers each compared feature for our own products, from the list of what they do on each
 * system (user-features.cjs) rather than from a word typed beside it. A competitors.json only
 * says which of those features answer for which column.
 *
 * FEATURES & RATIONALE:
 * 1. Yes, partly or no, never unknown: we know what we ship. Partly names the systems that
 *    lack it, and those where it is planned, or what it leaves out, so the reader sees why it is
 *    not a yes.
 * 2. Only the published systems count, and a planned feature is not had.
 * 3. A feature that disappears, or an answer tied to nothing, stops the build: the table
 *    cannot keep saying yes of something that is gone.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../repo-paths.cjs');

/** What an answer may be read from: exactly one of them. */
const TIES = Object.freeze(['user_features', 'project', 'ruled_out_by', 'absent']);
/** The states of a feature that a person can use. */
const PRESENT = Object.freeze(['done', 'beta']);
/** The state of a feature that is decided and not there yet. */
const PLANNED = 'planned';
const WEB_ADDRESS = /^https:/;

/** The state of a feature on a system, or of the one that stands for it there. */
function stateOf(features, id, system) {
	const { state, see } = features.get(id).states[system];
	return see ? features.get(see).states[system].state : state;
}

/**
 * Whether a system has a feature, or the one that stands for it there.
 * @param {Map<string, object>} features The features by id.
 * @param {string} id The feature.
 * @param {string} system The system.
 * @returns {boolean} True when a person can use it there.
 */
const hasFeature = (features, id, system) => PRESENT.includes(stateOf(features, id, system));

/** What is wrong with the way one compared feature is answered. */
function tieProblems(own, features, facts) {
	const ties = TIES.filter((tie) => own[tie] !== undefined);
	if (ties.length !== 1) return [`needs exactly one of ${TIES.join(', ')}`];
	const [tie] = ties;
	const known = tie === 'user_features' ? features : facts;
	const lost = tie === 'absent' ? [] : own[tie].filter((id) => !known.has(id));
	return [
		...lost.map((id) => `is answered by « ${id} », which no longer exists`),
		...(own.limit && tie !== 'user_features' ? [`has a limit, which only a feature can have`] : []),
		...(WEB_ADDRESS.test(own.source) || fs.existsSync(path.join(repoPaths.REPO_ROOT, own.source))
			? []
			: [`names the source « ${own.source} », which does not exist`])
	];
}

/**
 * One answer.
 * @param {object} own An entry of « ergopti » of a competitors.json, whose ties hold.
 * @param {Map<string, object>} features The features by id.
 * @param {string[]} systems The systems the product runs on.
 * @returns {{key: string, support: string, missing: string[], planned: string[],
 *   limit: string|null, guide: string|null}} What makes an answer partly: the systems that lack the feature, those
 *   that will have it, and what it leaves out; and the feature whose page shows how to use it.
 */
function answer(own, features, systems) {
	const said = (support, { missing = [], planned = [], limit = null } = {}) => ({
		key: own.key,
		support,
		missing,
		planned,
		limit,
		guide: support === 'no' ? null : (own.user_features?.[0] ?? null)
	});
	if (own.project) return said('yes');
	if (!own.user_features) return said('no');
	const lacking = systems.filter(
		(system) => !own.user_features.some((id) => hasFeature(features, id, system))
	);
	if (lacking.length === systems.length) return said('no');
	if (lacking.length === 0 && !own.limit) return said('yes');
	const isPlanned = (system) =>
		own.user_features.some((id) => stateOf(features, id, system) === PLANNED);
	return said('partial', {
		missing: lacking.filter((system) => !isPlanned(system)),
		planned: lacking.filter(isPlanned),
		limit: own.limit
	});
}

/**
 * Our side of every module that compares.
 * @param {{dir: string, module: string, file: object}[]} files The parsed competitors files.
 * @param {{features: object[], facts: object[], systems: object[]}} model What
 *   loadUserFeatures() gives.
 * @param {{dir: string, platforms: Record<string, boolean|string>}[]} modules The module
 *   registry; a folder it lacks is the app, which runs on every published system.
 * @returns {{module: string, systems: string[], features: object[]}[]} One row per module.
 * @throws {Error} Listing every answer that is tied to nothing, or to something gone.
 */
function ownSide(files, model, modules) {
	const features = new Map(model.features.map((feature) => [feature.id, feature]));
	const facts = new Map(model.facts.map((fact) => [fact.id, fact]));
	const published = model.systems.filter((system) => system.published).map(({ id }) => id);
	const own = files.filter(({ file }) => file.ergopti);
	const problems = own.flatMap(({ dir, file }) =>
		file.ergopti.flatMap((entry) =>
			tieProblems(entry, features, facts).map((text) => `${dir}: « ${entry.key} » ${text}`)
		)
	);
	if (problems.length > 0) throw new Error(`invalid answers of ours:\n  ${problems.join('\n  ')}`);
	return own.map(({ dir, module, file }) => {
		const registered = modules.find((entry) => entry.dir === dir);
		const compared = (id) => !file.systems || file.systems.includes(id);
		const systems = published.filter(
			(id) => compared(id) && (!registered || registered.platforms[id] === true)
		);
		return {
			module,
			systems,
			features: file.ergopti.map((entry) => answer(entry, features, systems))
		};
	});
}

module.exports = Object.freeze({ ownSide });

// packages/features/hotstrings/web/stryker.config.mjs

/**
 * Mutation testing for the browser hotstring engine.
 *
 * The package already enforces 100 % line, branch, function and statement
 * coverage in vitest.config.ts. This configuration holds the other half of the
 * contract: every mutant Stryker can create in the engine's TypeScript modules
 * must be killed, so thresholds sit at 100 and a single survivor fails the run.
 *
 * `src/web/types.ts` is erased at compile time and `src/web/index.ts` only re-exports,
 * so neither carries behaviour to mutate. The Svelte editor keeps its own
 * component tests and is exercised through editor_model.ts.
 */

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'vitest',
	plugins: ['@stryker-mutator/vitest-runner'],
	vitest: { configFile: 'vitest.config.ts' },

	mutate: ['src/**/*.ts', '!src/web/types.ts', '!src/web/index.ts'],

	reporters: ['clear-text', 'progress', 'html', 'json'],
	htmlReporter: { fileName: 'reports/mutation/mutation.html' },
	jsonReporter: { fileName: 'reports/mutation/mutation.json' },

	thresholds: { high: 100, low: 100, break: 100 },

	// A mutant that breaks a loop condition never finishes; the whole suite runs
	// in about four seconds, so a short timeout keeps those fast to detect.
	timeoutMS: 15000,
	concurrency: 4,
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,
	ignorePatterns: ['node_modules', 'coverage', 'reports', '.stryker-tmp']
};

export default config;

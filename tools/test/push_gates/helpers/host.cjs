// tools/test/push_gates/helpers/host.cjs

/** Another host for one test: its platform, and any other fact of the process. */
'use strict';

/**
 * Says something else of this process until the test ends.
 * @param {{after: Function}} t The test.
 * @param {string} name A property of process.
 * @param {*} value What it is then.
 */
function assume(t, name, value) {
	const own = Object.getOwnPropertyDescriptor(process, name);
	Object.defineProperty(process, name, { ...own, value });
	t.after(() => Object.defineProperty(process, name, own));
}

/** Says the platform is another one until the test ends. */
const onPlatform = (t, name) => assume(t, 'platform', name);

module.exports = { assume, onPlatform };

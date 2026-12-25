// tools/maintainer/windows-live-checks-typing.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, a driver used by hand
 * DESCRIPTION:
 * A check that clicks rows and types real keys into one driver: it requires that no
 * row restarts it, compares what an edit control received, and judges the whole with
 * the errors the driver logged.
 * ==============================================================================
 */

'use strict';

const {
	bootEnglish,
	fail,
	notExecuted,
	pass,
	typeInto
} = require('./windows-live-checks-steps.cjs');

/** Clicks rows of one driver and collects what did not go as it should. */
class LiveTray {
	constructor(session, pid) {
		this.session = session;
		this.pid = pid;
		this.problems = [];
		this.seen = [];
	}

	/**
	 * Clicks a row, confirming a question it asks, and requires the same driver after.
	 * @param {string} label The row's name in a failure.
	 * @param {string[]} row Its path.
	 * @param {string} [dialog] Caption of a question to confirm ('.' for any).
	 */
	async click(label, row, dialog = '.') {
		await this.session.run('click_confirming', [dialog, ...row], 180000, { followReload: true });
		const settled = await this.session.quiesce(this.pid);
		if (settled.reloaded) this.problems.push(`${label} restarted the driver`);
		this.pid = settled.pid;
	}

	/**
	 * Types into a fresh edit control and compares.
	 * @param {string} moment What was done before.
	 * @param {string[][]} steps Typist lines.
	 * @param {string} expected The text the control must hold.
	 */
	async types(moment, steps, expected) {
		const typed = await typeInto(this.session, steps);
		this.seen.push(`${moment}: "${typed}"`);
		if (typed !== expected)
			this.problems.push(`${moment}: typed "${typed}", "${expected}" expected`);
	}

	/** The verdict, an error the driver logged included. */
	verdict() {
		const errors = this.session.loggedErrors();
		if (errors.length > 0) this.problems.push(`the log holds an error: ${errors[0]}`);
		return this.problems.length > 0 ? fail(this.problems.join('; ')) : pass(this.seen.join('; '));
	}
}

/**
 * A check that types real keys into a driver of its own.
 * @param {string} name Session label.
 * @param {string} toml Configuration after the English locale.
 * @param {(tray: LiveTray) => Promise<void>} body
 * @returns {(context: object) => Promise<object>}
 */
const typing = (name, toml, body) => async (context) => {
	const skip = context.otherDriverReason();
	if (skip) return notExecuted(skip);
	const { session, pid } = await bootEnglish(context, name, toml);
	// A first boot saves its full state late.
	const settled = await session.quiesce(pid, { quietMs: 4000 });
	const tray = new LiveTray(session, settled.pid);
	await body(tray);
	return tray.verdict();
};

module.exports = { typing };

// tools/test/screen-reader/mac-reader-state.cjs

/**
 * ==============================================================================
 * MODULE: Mac Reader State
 * DESCRIPTION:
 * What a Mac looks like while VoiceOver is silent: whether its process runs and
 * since when, the application in front, the permission rows of what drives it,
 * its scripting switch, the load, and a picture of the screen, which shows a
 * dialog that took the keyboard. A question the Mac refuses keeps its refusal:
 * that is an answer too.
 * ==============================================================================
 */

'use strict';

const { execFileSync, spawnSync } = require('node:child_process');
const os = require('node:os');
const path = require('node:path');

// A question to a Mac that hangs is dropped, so the state is always written.
const QUESTION_TIMEOUT_MS = 10000;
// The processes a silent reader is explained by: itself, its speech, and what
// macOS puts in front of every application.
const TELLING_PROCESSES =
	/VoiceOver|ScreenReader|speech|universalaccess|UserNotificationCenter|CoreServicesUIAgent|SecurityAgent|tccd/i;
const PERMISSION_ROWS =
	'select service, client, auth_value, indirect_object_identifier from access where service in ' +
	"('kTCCServiceAccessibility', 'kTCCServiceAppleEvents', 'kTCCServicePostEvent', " +
	"'kTCCServiceListenEvent', 'kTCCServiceScreenCapture')";

/** Runs one program and returns its lines, or why it has none. */
function ask(program, args) {
	const { error, status, stdout, stderr } = spawnSync(program, args, {
		encoding: 'utf8',
		timeout: QUESTION_TIMEOUT_MS
	});
	if (error) return ['refused: ' + error.message];
	if (status !== 0) return [`refused (${status}): ` + stderr.trim()];
	return stdout.split('\n').filter((line) => line.trim());
}

/**
 * The state of this Mac, and its screen in a file.
 * @param {string} [picture] - Where the picture goes; none is taken without it.
 * @param {function(string, string[]): string[]} [question]
 * @returns {Record<string, string[]>}
 */
function macReaderState(picture, question = ask) {
	const permissions = (home) =>
		question('sqlite3', [
			'-readonly',
			path.join(home, 'Library/Application Support/com.apple.TCC/TCC.db'),
			PERMISSION_ROWS
		]);
	return {
		processes: question('ps', ['-axo', 'pid,etime,stat,%cpu,command']).filter(
			(line) => TELLING_PROCESSES.test(line) || line.startsWith('refused')
		),
		front: question('lsappinfo', ['front']).flatMap((id) =>
			id.startsWith('refused') ? [id] : question('lsappinfo', ['info', '-only', 'name', id.trim()])
		),
		scripting: question('ls', ['-la', '/private/var/db/Accessibility']),
		permissions: [...permissions('/'), ...permissions(os.homedir())],
		load: question('uptime', []),
		picture: picture ? [picture, ...question('screencapture', ['-x', picture])] : []
	};
}

// What a silent VoiceOver needs beyond Guidepup, which asks it to end and never
// forces it.
const silentMac = Object.freeze({
	state: macReaderState,
	kill: () => execFileSync('pkill', ['-KILL', '-x', 'VoiceOver'])
});

module.exports = { macReaderState, silentMac };

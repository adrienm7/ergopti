// tools/test/outside_lots/support/installed_profiles.cjs

/**
 * ==============================================================================
 * MODULE: Installed Settings Of The Upgrade Proof
 * DESCRIPTION:
 * The settings a released program wrote, the same once a user added comments, and a
 * folder of the case to edit them in.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { prepareInstalledUserProfile } = require('../../compiled-upgrade-contract.cjs');
const { prior } = require('./evidence_records.cjs');

const SCHEMA = prior.config_schema_version;

const HEADER = `[_meta]\nschema_version = ${SCHEMA}\n\n`;

const METRICS =
	'[metrics]\nmetrics_enabled = false\nmetrics_shortcut_typing = "Ctrl+Alt+M"\n' +
	'metrics_shortcut_apps = "Ctrl+Alt+A"\nfuture_dashboard = { keep = 9, enabled = false }\n';

const TAIL = '\n[other]\nkept = "yes" # mine\n';

const NATIVE = HEADER + METRICS + TAIL;

const EDITED =
	`${HEADER}# retained installed dashboard bindings\n[metrics]\nmetrics_enabled = false\n` +
	'metrics_shortcut_typing = "Ctrl+Alt+M" # retained typing\n' +
	'metrics_shortcut_apps = "Ctrl+Alt+A" # retained apps\n' +
	`future_dashboard = { keep = 9, enabled = false } # retained foreign extension\n${TAIL}`;

/** Runs a case in a folder of its own, on a settings file. */
function inFolder(source, act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-profile-edit-'));
	const file = path.join(folder, 'config.toml');
	const [native, edit] = ['native.json', 'edit.json'].map((name) => path.join(folder, name));
	try {
		fs.writeFileSync(file, source);
		return act({
			folder,
			file,
			native,
			edit,
			prepare: () => prepareInstalledUserProfile(file, SCHEMA, native, edit)
		});
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { EDITED, HEADER, METRICS, NATIVE, SCHEMA, TAIL, inFolder };

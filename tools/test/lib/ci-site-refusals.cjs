// tools/test/lib/ci-site-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Site Workflow Refusals
 * DESCRIPTION:
 * The changes of the site's build and deployment steps that test-ci-pipeline-wiring
 * must refuse. Data only: each row names the refusal, the text it changes in the
 * workflow and what it writes instead.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');

/** What a changed step of the build must refuse: the refusal, the text, its replacement. */
const SITE_BUILD_REFUSALS = [
	['missing production build', '  common-build:\n', '  foreign-build:\n'],
	['missing production testbuild', '  common-testbuild:\n', '  foreign-testbuild:\n'],
	['crossed Build dependency', '    needs: [common-site-plan]\n', '    needs: [common-verdict]\n'],
	[
		'Build waits for a browser suite again',
		'    needs: [common-site-plan]\n',
		'    needs: [common-site-plan, common-e2e]\n'
	],
	[
		'crossed accessibility dependency',
		"  common-site-a11y:\n    name: 'Install and launch'\n    needs: [common-build]\n",
		"  common-site-a11y:\n    name: 'Install and launch'\n    needs: [common-e2e]\n"
	],
	[
		'Testbuild after the accessibility shards again',
		"  common-testbuild:\n    name: 'Install and launch'\n    needs: [common-build]\n",
		"  common-testbuild:\n    name: 'Install and launch'\n    needs: [common-site-a11y]\n"
	],
	['missing accessibility judge', '  common-site-judge:\n', '  foreign-judge:\n'],
	[
		'judge before the browser tests',
		'      - common-site-a11y\n      - common-testbuild\n      - common-site-geometry\n    runs-on',
		'      - common-site-a11y\n    runs-on'
	],
	[
		'skipped accessibility judge',
		'      - name: Judge every accessibility shard of both sites\n',
		'      - name: Judge every accessibility shard of both sites\n        if: false\n'
	],
	[
		'unjudged accessibility shards',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/main" \'\'\n',
		'site-accessibility.playwright.cjs "$RUNNER_TEMP/site-a11y/main" \'\' --only=/\n'
	],
	[
		'development shards judged as the stable site',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/dev" /dev\n',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/dev" \'\'\n'
	],
	[
		'foreign accessibility shards',
		'          pattern: common-site-a11y-main-*\n',
		'          pattern: common-site-a11y-*\n'
	],
	[
		'unretained accessibility shard',
		'          path: ${{ runner.temp }}/site-a11y/\n',
		'          path: missing.json\n'
	],
	[
		'one accessibility shard per lot',
		'      SITE_A11Y_SHARD: ${{ matrix.shard }}\n',
		'      SITE_A11Y_SHARD: pages-en\n'
	],
	[
		'wrong scanned target',
		'          name: common-site-build-${{ env.ERGOPTI_SITE_TARGET }}\n          path: ${{ runner.temp }}/received-site\n\n      - name: Scan',
		'          name: common-site-build-main\n          path: ${{ runner.temp }}/received-site\n\n      - name: Scan'
	],
	[
		'forgiven production build',
		'  common-build:\n',
		'  common-build:\n    continue-on-error: true\n'
	],
	[
		'skipped production browser',
		'      - name: Test received production site — ${{ matrix.lot }}\n',
		'      - name: Test received production site — ${{ matrix.lot }}\n        if: false\n'
	],
	['unverified domain', repoPath('          cmp -- {site.cname} build/CNAME\n'), ''],
	[
		'unsealed output',
		repoPath(
			'          node {tools.ci}/release/site-artifact.cjs seal "$bundle/site" "$bundle/build.json"\n'
		),
		''
	],
	[
		'hidden output omitted',
		'          include-hidden-files: true\n',
		'          include-hidden-files: false\n'
	],
	[
		'Testbuild rebuild fallback',
		'      - name: Test received production site — ${{ matrix.lot }}\n',
		'      - run: npm run build\n\n      - name: Test received production site — ${{ matrix.lot }}\n'
	],
	[
		'wrong downloaded target',
		'          name: common-site-build-${{ env.ERGOPTI_SITE_TARGET }}\n          path: ${{ runner.temp }}/received-site\n\n      - name: Test received',
		'          name: common-site-build-main\n          path: ${{ runner.temp }}/received-site\n\n      - name: Test received'
	],
	[
		'missing browser proof',
		'          path: ${{ runner.temp }}/site-proof/\n',
		'          path: missing.json\n'
	],
	[
		'false stable base',
		'      BASE_PATH: ${{ fromJSON(needs.common-site-plan.outputs.site_metadata)[matrix.lot].base_path }}\n',
		"      BASE_PATH: '/dev'\n"
	]
];

/** What a changed step of the deployment must refuse: the refusal, the text, its replacement. */
const SITE_DEPLOY_REFUSALS = [
	[
		'steps.admit.outputs build_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n'
	],
	[
		'steps.admit.outputs testbuild_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ steps.admit.outputs.testbuild_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ steps.admit.outputs.testbuild_artifact_id }}\n'
	],
	[
		'needs.preflight.outputs build_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ needs.preflight.outputs.build_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ needs.preflight.outputs.build_artifact_id }}\n'
	],
	[
		'needs.preflight.outputs testbuild_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n'
	],
	['main artifact overwrites dev', '              test ! -e "$SITE/dev"\n', ''],
	[
		'missing final source freshness',
		repoPath(
			'          node "$GITHUB_WORKSPACE/{tools.ci}/release/site-deploy-admission.cjs" current "$RUNNER_TEMP/admission/site-admission.json"\n'
		),
		''
	],
	[
		'premature write permission',
		'permissions:\n  contents: read\n',
		'permissions:\n  contents: write\n'
	],
	['missing preflight edge', '    needs: [preflight]\n', '    needs: []\n'],
	['forgiven preflight', '  preflight:\n', '  preflight:\n    continue-on-error: true\n'],
	[
		'run labeled with the default branch',
		'  Deploy site (${{ github.event_name',
		'  Deploy site (main ${{ github.event_name'
	],
	[
		'receiver switched off',
		" || (github.event.workflow_run.event == 'push' && github.event.workflow_run.conclusion == 'success') }}\n",
		' && false }}\n'
	],
	[
		'receiver admits a failed main producer',
		" && github.event.workflow_run.conclusion == 'success') }}\n",
		') }}\n'
	],
	[
		"dev's runs published by the tools of main",
		'    branches: [main]\n',
		'    branches: [main, dev]\n'
	],
	[
		'publication job skipped on its own',
		'    needs: [preflight]\n',
		'    needs: [preflight]\n    if: false\n'
	],
	['domain-only changes excluded', '    branches: [main]\n', '    branches: [dev]\n'],
	['missing exact manual identity', '      run_id:\n', '      latest:\n'],
	[
		'wrong source checkout',
		'          ref: ${{ steps.admit.outputs.source_sha }}\n',
		'          ref: main\n'
	],
	[
		'wrong selected build ID',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n',
		'          artifact-ids: 1\n'
	],
	[
		'wrong selected proof ID',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n',
		'          artifact-ids: 1\n'
	],
	[
		'missing preflight verification',
		'      - name: Verify tested bytes and source\n',
		'      - name: Missing byte verification\n'
	],
	[
		'missing publication verification',
		'      - name: Verify tested bytes and source again\n',
		'      - name: Missing repeated verification\n'
	],
	[
		'root copy from source',
		'              cp -r "$SITE"/. "$GHP"/\n',
		'              cp -r build/. "$GHP"/\n'
	],
	[
		'development overwrite root',
		'              cp -r "$SITE"/. "$GHP/$DEPLOY_DIR/"\n',
		'              cp -r "$SITE"/. "$GHP"/\n'
	],
	['main erases dev', "                     ! -name 'dev' \\\n", ''],
	['missing root nojekyll', '          touch "$GHP/.nojekyll"\n', ''],
	[
		'missing copied domain check',
		repoPath('          cmp -- {site.cname} "$GHP/$DEPLOY_DIR/CNAME"\n'),
		''
	],
	['wrong commit source', 'from ${SITE_SOURCE_SHA}', 'from ${GITHUB_SHA}']
];

module.exports = { SITE_BUILD_REFUSALS, SITE_DEPLOY_REFUSALS };

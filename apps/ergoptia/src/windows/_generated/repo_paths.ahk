; _generated/repo_paths.ahk
; AUTO-GENERATED from manifest/paths.json and manifest/products.json.
; DO NOT EDIT BY HAND — run `node tools/codegen/repository/codegen-repo-paths.cjs` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Repository Paths and Product Names
; DESCRIPTION:
; Every root and anchor id of the paths manifest, repository-relative, and
; every current product name. RepoRoot() walks up from a folder to the one
; holding the manifest, so no caller counts ..\ hops.
; ==============================================================================

class RepoPaths {
	static MANIFEST_REL := "manifest/paths.json"

	static Ids := Map(
		"site", "apps/site/src/web",
		"ergoptia", "apps/ergoptia",
		"packages", "packages",
		"layouts", "packages/layout/layouts",
		"corpus", "packages/analysis/corpus",
		"site.assets", "apps/site/src/web/static",
		"site_img", "apps/site/src/web/static/img",
		"site_media", "apps/site/src/web/static/media",
		"site_documents", "apps/site/src/web/static/documents",
		"site_demo", "apps/site/src/web/static/demo",
		"tools", "tools",
		"docs", "docs",
		"github", ".github",
		"agents", ".agents",
		"lab", "apps/lab",
		"ergotype", "apps/ergotype",
		"video", "apps/video",
		"ergoptia.shared", "apps/ergoptia/src/common",
		"ergoptia.windows", "apps/ergoptia/src/windows",
		"ergoptia.macos", "apps/ergoptia/src/macos",
		"ergoptia.linux", "apps/ergoptia/src/linux",
		"ergoptia.android", "apps/ergoptia/src/android",
		"ergoptia.ios", "apps/ergoptia/src/ios",
		"ergoptia.docs", "apps/ergoptia/docs",
		"ergoptia.catalog", "apps/ergoptia/catalog/common",
		"ergoptia.schema", "apps/ergoptia/schema",
		"ergoptia.extensions", "apps/ergoptia/src/common/extensions",
		"layouts.kalamine", "packages/layout/layouts/docs/history/kalamine",
		"ai", "apps/ergoptia/src/common/ai",
		"i18n", "apps/ergoptia/src/common/core/i18n",
		"updater", "apps/ergoptia/src/common/updater",
		"ergoptia.hotstrings_catalogue", "apps/ergoptia/src/common/hotstrings/data/catalogue",
		"lab.ui", "apps/ergoptia/src/common/ui",
		"layouts.registry", "packages/layout/layouts/catalog/common",
		"layouts.web", "packages/layout/layouts/catalog/platforms/web",
		"layouts.reference", "packages/layout/layouts/_generated/reference",
		"layouts.kbdedit", "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts",
		"site.routes", "apps/site/src/web/routes",
		"site.lib", "apps/site/src/web/lib",
		"site.learn", "apps/site/src/web/content/learn",
		"site.app_html", "apps/site/src/web/app.html",
		"site.cname", "apps/site/src/web/static/CNAME",
		"site.favicon", "apps/site/src/web/static/favicon.ico",
		"tools.test", "tools/test",
		"tools.build", "tools/build",
		"tools.codegen", "tools/codegen",
		"tools.lint", "tools/lint",
		"tools.ci", "tools/ci",
		"tools.lib", "tools/lib",
		"tools.maintainer", "tools/maintainer",
		"docs.audits", "docs/audits",
		"docs.memory", "docs/memory",
		"docs.plans", "docs/plans",
		"docs.tooling", "docs/tooling",
		"github.workflows", ".github/workflows",
		"hotstrings", "packages/features/hotstrings",
		"hotstrings_web", "packages/features/hotstrings/web",
		"hotstrings.catalog", "packages/features/hotstrings/catalog",
		"actions.catalog", "packages/features/actions/catalog",
		"keyviz", "packages/layout/keyviz",
		"format", "packages/layout/format",
		"generator", "packages/layout/generator",
		"generator.kbd_dll", "packages/layout/generator/src/common/kbd-dll",
		"editor", "packages/layout/editor",
		"analyzer", "packages/analysis/analyzer",
		"metrics", "packages/services/metrics",
		"ergotype.engine", "packages/features/ergotype-engine",
		"optimizer", "packages/analysis/optimizer",
		"ai.package", "packages/services/ai",
		"updater.package", "packages/services/updater",
		"i18n.package", "packages/services/i18n",
		"corpus.common", "packages/analysis/corpus/catalog/common",
		"corpus.languages", "packages/analysis/corpus/catalog/languages",
		"ergopti.linux", "packages/layout/layouts/catalog/platforms/linux",
		"ergopti.linux.xkb_generation", "packages/layout/generator/src/linux/xkb_generation",
		"ergopti.linux.xkb_installation", "apps/ergoptia/src/linux/layouts/adapters/xkb_installation",
		"layouts.windows_installers", "packages/layout/layouts/catalog/platforms/windows",
		"layouts.macos_bundles", "packages/layout/layouts/catalog/platforms/macos/bundles",
		"layouts.macos_archive", "packages/layout/layouts/catalog/platforms/macos/archive",
		"dictionary.package", "packages/features/dictionary",
		"apps.package", "packages/features/apps",
		"clipboard.package", "packages/services/clipboard",
		"backup.package", "packages/services/backup",
		"workflows", "packages/features/workflows",
		"actions", "packages/features/actions",
		"gestures", "packages/features/gestures",
		"keyboard.package", "packages/features/keyboard",
		"shortcuts", "packages/features/shortcuts",
		"tap_hold.package", "packages/features/tap-hold"
	)

	static Products := Map(
		"reverse_dns", "fr.ergopti",
		"layout.display", "Ergopti",
		"layout.display_plus", "Ergopti+",
		"layout.slug", "ergopti",
		"layout.route", "ergopti",
		"layout.asset_stem", "Ergopti",
		"app.display", "Ergoptia",
		"app.slug", "ergoptia",
		"app.file_stem", "Ergoptia",
		"app.asset_stem", "Ergoptia",
		"app.tarball_stem", "ergoptia",
		"app.cask", "ergoptia",
		"app.route", "ergoptia",
		"app.folder", "ergoptia",
		"app.env_prefix", "ERGOPTIA",
		"lab.display", "Ergopti Lab",
		"lab.slug", "lab",
		"lab.route", "lab",
		"trainer.display", "Ergotype",
		"trainer.slug", "ergotype",
		"trainer.route", "ergotype"
	)

	; Returns the absolute folder of a root or anchor id below the repository root.
	static Abs(Id, Start := A_LineFile) {
		return RepoPaths.RepoRoot(Start) "\" StrReplace(RepoPaths.Ids[Id], "/", "\")
	}

	; Returns the first folder at or above Start holding the paths manifest.
	static RepoRoot(Start := A_LineFile) {
		Dir := Start
		if !InStr(FileExist(Dir), "D")
			SplitPath(Dir, , &Dir)
		loop {
			if FileExist(Dir "\" StrReplace(RepoPaths.MANIFEST_REL, "/", "\"))
				return Dir
			SplitPath(Dir, , &Parent)
			if (Parent = Dir || Parent = "")
				throw Error("No " RepoPaths.MANIFEST_REL " above " Start)
			Dir := Parent
		}
	}
}

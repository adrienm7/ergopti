; _generated/repo_paths.ahk
; AUTO-GENERATED from manifest/paths.json and manifest/products.json.
; DO NOT EDIT BY HAND — run `node tools/codegen/codegen-repo-paths.cjs` to refresh.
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
		"site_static", "static",
		"ergopti", "static/ergopti",
		"ergoptia", "static/ergopti_plus",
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
		"ergoptia.shared", "static/ergopti_plus/_shared",
		"ergoptia.windows", "static/ergopti_plus/windows",
		"ergoptia.macos", "static/ergopti_plus/macos",
		"ergoptia.linux", "static/ergopti_plus/linux",
		"ergoptia.docs", "static/ergopti_plus/docs",
		"ergoptia.extensions", "static/ergopti_plus/extensions",
		"ergoptia.old", "static/ergopti_plus/old",
		"ai", "static/ergopti_plus/_shared/ai",
		"i18n", "static/ergopti_plus/_shared/core/i18n",
		"updater", "static/ergopti_plus/_shared/updater",
		"ergoptia.hotstrings_catalogue", "static/ergopti_plus/_shared/hotstrings/data/catalogue",
		"lab.ui", "static/ergopti_plus/_shared/ui",
		"layouts.registry", "packages/layout/layouts/catalog/common",
		"layouts.web", "packages/layout/layouts/catalog/platforms/web",
		"layouts.kbdedit", "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts",
		"site.routes", "apps/site/src/web/routes",
		"site.lib", "apps/site/src/web/lib",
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
		"hotstrings_web", "packages/features/hotstrings-web",
		"hotstrings", "packages/features/hotstrings",
		"hotstrings.catalog", "packages/features/hotstrings/catalog",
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
		"ergopti.linux", "static/ergopti/linux",
		"layouts.windows_installers", "packages/layout/layouts/catalog/platforms/windows",
		"layouts.macos_bundles", "packages/layout/layouts/catalog/platforms/macos/bundles",
		"layouts.macos_archive", "packages/layout/layouts/catalog/platforms/macos/archive"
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

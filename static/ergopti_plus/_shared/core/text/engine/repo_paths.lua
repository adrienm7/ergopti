--- _shared/core/text/engine/repo_paths.lua
--- AUTO-GENERATED from manifest/paths.json and manifest/products.json.
--- DO NOT EDIT BY HAND — run `node tools/codegen/codegen-repo-paths.cjs` to refresh.

--- ==============================================================================
--- DATA: Repository Paths and Product Names
--- DESCRIPTION:
--- Every root and anchor id of the paths manifest, repository-relative, and
--- every current product name. Source runs and test runners build repository
--- paths from here instead of counting ../ hops.
--- ==============================================================================

return {
	manifest_rel = "manifest/paths.json",
	ids = {
		["site"] = "src/site",
		["site_static"] = "static",
		["ergopti"] = "static/ergopti",
		["ergoptia"] = "static/ergopti_plus",
		["layouts"] = "static/layouts",
		["corpus"] = "src/shared/corpus",
		["benchmarks"] = "static/benchmarks",
		["site.assets"] = "src/site/static",
		["site_img"] = "src/site/static/img",
		["site_media"] = "src/site/static/media",
		["site_documents"] = "src/site/static/documents",
		["site_demo"] = "src/site/static/demo",
		["tools"] = "tools",
		["docs"] = "docs",
		["github"] = ".github",
		["agents"] = ".agents",
		["packages"] = "packages",
		["video"] = "video",
		["ergoptia.shared"] = "static/ergopti_plus/_shared",
		["ergoptia.windows"] = "static/ergopti_plus/windows",
		["ergoptia.macos"] = "static/ergopti_plus/macos",
		["ergoptia.linux"] = "static/ergopti_plus/linux",
		["ergoptia.docs"] = "static/ergopti_plus/docs",
		["ergoptia.extensions"] = "static/ergopti_plus/extensions",
		["ergoptia.old"] = "static/ergopti_plus/old",
		["ergoptia.hotstrings_catalogue"] = "static/ergopti_plus/_shared/hotstrings/data/catalogue",
		["lab.ui"] = "static/ergopti_plus/_shared/ui",
		["layouts.registry"] = "src/shared/layouts/registry",
		["site.routes"] = "src/site/routes",
		["site.lib"] = "src/site/lib",
		["site.app_html"] = "src/site/app.html",
		["site.cname"] = "src/site/static/CNAME",
		["site.favicon"] = "src/site/static/favicon.ico",
		["tools.test"] = "tools/test",
		["tools.build"] = "tools/build",
		["tools.codegen"] = "tools/codegen",
		["tools.lint"] = "tools/lint",
		["tools.ci"] = "tools/ci",
		["tools.lib"] = "tools/lib",
		["tools.maintainer"] = "tools/maintainer",
		["docs.audits"] = "docs/audits",
		["docs.memory"] = "docs/memory",
		["docs.plans"] = "docs/plans",
		["docs.tooling"] = "docs/tooling",
		["github.workflows"] = ".github/workflows",
		["hotstrings_web"] = "packages/hotstrings-web",
		["ergopti.linux"] = "static/ergopti/linux",
	},
	products = {
		["reverse_dns"] = "fr.ergopti",
		["layout.display"] = "Ergopti",
		["layout.display_plus"] = "Ergopti+",
		["layout.slug"] = "ergopti",
		["layout.route"] = "ergopti",
		["layout.asset_stem"] = "Ergopti",
		["app.display"] = "Ergoptia",
		["app.slug"] = "ergoptia",
		["app.file_stem"] = "Ergoptia",
		["app.asset_stem"] = "Ergoptia",
		["app.tarball_stem"] = "ergoptia",
		["app.cask"] = "ergoptia",
		["app.route"] = "ergoptia",
		["app.folder"] = "ergoptia",
		["app.env_prefix"] = "ERGOPTIA",
		["lab.display"] = "Ergopti Lab",
		["lab.slug"] = "lab",
		["lab.route"] = "lab",
	},
}

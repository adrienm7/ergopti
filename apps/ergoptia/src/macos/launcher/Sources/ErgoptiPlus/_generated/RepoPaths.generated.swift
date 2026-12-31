// apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/_generated/RepoPaths.generated.swift
// AUTO-GENERATED from manifest/paths.json.
// DO NOT EDIT BY HAND — run `node tools/codegen/repository/codegen-embedded-paths.cjs` to refresh.

#if DEBUG
	import Foundation
#endif

/// Every root and anchor of the paths manifest, relative to the repository.
/// The application bundle keeps the same folders below its resources.
enum RepoPaths {
	static let manifest = "manifest/paths.json"

	static let site = "apps/site/src/web"
	static let ergoptia = "apps/ergoptia"
	static let packages = "packages"
	static let layouts = "packages/layout/layouts"
	static let corpus = "packages/analysis/corpus"
	static let siteAssets = "apps/site/src/web/static"
	static let siteImg = "apps/site/src/web/static/img"
	static let siteMedia = "apps/site/src/web/static/media"
	static let siteDocuments = "apps/site/src/web/static/documents"
	static let siteDemo = "apps/site/src/web/static/demo"
	static let tools = "tools"
	static let docs = "docs"
	static let github = ".github"
	static let agents = ".agents"
	static let lab = "apps/lab"
	static let ergotype = "apps/ergotype"
	static let video = "apps/video"
	static let ergoptiaShared = "apps/ergoptia/src/common"
	static let ergoptiaWindows = "apps/ergoptia/src/windows"
	static let ergoptiaMacos = "apps/ergoptia/src/macos"
	static let ergoptiaLinux = "apps/ergoptia/src/linux"
	static let ergoptiaAndroid = "apps/ergoptia/src/android"
	static let ergoptiaIos = "apps/ergoptia/src/ios"
	static let ergoptiaDocs = "apps/ergoptia/docs"
	static let ergoptiaCatalog = "apps/ergoptia/catalog/common"
	static let ergoptiaSchema = "apps/ergoptia/schema"
	static let ergoptiaExtensions = "apps/ergoptia/src/common/extensions"
	static let layoutsKalamine = "packages/layout/layouts/docs/history/kalamine"
	static let ai = "apps/ergoptia/src/common/ai"
	static let i18n = "apps/ergoptia/src/common/core/i18n"
	static let updater = "apps/ergoptia/src/common/updater"
	static let ergoptiaHotstringsCatalogue = "apps/ergoptia/src/common/hotstrings/data/catalogue"
	static let labUi = "apps/ergoptia/src/common/ui"
	static let layoutsRegistry = "packages/layout/layouts/catalog/common"
	static let layoutsWeb = "packages/layout/layouts/catalog/platforms/web"
	static let layoutsReference = "packages/layout/layouts/_generated/reference"
	static let layoutsKbdedit = "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts"
	static let siteRoutes = "apps/site/src/web/routes"
	static let siteLib = "apps/site/src/web/lib"
	static let siteLearn = "apps/site/src/web/content/learn"
	static let siteAppHtml = "apps/site/src/web/app.html"
	static let siteCname = "apps/site/src/web/static/CNAME"
	static let siteFavicon = "apps/site/src/web/static/favicon.ico"
	static let toolsTest = "tools/test"
	static let toolsBuild = "tools/build"
	static let toolsCodegen = "tools/codegen"
	static let toolsLint = "tools/lint"
	static let toolsCi = "tools/ci"
	static let toolsLib = "tools/lib"
	static let toolsMaintainer = "tools/maintainer"
	static let docsAudits = "docs/audits"
	static let docsMemory = "docs/memory"
	static let docsPlans = "docs/plans"
	static let docsTooling = "docs/tooling"
	static let githubWorkflows = ".github/workflows"
	static let hotstrings = "packages/features/hotstrings"
	static let hotstringsWeb = "packages/features/hotstrings/web"
	static let hotstringsCatalog = "packages/features/hotstrings/catalog"
	static let actionsCatalog = "packages/features/actions/catalog"
	static let keyviz = "packages/layout/keyviz"
	static let format = "packages/layout/format"
	static let generator = "packages/layout/generator"
	static let generatorKbdDll = "packages/layout/generator/src/common/kbd-dll"
	static let editor = "packages/layout/editor"
	static let analyzer = "packages/analysis/analyzer"
	static let metrics = "packages/services/metrics"
	static let ergotypeEngine = "packages/features/ergotype-engine"
	static let optimizer = "packages/analysis/optimizer"
	static let aiPackage = "packages/services/ai"
	static let updaterPackage = "packages/services/updater"
	static let i18nPackage = "packages/services/i18n"
	static let corpusCommon = "packages/analysis/corpus/catalog/common"
	static let corpusLanguages = "packages/analysis/corpus/catalog/languages"
	static let ergoptiLinux = "packages/layout/layouts/catalog/platforms/linux"
	static let ergoptiLinuxXkbGeneration = "packages/layout/generator/src/linux/xkb_generation"
	static let ergoptiLinuxXkbInstallation = "apps/ergoptia/src/linux/layouts/adapters/xkb_installation"
	static let layoutsWindowsInstallers = "packages/layout/layouts/catalog/platforms/windows"
	static let layoutsMacosBundles = "packages/layout/layouts/catalog/platforms/macos/bundles"
	static let layoutsMacosArchive = "packages/layout/layouts/catalog/platforms/macos/archive"
	static let dictionaryPackage = "packages/features/dictionary"
	static let appsPackage = "packages/features/apps"
	static let clipboardPackage = "packages/services/clipboard"
	static let backupPackage = "packages/services/backup"
	static let workflows = "packages/features/workflows"
	static let actions = "packages/features/actions"
	static let gestures = "packages/features/gestures"
	static let keyboardPackage = "packages/features/keyboard"
	static let shortcuts = "packages/features/shortcuts"
	static let tapHoldPackage = "packages/features/tap-hold"

	#if DEBUG
		/// The first folder at or above a file of the checkout that holds the manifest.
		static func root(above file: String = #filePath) -> URL? {
			var folder = URL(fileURLWithPath: file)
			while folder.path != "/" {
				if FileManager.default.fileExists(atPath: folder.appendingPathComponent(manifest).path) {
					return folder
				}
				folder.deleteLastPathComponent()
			}
			return nil
		}
	#endif
}

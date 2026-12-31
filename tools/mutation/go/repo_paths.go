// tools/mutation/go/repo_paths.go
// AUTO-GENERATED from manifest/paths.json.
// DO NOT EDIT BY HAND — run `node tools/codegen/repository/codegen-embedded-paths.cjs` to refresh.

package main

import (
	"fmt"
	"os"
	"path/filepath"
)

const pathsManifest = "manifest/paths.json"

// Every root and anchor of the paths manifest, relative to the repository.
const (
	pathSite                        = "apps/site/src/web"
	pathErgoptia                    = "apps/ergoptia"
	pathPackages                    = "packages"
	pathLayouts                     = "packages/layout/layouts"
	pathCorpus                      = "packages/analysis/corpus"
	pathSiteAssets                  = "apps/site/src/web/static"
	pathSiteImg                     = "apps/site/src/web/static/img"
	pathSiteMedia                   = "apps/site/src/web/static/media"
	pathSiteDocuments               = "apps/site/src/web/static/documents"
	pathSiteDemo                    = "apps/site/src/web/static/demo"
	pathTools                       = "tools"
	pathDocs                        = "docs"
	pathGithub                      = ".github"
	pathAgents                      = ".agents"
	pathLab                         = "apps/lab"
	pathErgotype                    = "apps/ergotype"
	pathVideo                       = "apps/video"
	pathErgoptiaShared              = "apps/ergoptia/src/common"
	pathErgoptiaWindows             = "apps/ergoptia/src/windows"
	pathErgoptiaMacos               = "apps/ergoptia/src/macos"
	pathErgoptiaLinux               = "apps/ergoptia/src/linux"
	pathErgoptiaAndroid             = "apps/ergoptia/src/android"
	pathErgoptiaIos                 = "apps/ergoptia/src/ios"
	pathErgoptiaDocs                = "apps/ergoptia/docs"
	pathErgoptiaCatalog             = "apps/ergoptia/catalog/common"
	pathErgoptiaSchema              = "apps/ergoptia/schema"
	pathErgoptiaExtensions          = "apps/ergoptia/src/common/extensions"
	pathLayoutsKalamine             = "packages/layout/layouts/docs/history/kalamine"
	pathAi                          = "apps/ergoptia/src/common/ai"
	pathI18n                        = "apps/ergoptia/src/common/core/i18n"
	pathUpdater                     = "apps/ergoptia/src/common/updater"
	pathErgoptiaHotstringsCatalogue = "apps/ergoptia/src/common/hotstrings/data/catalogue"
	pathLabUi                       = "apps/ergoptia/src/common/ui"
	pathLayoutsRegistry             = "packages/layout/layouts/catalog/common"
	pathLayoutsWeb                  = "packages/layout/layouts/catalog/platforms/web"
	pathLayoutsReference            = "packages/layout/layouts/_generated/reference"
	pathLayoutsKbdedit              = "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts"
	pathSiteRoutes                  = "apps/site/src/web/routes"
	pathSiteLib                     = "apps/site/src/web/lib"
	pathSiteLearn                   = "apps/site/src/web/content/learn"
	pathSiteAppHtml                 = "apps/site/src/web/app.html"
	pathSiteCname                   = "apps/site/src/web/static/CNAME"
	pathSiteFavicon                 = "apps/site/src/web/static/favicon.ico"
	pathToolsTest                   = "tools/test"
	pathToolsBuild                  = "tools/build"
	pathToolsCodegen                = "tools/codegen"
	pathToolsLint                   = "tools/lint"
	pathToolsCi                     = "tools/ci"
	pathToolsLib                    = "tools/lib"
	pathToolsMaintainer             = "tools/maintainer"
	pathDocsAudits                  = "docs/audits"
	pathDocsMemory                  = "docs/memory"
	pathDocsPlans                   = "docs/plans"
	pathDocsTooling                 = "docs/tooling"
	pathGithubWorkflows             = ".github/workflows"
	pathHotstrings                  = "packages/features/hotstrings"
	pathHotstringsWeb               = "packages/features/hotstrings/web"
	pathHotstringsCatalog           = "packages/features/hotstrings/catalog"
	pathActionsCatalog              = "packages/features/actions/catalog"
	pathKeyviz                      = "packages/layout/keyviz"
	pathFormat                      = "packages/layout/format"
	pathGenerator                   = "packages/layout/generator"
	pathGeneratorKbdDll             = "packages/layout/generator/src/common/kbd-dll"
	pathEditor                      = "packages/layout/editor"
	pathAnalyzer                    = "packages/analysis/analyzer"
	pathMetrics                     = "packages/services/metrics"
	pathErgotypeEngine              = "packages/features/ergotype-engine"
	pathOptimizer                   = "packages/analysis/optimizer"
	pathAiPackage                   = "packages/services/ai"
	pathUpdaterPackage              = "packages/services/updater"
	pathI18nPackage                 = "packages/services/i18n"
	pathCorpusCommon                = "packages/analysis/corpus/catalog/common"
	pathCorpusLanguages             = "packages/analysis/corpus/catalog/languages"
	pathErgoptiLinux                = "packages/layout/layouts/catalog/platforms/linux"
	pathErgoptiLinuxXkbGeneration   = "packages/layout/generator/src/linux/xkb_generation"
	pathErgoptiLinuxXkbInstallation = "apps/ergoptia/src/linux/layouts/adapters/xkb_installation"
	pathLayoutsWindowsInstallers    = "packages/layout/layouts/catalog/platforms/windows"
	pathLayoutsMacosBundles         = "packages/layout/layouts/catalog/platforms/macos/bundles"
	pathLayoutsMacosArchive         = "packages/layout/layouts/catalog/platforms/macos/archive"
	pathDictionaryPackage           = "packages/features/dictionary"
	pathAppsPackage                 = "packages/features/apps"
	pathClipboardPackage            = "packages/services/clipboard"
	pathBackupPackage               = "packages/services/backup"
	pathWorkflows                   = "packages/features/workflows"
	pathActions                     = "packages/features/actions"
	pathGestures                    = "packages/features/gestures"
	pathKeyboardPackage             = "packages/features/keyboard"
	pathShortcuts                   = "packages/features/shortcuts"
	pathTapHoldPackage              = "packages/features/tap-hold"
)

// repositoryRoot is the first folder at or above start that holds the manifest.
func repositoryRoot(start string) (string, error) {
	folder, err := filepath.Abs(start)
	if err != nil {
		return "", err
	}
	for {
		if _, err := os.Stat(filepath.Join(folder, filepath.FromSlash(pathsManifest))); err == nil {
			return folder, nil
		}
		parent := filepath.Dir(folder)
		if parent == folder {
			return "", fmt.Errorf("no %s above %s", pathsManifest, start)
		}
		folder = parent
	}
}

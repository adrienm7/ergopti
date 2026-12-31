// apps/ergoptia/src/android/tests/_generated/RepoPaths.java
// AUTO-GENERATED from manifest/paths.json.
// DO NOT EDIT BY HAND — run `node tools/codegen/repository/codegen-embedded-paths.cjs` to refresh.

package keyboard;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/** Every root and anchor of the paths manifest, relative to the repository. */
final class RepoPaths {

	static final String MANIFEST = "manifest/paths.json";

	static final String SITE = "apps/site/src/web";
	static final String ERGOPTIA = "apps/ergoptia";
	static final String PACKAGES = "packages";
	static final String LAYOUTS = "packages/layout/layouts";
	static final String CORPUS = "packages/analysis/corpus";
	static final String SITE_ASSETS = "apps/site/src/web/static";
	static final String SITE_IMG = "apps/site/src/web/static/img";
	static final String SITE_MEDIA = "apps/site/src/web/static/media";
	static final String SITE_DOCUMENTS = "apps/site/src/web/static/documents";
	static final String SITE_DEMO = "apps/site/src/web/static/demo";
	static final String TOOLS = "tools";
	static final String DOCS = "docs";
	static final String GITHUB = ".github";
	static final String AGENTS = ".agents";
	static final String LAB = "apps/lab";
	static final String ERGOTYPE = "apps/ergotype";
	static final String VIDEO = "apps/video";
	static final String ERGOPTIA_SHARED = "apps/ergoptia/src/common";
	static final String ERGOPTIA_WINDOWS = "apps/ergoptia/src/windows";
	static final String ERGOPTIA_MACOS = "apps/ergoptia/src/macos";
	static final String ERGOPTIA_LINUX = "apps/ergoptia/src/linux";
	static final String ERGOPTIA_ANDROID = "apps/ergoptia/src/android";
	static final String ERGOPTIA_IOS = "apps/ergoptia/src/ios";
	static final String ERGOPTIA_DOCS = "apps/ergoptia/docs";
	static final String ERGOPTIA_CATALOG = "apps/ergoptia/catalog/common";
	static final String ERGOPTIA_SCHEMA = "apps/ergoptia/schema";
	static final String ERGOPTIA_EXTENSIONS = "apps/ergoptia/src/common/extensions";
	static final String LAYOUTS_KALAMINE = "packages/layout/layouts/docs/history/kalamine";
	static final String AI = "apps/ergoptia/src/common/ai";
	static final String I18N = "apps/ergoptia/src/common/core/i18n";
	static final String UPDATER = "apps/ergoptia/src/common/updater";
	static final String ERGOPTIA_HOTSTRINGS_CATALOGUE = "apps/ergoptia/src/common/hotstrings/data/catalogue";
	static final String LAB_UI = "apps/ergoptia/src/common/ui";
	static final String LAYOUTS_REGISTRY = "packages/layout/layouts/catalog/common";
	static final String LAYOUTS_WEB = "packages/layout/layouts/catalog/platforms/web";
	static final String LAYOUTS_REFERENCE = "packages/layout/layouts/_generated/reference";
	static final String LAYOUTS_KBDEDIT = "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts";
	static final String SITE_ROUTES = "apps/site/src/web/routes";
	static final String SITE_LIB = "apps/site/src/web/lib";
	static final String SITE_LEARN = "apps/site/src/web/content/learn";
	static final String SITE_APP_HTML = "apps/site/src/web/app.html";
	static final String SITE_CNAME = "apps/site/src/web/static/CNAME";
	static final String SITE_FAVICON = "apps/site/src/web/static/favicon.ico";
	static final String TOOLS_TEST = "tools/test";
	static final String TOOLS_BUILD = "tools/build";
	static final String TOOLS_CODEGEN = "tools/codegen";
	static final String TOOLS_LINT = "tools/lint";
	static final String TOOLS_CI = "tools/ci";
	static final String TOOLS_LIB = "tools/lib";
	static final String TOOLS_MAINTAINER = "tools/maintainer";
	static final String DOCS_AUDITS = "docs/audits";
	static final String DOCS_MEMORY = "docs/memory";
	static final String DOCS_PLANS = "docs/plans";
	static final String DOCS_TOOLING = "docs/tooling";
	static final String GITHUB_WORKFLOWS = ".github/workflows";
	static final String HOTSTRINGS = "packages/features/hotstrings";
	static final String HOTSTRINGS_WEB = "packages/features/hotstrings/web";
	static final String HOTSTRINGS_CATALOG = "packages/features/hotstrings/catalog";
	static final String ACTIONS_CATALOG = "packages/features/actions/catalog";
	static final String KEYVIZ = "packages/layout/keyviz";
	static final String FORMAT = "packages/layout/format";
	static final String GENERATOR = "packages/layout/generator";
	static final String GENERATOR_KBD_DLL = "packages/layout/generator/src/common/kbd-dll";
	static final String EDITOR = "packages/layout/editor";
	static final String ANALYZER = "packages/analysis/analyzer";
	static final String METRICS = "packages/services/metrics";
	static final String ERGOTYPE_ENGINE = "packages/features/ergotype-engine";
	static final String OPTIMIZER = "packages/analysis/optimizer";
	static final String AI_PACKAGE = "packages/services/ai";
	static final String UPDATER_PACKAGE = "packages/services/updater";
	static final String I18N_PACKAGE = "packages/services/i18n";
	static final String CORPUS_COMMON = "packages/analysis/corpus/catalog/common";
	static final String CORPUS_LANGUAGES = "packages/analysis/corpus/catalog/languages";
	static final String ERGOPTI_LINUX = "packages/layout/layouts/catalog/platforms/linux";
	static final String ERGOPTI_LINUX_XKB_GENERATION = "packages/layout/generator/src/linux/xkb_generation";
	static final String ERGOPTI_LINUX_XKB_INSTALLATION = "apps/ergoptia/src/linux/layouts/adapters/xkb_installation";
	static final String LAYOUTS_WINDOWS_INSTALLERS = "packages/layout/layouts/catalog/platforms/windows";
	static final String LAYOUTS_MACOS_BUNDLES = "packages/layout/layouts/catalog/platforms/macos/bundles";
	static final String LAYOUTS_MACOS_ARCHIVE = "packages/layout/layouts/catalog/platforms/macos/archive";
	static final String DICTIONARY_PACKAGE = "packages/features/dictionary";
	static final String APPS_PACKAGE = "packages/features/apps";
	static final String CLIPBOARD_PACKAGE = "packages/services/clipboard";
	static final String BACKUP_PACKAGE = "packages/services/backup";
	static final String WORKFLOWS = "packages/features/workflows";
	static final String ACTIONS = "packages/features/actions";
	static final String GESTURES = "packages/features/gestures";
	static final String KEYBOARD_PACKAGE = "packages/features/keyboard";
	static final String SHORTCUTS = "packages/features/shortcuts";
	static final String TAP_HOLD_PACKAGE = "packages/features/tap-hold";

	private RepoPaths() {}

	/** The first folder at or above the working folder that holds the manifest. */
	static Path root() {
		return root(Paths.get(""));
	}

	/** The first folder at or above another that holds the manifest. */
	static Path root(Path start) {
		for (Path folder = start.toAbsolutePath(); folder != null; folder = folder.getParent()) {
			if (Files.isRegularFile(folder.resolve(MANIFEST))) return folder;
		}
		throw new IllegalStateException("no " + MANIFEST + " above " + start.toAbsolutePath());
	}
}

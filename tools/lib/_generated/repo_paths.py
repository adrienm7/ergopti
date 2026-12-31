# tools/lib/_generated/repo_paths.py
# AUTO-GENERATED from manifest/paths.json and manifest/products.json.
# DO NOT EDIT BY HAND — run `node tools/codegen/repository/codegen-repo-paths.cjs` to refresh.
"""Repository paths and product names for the Python tools.

IDS maps every root and anchor id to its repository-relative POSIX path;
PRODUCTS maps "product.field" to the current product name. repo_root() walks
up from a start folder to the one holding the paths manifest.
"""

from __future__ import annotations

import re
from pathlib import Path

MANIFEST_REL = "manifest/paths.json"

IDS = {
    "site": "apps/site/src/web",
    "ergoptia": "apps/ergoptia",
    "packages": "packages",
    "layouts": "packages/layout/layouts",
    "corpus": "packages/analysis/corpus",
    "site.assets": "apps/site/src/web/static",
    "site_img": "apps/site/src/web/static/img",
    "site_media": "apps/site/src/web/static/media",
    "site_documents": "apps/site/src/web/static/documents",
    "site_demo": "apps/site/src/web/static/demo",
    "tools": "tools",
    "docs": "docs",
    "github": ".github",
    "agents": ".agents",
    "lab": "apps/lab",
    "ergotype": "apps/ergotype",
    "video": "apps/video",
    "ergoptia.shared": "apps/ergoptia/src/common",
    "ergoptia.windows": "apps/ergoptia/src/windows",
    "ergoptia.macos": "apps/ergoptia/src/macos",
    "ergoptia.linux": "apps/ergoptia/src/linux",
    "ergoptia.android": "apps/ergoptia/src/android",
    "ergoptia.ios": "apps/ergoptia/src/ios",
    "ergoptia.docs": "apps/ergoptia/docs",
    "ergoptia.catalog": "apps/ergoptia/catalog/common",
    "ergoptia.schema": "apps/ergoptia/schema",
    "ergoptia.extensions": "apps/ergoptia/src/common/extensions",
    "layouts.kalamine": "packages/layout/layouts/docs/history/kalamine",
    "ai": "apps/ergoptia/src/common/ai",
    "i18n": "apps/ergoptia/src/common/core/i18n",
    "updater": "apps/ergoptia/src/common/updater",
    "ergoptia.hotstrings_catalogue": "apps/ergoptia/src/common/hotstrings/data/catalogue",
    "lab.ui": "apps/ergoptia/src/common/ui",
    "layouts.registry": "packages/layout/layouts/catalog/common",
    "layouts.web": "packages/layout/layouts/catalog/platforms/web",
    "layouts.reference": "packages/layout/layouts/_generated/reference",
    "layouts.kbdedit": "packages/layout/layouts/catalog/platforms/macos/raw_kbdedit_keylayouts",
    "site.routes": "apps/site/src/web/routes",
    "site.lib": "apps/site/src/web/lib",
    "site.learn": "apps/site/src/web/content/learn",
    "site.app_html": "apps/site/src/web/app.html",
    "site.cname": "apps/site/src/web/static/CNAME",
    "site.favicon": "apps/site/src/web/static/favicon.ico",
    "tools.test": "tools/test",
    "tools.build": "tools/build",
    "tools.codegen": "tools/codegen",
    "tools.lint": "tools/lint",
    "tools.ci": "tools/ci",
    "tools.lib": "tools/lib",
    "tools.maintainer": "tools/maintainer",
    "docs.audits": "docs/audits",
    "docs.memory": "docs/memory",
    "docs.plans": "docs/plans",
    "docs.tooling": "docs/tooling",
    "github.workflows": ".github/workflows",
    "hotstrings": "packages/features/hotstrings",
    "hotstrings_web": "packages/features/hotstrings/web",
    "hotstrings.catalog": "packages/features/hotstrings/catalog",
    "actions.catalog": "packages/features/actions/catalog",
    "keyviz": "packages/layout/keyviz",
    "format": "packages/layout/format",
    "generator": "packages/layout/generator",
    "generator.kbd_dll": "packages/layout/generator/src/common/kbd-dll",
    "editor": "packages/layout/editor",
    "analyzer": "packages/analysis/analyzer",
    "metrics": "packages/services/metrics",
    "ergotype.engine": "packages/features/ergotype-engine",
    "optimizer": "packages/analysis/optimizer",
    "ai.package": "packages/services/ai",
    "updater.package": "packages/services/updater",
    "i18n.package": "packages/services/i18n",
    "corpus.common": "packages/analysis/corpus/catalog/common",
    "corpus.languages": "packages/analysis/corpus/catalog/languages",
    "ergopti.linux": "packages/layout/layouts/catalog/platforms/linux",
    "ergopti.linux.xkb_generation": "packages/layout/generator/src/linux/xkb_generation",
    "ergopti.linux.xkb_installation": "apps/ergoptia/src/linux/layouts/adapters/xkb_installation",
    "layouts.windows_installers": "packages/layout/layouts/catalog/platforms/windows",
    "layouts.macos_bundles": "packages/layout/layouts/catalog/platforms/macos/bundles",
    "layouts.macos_archive": "packages/layout/layouts/catalog/platforms/macos/archive",
    "dictionary.package": "packages/features/dictionary",
    "apps.package": "packages/features/apps",
    "clipboard.package": "packages/services/clipboard",
    "backup.package": "packages/services/backup",
    "workflows": "packages/features/workflows",
    "actions": "packages/features/actions",
    "gestures": "packages/features/gestures",
    "keyboard.package": "packages/features/keyboard",
    "shortcuts": "packages/features/shortcuts",
    "tap_hold.package": "packages/features/tap-hold",
}

PRODUCTS = {
    "reverse_dns": "fr.ergopti",
    "layout.display": "Ergopti",
    "layout.display_plus": "Ergopti+",
    "layout.slug": "ergopti",
    "layout.route": "ergopti",
    "layout.asset_stem": "Ergopti",
    "app.display": "Ergoptia",
    "app.slug": "ergoptia",
    "app.file_stem": "Ergoptia",
    "app.asset_stem": "Ergoptia",
    "app.tarball_stem": "ergoptia",
    "app.cask": "ergoptia",
    "app.route": "ergoptia",
    "app.folder": "ergoptia",
    "app.env_prefix": "ERGOPTIA",
    "lab.display": "Ergopti Lab",
    "lab.slug": "lab",
    "lab.route": "lab",
    "trainer.display": "Ergotype",
    "trainer.slug": "ergotype",
    "trainer.route": "ergotype",
}


def repo_root(start: Path | None = None) -> Path:
    """Returns the first folder at or above start holding the paths manifest.

    Args:
            start: Folder to start from; defaults to this file's folder.

    Returns:
            Absolute repository root.
    """
    folder = (start or Path(__file__)).resolve()
    for candidate in (folder, *folder.parents):
        if (candidate / MANIFEST_REL).is_file():
            return candidate
    raise FileNotFoundError(f"No {MANIFEST_REL} above {folder}")


# An id a text starts with, or one that a folder follows further on.
DATA_PATH = re.compile(r"^\{[a-z][\w.]*\}(?=/|$)|\{[a-z][\w.]*\}(?=/)")


def rel(path_id: str, *parts: str) -> str:
    """Returns the repository-relative POSIX path of a root or anchor.

    Args:
            path_id: Root or anchor id, e.g. "ergoptia.windows".
            *parts: Segments below it.

    Returns:
            Repository-relative path.
    """
    return "/".join((IDS[path_id], *parts))


def expand(text: str) -> str:
    """Returns a path written from an id, as data files hold it, as a real one.

    Args:
            text: e.g. "{ergoptia.windows}/tests"; a text with no id stays.

    Returns:
            Repository-relative path.
    """
    return re.sub(r"^\{([a-z][\w.]*)\}(?=/|$)", lambda found: IDS[found[1]], text)


def expand_data(value: object) -> object:
    """Expands the ids of a data document, in every text and every key.

    An unknown id is refused; a pattern such as a{2} or a {word} alone in a
    sentence is no path.

    Args:
            value: A parsed JSON document.

    Returns:
            The same document with its paths.
    """
    if isinstance(value, str):
        return DATA_PATH.sub(lambda found: IDS[found[0][1:-1]], value)
    if isinstance(value, list):
        return [expand_data(each) for each in value]
    if isinstance(value, dict):
        return {expand_data(key): expand_data(each) for key, each in value.items()}
    return value

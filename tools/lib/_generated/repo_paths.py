# tools/lib/_generated/repo_paths.py
# AUTO-GENERATED from manifest/paths.json and manifest/products.json.
# DO NOT EDIT BY HAND — run `node tools/codegen/codegen-repo-paths.cjs` to refresh.
"""Repository paths and product names for the Python tools.

IDS maps every root and anchor id to its repository-relative POSIX path;
PRODUCTS maps "product.field" to the current product name. repo_root() walks
up from a start folder to the one holding the paths manifest.
"""

from __future__ import annotations

from pathlib import Path

MANIFEST_REL = "manifest/paths.json"

IDS = {
    "site": "src",
    "site_static": "static",
    "ergopti": "static/ergopti",
    "ergoptia": "static/ergopti_plus",
    "layouts": "static/layouts",
    "corpus": "static/corpus",
    "benchmarks": "static/benchmarks",
    "site_img": "static/img",
    "site_media": "static/media",
    "site_documents": "static/documents",
    "site_demo": "static/demo",
    "tools": "tools",
    "docs": "docs",
    "github": ".github",
    "agents": ".agents",
    "packages": "packages",
    "video": "video",
    "ergoptia.shared": "static/ergopti_plus/_shared",
    "ergoptia.windows": "static/ergopti_plus/windows",
    "ergoptia.macos": "static/ergopti_plus/macos",
    "ergoptia.linux": "static/ergopti_plus/linux",
    "ergoptia.docs": "static/ergopti_plus/docs",
    "ergoptia.extensions": "static/ergopti_plus/extensions",
    "ergoptia.old": "static/ergopti_plus/old",
    "ergoptia.hotstrings_catalogue": "static/ergopti_plus/_shared/hotstrings/data/catalogue",
    "lab.ui": "static/ergopti_plus/_shared/ui",
    "layouts.registry": "static/layouts/registry",
    "site.routes": "src/routes",
    "site.lib": "src/lib",
    "site.app_html": "src/app.html",
    "site.cname": "static/CNAME",
    "site.favicon": "static/favicon.ico",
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
    "hotstrings_web": "packages/hotstrings-web",
}

PRODUCTS = {
    "reverse_dns": "com.ergoptiplus",
    "layout.display": "Ergopti",
    "layout.display_plus": "Ergopti+",
    "layout.slug": "ergopti",
    "layout.route": "ergopti",
    "layout.asset_stem": "Ergopti",
    "app.display": "Ergopti+",
    "app.slug": "ergoptiplus",
    "app.file_stem": "ErgoptiPlus",
    "app.asset_stem": "ErgoptiPlus",
    "app.tarball_stem": "ergopti-plus",
    "app.cask": "ergoptiplus",
    "app.route": "ergopti-plus",
    "app.folder": "ergopti_plus",
    "app.env_prefix": "ERGOPTI_PLUS",
    "lab.display": "Ergopti Studio",
    "lab.slug": "studio",
    "lab.route": "studio",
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


def rel(path_id: str, *parts: str) -> str:
    """Returns the repository-relative POSIX path of a root or anchor.

    Args:
            path_id: Root or anchor id, e.g. "ergoptia.windows".
            *parts: Segments below it.

    Returns:
            Repository-relative path.
    """
    return "/".join((IDS[path_id], *parts))

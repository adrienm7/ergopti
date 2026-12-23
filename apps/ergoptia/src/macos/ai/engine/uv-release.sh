#!/bin/bash
# ai/engine/uv-release.sh

# ============================================================================
# MODULE: Pinned uv Release
# DESCRIPTION:
# Single source for the uv that ensure-mlx-deps.sh installs when no native uv
# is found: the official native macOS wheel of this exact version on PyPI
# (files.pythonhosted.org, the host the MLX packages come from anyway), never
# the GitHub release the Astral installer fetches, which company networks
# often block. The digest is PyPI's own SHA-256 of that wheel and gates use.
# ============================================================================

UV_RELEASE_VERSION="0.13.17"
UV_WHEEL_ARM64_URL="https://files.pythonhosted.org/packages/78/1a/d2e06501c32819db7583a2d7b2f5d536243087e111f39f7628a84bdd040f/uv-0.13.17-py3-none-macosx_11_0_arm64.whl"
UV_WHEEL_ARM64_SHA256="f53c76dc63e594d8e897d27f1bc529c708dcc7de6f2491be1e70c16d06989bdb"
UV_WHEEL_X86_64_URL="https://files.pythonhosted.org/packages/e5/bd/a2581ed1c6741adb38526a19049c7f916a6df9ad6cddbb855e2dde54c7a4/uv-0.13.17-py3-none-macosx_10_12_x86_64.whl"
UV_WHEEL_X86_64_SHA256="1c83e5d4424d0d3a1f56be06ceeb513c4c7d2344248f574dcf4d10a5deecab36"

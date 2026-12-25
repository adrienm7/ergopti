# packages/services/ai/tests/macos/unit/python/serve/serve_prepare_support.py

"""Hold the helpers of the serve preparation tests."""

PROXY_NAMES = (
    "http_proxy",
    "HTTP_PROXY",
    "https_proxy",
    "HTTPS_PROXY",
    "all_proxy",
    "ALL_PROXY",
)


class Stop(Exception):
    """Ends a preparation at the point under test."""

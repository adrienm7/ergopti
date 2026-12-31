--- tests/unit/core/ui/webview/test_webkit_host.lua

local helpers = require("tests.helpers")
local CommonFolder = require("core.fs.engine.common_folder")
local WH      = helpers.load_module("core.ui.ui.webkit_host")

local EXPECTED_BRIDGES = {
  "action_picker_bridge", "changelog_bridge", "dl_bridge",
  "hsEditor", "hotstrings_config_bridge", "hsOnboarding",
  "hsPaths", "hsPersonalInfo", "metrics_apps_bridge", "metrics_typing_bridge",
  "model_browser_bridge", "numeric_prompt_bridge", "prompt_bridge",
  "healthcheck", "error_dialog", "config_cleanup_bridge", "layout_manager_bridge",
  "layout_editor_window_bridge", "update_check_bridge", "field_report", "emulation_picker_bridge",
  "hsWorkflows", "hsKeepAwake", "ergotype_bridge", "keyboard_map_bridge", "keyboards_editor_bridge", "learned_words_bridge", "widgets_bridge",
  "home_row_bridge", "gif_search_bridge", "clipboard_history_bridge",
  "hotstring_palette_bridge", "emoji_picker_bridge", "shortcut_sequences_bridge",
}

-- This independently authored contract rejects missing, duplicate and foreign names.
local function exact_bridge_registry(names)
  if type(names) ~= "table" or #names ~= #EXPECTED_BRIDGES then return false end
  local expected, seen = {}, {}
  for _, name in ipairs(EXPECTED_BRIDGES) do expected[name] = true end
  for _, name in ipairs(names) do
    if not expected[name] or seen[name] then return false end
    seen[name] = true
  end
  for _, name in ipairs(EXPECTED_BRIDGES) do if not seen[name] then return false end end
  return true
end

-- Resolve the driver root so we can test path resolution against real directories.
-- helpers.driver_root() returns .../linux; the common/ui/ dir is at
-- the app folder's common/ui/, relative to the linux driver.
local DRIVER_ROOT = helpers.driver_root()

helpers.describe("core.ui.ui.webkit_host", function()
  helpers.it("provides the Base64 codec used by native response envelopes", function()
    local Base64 = require("core.lifecycle.engine.compat.base64")
    for plain, encoded in pairs({
      [""] = "",
      ["f"] = "Zg==",
      ["fo"] = "Zm8=",
      ["foo"] = "Zm9v",
      ["foobar"] = "Zm9vYmFy",
    }) do
      helpers.assert_eq(Base64.encode(plain), encoded)
    end
    helpers.assert_eq(Base64.encode(string.char(0, 255, 16)), "AP8Q")
  end)


  -- ==========================================================================
  -- 1. Bridge handler registry
  -- ==========================================================================

  helpers.describe("get_bridge_names()", function()
    helpers.it("returns an array", function()
      local names = WH.get_bridge_names()
      helpers.assert_true(type(names) == "table", "returns table")
      helpers.assert_true(#names > 0, "non-empty")
    end)

    helpers.it("contains all expected bridge names from host_bridge.js", function()
      local names = WH.get_bridge_names()
      local expected = EXPECTED_BRIDGES
      local set = {}
      for _, n in ipairs(names) do set[n] = true end
      for _, e in ipairs(expected) do
        helpers.assert_true(set[e], "bridge " .. e .. " is registered")
      end
    end)

    helpers.it("has exactly the expected bridges including the workflows and the anti-sleep library", function()
      helpers.assert_eq(#WH.get_bridge_names(), #EXPECTED_BRIDGES)
      helpers.assert_true(exact_bridge_registry(WH.get_bridge_names()))
    end)
  end)

  helpers.describe("independent bridge registry contract", function()
    helpers.it("owns the explicit action picker bridge", function()
      helpers.assert_eq(WH.bridge_for_app("action_picker"), "action_picker_bridge")
      helpers.assert_true(WH.is_valid_bridge("action_picker_bridge"))
    end)

    helpers.it("refuses a missing bridge and a duplicate legacy bridge", function()
      local missing, duplicate = {}, {}
      for _, name in ipairs(EXPECTED_BRIDGES) do
        if name ~= "action_picker_bridge" then missing[#missing + 1] = name end
        duplicate[#duplicate + 1] = name == "action_picker_bridge" and "healthcheck" or name
      end
      helpers.assert_true(not exact_bridge_registry(missing))
      helpers.assert_eq(#duplicate, #EXPECTED_BRIDGES)
      helpers.assert_true(not exact_bridge_registry(duplicate))
      duplicate[1] = "foreign_bridge"
      helpers.assert_true(not exact_bridge_registry(duplicate))
    end)
  end)

  helpers.describe("is_valid_bridge()", function()
    helpers.it("returns true for known bridges", function()
      helpers.assert_true(WH.is_valid_bridge("healthcheck"), "healthcheck valid")
      helpers.assert_true(WH.is_valid_bridge("metrics_apps_bridge"), "metrics valid")
      helpers.assert_true(WH.is_valid_bridge("metrics_typing_bridge"), "typing metrics valid")
    end)

    -- The Hugging Face token page is opened by macOS only. Linux registered a
    -- bridge for it that spoke an LLM settings protocol the page never posts.
    helpers.it("pck-18: no Linux bridge claims the token page it never opens", function()
      helpers.assert_true(not WH.is_valid_bridge("token_bridge"), "token bridge retired")
      helpers.assert_nil(WH.APP_BRIDGES.token_prompt, "no page-to-bridge entry for token_prompt")
    end)

    helpers.it("returns false for unknown bridges", function()
      helpers.assert_true(not WH.is_valid_bridge("fake_bridge"), "fake invalid")
      helpers.assert_true(not WH.is_valid_bridge(""), "empty invalid")
      helpers.assert_true(not WH.is_valid_bridge(nil), "nil invalid")
    end)
  end)

	-- A global allowlist is not an authority boundary: WebKit exposes every
	-- registered name to the page. Ownership must therefore be exact per app.
	helpers.describe("bridge_for_app()", function()
		helpers.it("assigns exactly one bridge to every real webview app", function()
			local seen = {}
			for app_name, bridge_name in pairs(WH.APP_BRIDGES) do
				helpers.assert_true(type(app_name) == "string" and app_name ~= "")
				helpers.assert_true(type(bridge_name) == "string" and bridge_name ~= "")
				helpers.assert_true(not seen[bridge_name], "bridge reused by " .. app_name)
				seen[bridge_name] = true
			end
			helpers.assert_eq(WH.bridge_for_app("metrics_apps"), "metrics_apps_bridge")
			helpers.assert_eq(WH.bridge_for_app("numeric_prompt"), "numeric_prompt_bridge")
			helpers.assert_eq(WH.bridge_for_app("personal_toml_editor"), nil,
				"a bridge with no page cannot own a WebKit capability")
		end)
	end)

  -- ==========================================================================
  -- 2. Path resolution
  -- ==========================================================================

  helpers.describe("resolve_ui_root()", function()
    helpers.it("resolves common/ui/ from the driver root", function()
      local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
      helpers.assert_true(ui_root ~= "", "resolves to non-empty path")
      helpers.assert_true(ui_root:find("common/ui"), "contains common/ui")
      -- Verify it's a real directory (contains host_bridge.js)
      helpers.assert_true(ui_root:match("common/ui$") ~= nil, "ends with common/ui")
    end)

		helpers.it("preserves native path bytes after successful probes (webview-native-path)", function()
			local driver = '/tmp/ergopti\\checkout/linux'
			local ui = driver .. "/../common/ui"
			local locales = driver .. "/../common/core/i18n/data/locales"
			local reader = require("core.fs.engine.regular_file_reader")
			local original_open = reader.open_source
			reader.open_source = function(path)
				if path == ui .. "/host_bridge.js" or path == locales .. "/fr.json" then
					return { close = function() return true end }
				end
				return original_open(path)
			end
			local ok, resolved_ui, resolved_locales = pcall(function()
				return WH.resolve_ui_root(driver), WH.resolve_locales_dir(driver)
			end)
			reader.open_source = original_open
			if not ok then error(resolved_ui, 0) end
			helpers.assert_eq(resolved_ui, ui, "a successful probe must return the exact admitted path")
			helpers.assert_eq(resolved_locales, locales, "a backslash is a filename byte on Linux")
		end)

		helpers.it("(webview-asset-source) rejects a probe whose stream close fails", function()
			local reader = require("core.fs.engine.regular_file_reader")
			local original, closes = reader.open_source, 0
			reader.open_source = function()
				return { close = function() closes = closes + 1; return nil end }
			end
			local ok, result = pcall(WH.resolve_ui_root, "/controlled")
			reader.open_source = original
			helpers.assert_true(ok)
			helpers.assert_eq(result, "")
			local names = CommonFolder.PACKAGE == CommonFolder.CHECKOUT and 1 or 2
			helpers.assert_eq(closes, 2 * names, "one probe one level up and one two levels up, for each name")
		end)

    helpers.it("returns empty for nonexistent roots", function()
      helpers.assert_eq(WH.resolve_ui_root("/nonexistent/path"), "")
    end)
  end)

  helpers.describe("resolve_app_dir()", function()
    helpers.it("resolves an existing app directory", function()
      local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
      local app_dir = WH.resolve_app_dir(ui_root, "action_picker")
      helpers.assert_true(app_dir ~= "", "resolves action_picker")
      helpers.assert_true(app_dir:find("action_picker"), "contains app name")
    end)

    helpers.it("returns empty for nonexistent app", function()
      local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
      helpers.assert_eq(WH.resolve_app_dir(ui_root, "nonexistent_app"), "")
    end)

    helpers.it("returns empty when ui_root is empty", function()
      helpers.assert_eq(WH.resolve_app_dir("", "action_picker"), "")
    end)
  end)

  helpers.describe("resolve_locales_dir()", function()
    helpers.it("resolves common/core/i18n/data/locales/ from the driver root", function()
      local dir = WH.resolve_locales_dir(DRIVER_ROOT)
      helpers.assert_true(dir ~= "", "resolves to non-empty path")
      helpers.assert_true(dir:find("common/core/i18n/data/locales"), "contains expected path")
    end)
  end)

  -- ==========================================================================
  -- 3. build_injected_html()
  -- ==========================================================================

  helpers.describe("build_injected_html()", function()
    helpers.it("returns error page for empty assets_dir", function()
      local html = WH.build_injected_html("")
      helpers.assert_true(html:find("Build error"), "has error message")
      helpers.assert_true(html:find("assets_dir empty"), "mentions empty dir")
    end)

    helpers.it("returns error page for nonexistent index.html", function()
      local html = WH.build_injected_html("/nonexistent")
      helpers.assert_true(html:find("Build error"), "has error message")
    end)

    helpers.it("loads a real index.html from action_picker", function()
      local ui_root  = WH.resolve_ui_root(DRIVER_ROOT)
      local app_dir  = WH.resolve_app_dir(ui_root, "action_picker")
      local html     = WH.build_injected_html(app_dir)
      helpers.assert_true(html ~= "", "non-empty HTML")
      helpers.assert_true(html:find("<html") or html:find("<HTML") or html:find("<!DOCTYPE"),
        "contains HTML tag")
    end)

    helpers.it("inlines local CSS files as <style> blocks", function()
      local ui_root  = WH.resolve_ui_root(DRIVER_ROOT)
      local app_dir  = WH.resolve_app_dir(ui_root, "action_picker")
      local html     = WH.build_injected_html(app_dir)
      -- There should be <style> blocks (inlined CSS), or at least no external
      -- local .css references
      helpers.assert_true(
        html:find("<style>") or not html:find('href="[^h][^t][^t][^p]'),
        "local assets are inlined"
      )
    end)

		helpers.it("fails closed when a page names a remote executable asset", function()
			local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
			local app_dir = WH.resolve_app_dir(ui_root, "metrics_apps")
			local original_open = io.open
			io.open = function(path, mode)
				if path == app_dir .. "/hostile.html" then
					local content = '<html><head><script src="https://attacker.invalid/payload.js"></script></head></html>'
					return {
						read = function() return content end,
						close = function() end,
					}
				end
				return original_open(path, mode)
			end
			local ok, html = pcall(WH.build_injected_html, app_dir, "hostile.html")
			io.open = original_open
			if not ok then error(html, 0) end
			helpers.assert_true(html:find("Build error", 1, true) ~= nil)
			helpers.assert_true(html:find("attacker.invalid", 1, true) == nil,
				"the rejected URL must not survive into a loadable document")
		end)

    helpers.it("inlines local JS files as <script> blocks", function()
      local ui_root  = WH.resolve_ui_root(DRIVER_ROOT)
      local app_dir  = WH.resolve_app_dir(ui_root, "healthcheck")
      local html     = WH.build_injected_html(app_dir)
      helpers.assert_true(html ~= "", "non-empty HTML for healthcheck")
    end)

		helpers.it("builds both metrics pages from pinned local chart code", function()
			local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
			-- The screen-time window draws its own charts and loads no library.
			local chart_code = { metrics_apps = "var CardCharts =", metrics_typing = "Chart.js v4.4.9" }
			for app_name, code in pairs(chart_code) do
				local app_dir = WH.resolve_app_dir(ui_root, app_name)
				local html = WH.build_injected_html(app_dir)
				helpers.assert_true(html:find("Build error", 1, true) == nil,
					app_name .. " must build with every committed vendor present")
				helpers.assert_true(html:find(code, 1, true) ~= nil,
					app_name .. " must contain the reviewed local chart code")
				helpers.assert_true(html:find('src="https://', 1, true) == nil)
				helpers.assert_true(html:find('src="http://', 1, true) == nil)
			end
		end)

		helpers.it("fails closed when a required local vendor is absent", function()
			local ui_root = WH.resolve_ui_root(DRIVER_ROOT)
			local app_dir = WH.resolve_app_dir(ui_root, "metrics_typing")
			local reader = require("core.fs.engine.regular_file_reader")
			local original_read = reader.read_source
			reader.read_source = function(path)
				if tostring(path):find("vendor/chart.umd.js", 1, true) then return nil end
				return original_read(path)
			end
			local ok, html = pcall(WH.build_injected_html, app_dir)
			reader.read_source = original_read
			if not ok then error(html, 0) end
			helpers.assert_true(html:find("Build error", 1, true) ~= nil,
				"missing verified code must fail the page instead of silently dropping charts")
		end)
  end)

  -- ==========================================================================
  -- 4. i18n injection
  -- ==========================================================================

  helpers.describe("build_i18n_boot_script()", function()
		helpers.it("encodes native filenames before embedding a file URI (webview-bootstrap-path)", function()
			local script = WH.build_i18n_boot_script('/tmp/a"b\\c #?%é</script>/locales', "en", { greeting = "Hello" })
			local literal = script:match('window%.__i18n_base=(.-);window%._i18n_locale=')
			helpers.assert_eq(require("core.text.engine.json").decode(literal),
				"file:///tmp/a%22b%5Cc%20%23%3F%25%C3%A9%3C/script%3E/locales/",
				"the URL must preserve native path bytes without breaking the boot script")
			local _, closes = script:gsub("</script>", "")
			helpers.assert_eq(closes, 1, "a filename must never terminate the inline script")
			helpers.assert_contains(script, 'window._i18n_strings={"greeting":"Hello"};')
		end)

		helpers.it("encodes the strings once for windows that show the same ones, and again for any difference", function()
			local Json = require("core.text.engine.json")
			local original, encoded = Json.encode, 0
			Json.encode = function(value, ...)
				if type(value) == "table" and value.seed_reuse then encoded = encoded + 1 end
				return original(value, ...)
			end
			local seen = {}
			local ok, err = pcall(function()
				local function script(strings)
					local built = WH.build_i18n_boot_script("/locales", "en", strings)
					seen[#seen + 1] = { built:match("window%._i18n_strings=(.-);</script>"), encoded }
				end
				script({ seed_reuse = "one", other = "x" })
				script({ other = "x", seed_reuse = "one" })
				script({ seed_reuse = "two", other = "x" })
				script({ seed_reuse = "two" })
				script({ seed_reuse = "two", added = "y" })
				local reused = { seed_reuse = "in place" }
				script(reused)
				reused.seed_reuse = "changed in place"
				script(reused)
			end)
			Json.encode = original
			assert(ok, err)
			helpers.assert_eq(seen, {
				{ '{"other":"x","seed_reuse":"one"}', 1 },
				{ '{"other":"x","seed_reuse":"one"}', 1 },
				{ '{"other":"x","seed_reuse":"two"}', 2 },
				{ '{"seed_reuse":"two"}', 3 },
				{ '{"added":"y","seed_reuse":"two"}', 4 },
				{ '{"seed_reuse":"in place"}', 5 },
				{ '{"seed_reuse":"changed in place"}', 6 },
			}, "a changed, removed or added string must reach the page, and only then is the seed encoded again")
		end)

    helpers.it("builds a script tag with locale and base URL", function()
      local script = WH.build_i18n_boot_script("/path/to/locales", "fr")
      helpers.assert_true(script:find("<script>"), "is script tag")
      helpers.assert_true(script:find("__i18n_base"), "has __i18n_base")
      helpers.assert_true(script:find("_i18n_locale"), "has _i18n_locale")
      helpers.assert_true(script:find('"fr"'), "has fr locale")
      helpers.assert_true(script:find("file:///path/to/locales/"), "has file URL")
    end)

    helpers.it("uses en locale when specified", function()
      local script = WH.build_i18n_boot_script("/locales", "en")
      helpers.assert_true(script:find('"en"'), "has en locale")
    end)

    helpers.it("defaults to fr when locale not provided", function()
      local script = WH.build_i18n_boot_script("/locales")
      helpers.assert_true(script:find('"fr"'), "defaults to fr")
    end)

    helpers.it("handles empty locales_dir gracefully", function()
      local script = WH.build_i18n_boot_script("", "fr")
      helpers.assert_true(script ~= "", "still produces a script tag")
    end)
  end)

  helpers.describe("inject_i18n_boot()", function()
    helpers.it("injects script after <head> tag", function()
      local html = "<!DOCTYPE html><html><head><title>Test</title></head><body></body></html>"
      local result = WH.inject_i18n_boot(html, "<script>TEST</script>")
      helpers.assert_true(result:find("<head><script>TEST</script>"), "injected after head")
    end)

    helpers.it("injects after <head> with attributes", function()
      local html = '<html><head lang="fr"><meta charset="utf-8"></head><body></body></html>'
      local result = WH.inject_i18n_boot(html, "<script>X</script>")
      helpers.assert_true(result:find('<head lang="fr"><script>X</script>'), "with attributes")
    end)

    helpers.it("returns original HTML when i18n_script is not a string", function()
      local html = "<html><head></head></html>"
      helpers.assert_eq(WH.inject_i18n_boot(html, nil), html)
    end)

    helpers.it("handles HTML without <head> gracefully", function()
      local html = "<html><body>No head</body></html>"
      local result = WH.inject_i18n_boot(html, "<script>X</script>")
      helpers.assert_eq(result, html)  -- unchanged, no head tag
    end)
  end)

	helpers.describe("inject_no_remote_csp()", function()
		helpers.it("denies remote script and connection origins", function()
			local html = WH.inject_no_remote_csp("<html><head></head><body></body></html>")
			helpers.assert_true(html:find("Content%-Security%-Policy") ~= nil)
			helpers.assert_true(html:find("default%-src 'none'") ~= nil)
			helpers.assert_true(html:find("connect%-src 'self' file:") ~= nil)
			helpers.assert_true(html:find("https:", 1, true) == nil)
			helpers.assert_true(html:find("http:", 1, true) == nil)
		end)
	end)

  -- ==========================================================================
  -- 5. build_app_html() — full pipeline
  -- ==========================================================================

  helpers.describe("build_app_html()", function()
    helpers.it("returns error HTML when common/ui/ not found", function()
      local html = WH.build_app_html("/nonexistent", "action_picker", "fr")
      helpers.assert_true(html:find("common/ui/ not found"), "correct error message")
    end)

    helpers.it("returns error HTML for nonexistent app", function()
      local html = WH.build_app_html(DRIVER_ROOT, "nonexistent_app", "fr")
      helpers.assert_true(html:find("not found"), "error for missing app")
    end)

    helpers.it("builds complete HTML for a real app (action_picker)", function()
      local html = WH.build_app_html(DRIVER_ROOT, "action_picker", "fr")
      helpers.assert_true(html ~= "", "non-empty")
      helpers.assert_true(html:find("<html") or html:find("<HTML") or html:find("<!DOCTYPE"),
        "is valid HTML")
    end)

    helpers.it("builds complete HTML for healthcheck app", function()
      local html = WH.build_app_html(DRIVER_ROOT, "healthcheck", "en")
      helpers.assert_true(html ~= "", "non-empty")
      helpers.assert_true(html:find("<script>"), "has inlined scripts")
      helpers.assert_true(html:find("makeHostBridge('healthcheck')", 1, true) ~= nil,
        "the Linux healthcheck page must request its first production snapshot")
      helpers.assert_true(html:find("window.__hostBridgeResponse", 1, true) ~= nil,
        "the Linux healthcheck page must receive and render the native response")
    end)

    helpers.it("publishes one executable CSP for the inlined changelog", function()
      local html = WH.build_app_html(DRIVER_ROOT, "changelog", "en")
      local _, policy_count = html:gsub("Content%-Security%-Policy", "")
      helpers.assert_eq(policy_count, 1,
        "the source CSP and generated CSP must not intersect and reject inlined scripts")
      helpers.assert_true(html:find("connect-src 'self' file:;", 1, true) ~= nil,
        "the changelog page must not reach the network; its bridge fetches natively")
      helpers.assert_true(html:find("function _initializePage()", 1, true) ~= nil,
        "the executable generated page must retain the changelog initializer")
      local nonce = html:match('<script nonce="([^"]+)">')
      helpers.assert_true(type(nonce) == "string" and nonce ~= "",
        "each generated changelog script must receive a per-document nonce")
      helpers.assert_true(html:find("script-src 'nonce-" .. nonce .. "'", 1, true) ~= nil,
        "the generated CSP must authorize exactly the nonce attached to its scripts")
      local _, script_count = html:gsub("<script", "")
      local _, nonce_count = html:gsub('<script nonce="', "")
      helpers.assert_eq(nonce_count, script_count,
        "no generated changelog script may fall back to blanket inline execution")
    end)

    helpers.it("injects i18n boot script with correct locale", function()
      local html = WH.build_app_html(DRIVER_ROOT, "action_picker", "en")
      helpers.assert_true(html:find('"en"'), "has en locale set")
      helpers.assert_true(html:find("__i18n_base"), "has i18n base")
    end)

    helpers.it("declares the document bridge capability on generated pages", function()
      local html = WH.build_app_html(DRIVER_ROOT, "metrics_apps", "fr")
      helpers.assert_true(html:find('window.__ergopti_host_capabilities={"document_bridge":true};', 1, true) ~= nil,
        "metrics pages must select the document bridge instead of a file fetch")
      helpers.assert_true(html:find("__ergopti_host=", 1, true) == nil,
        "the page learns a capability, never the host's platform name")
    end)

    -- (page-carries-strings) WebKitGTK refuses the page's file:// locale fetch
    -- unless a setting this driver never enables; the page must not depend on it
    helpers.it("seeds the page's strings before any of its scripts (page-carries-strings)", function()
      local html = WH.build_app_html(DRIVER_ROOT, "healthcheck", "en",
        { ["healthcheck.section.summary"] = "Summary", ["probe.unsafe"] = "a </script> b" })
      local seed_at = html:find("window._i18n_strings=", 1, true)
      local i18n_at = html:find("function resolve_locale_url", 1, true)
      helpers.assert_true(seed_at ~= nil, "the healthcheck page must carry its strings")
      helpers.assert_true(i18n_at ~= nil and seed_at < i18n_at,
        "the strings must be in place before i18n.js runs")
      helpers.assert_true(html:find('"healthcheck.section.summary":"Summary"', 1, true) ~= nil,
        "the seed holds the catalogue")
      helpers.assert_true(html:find("a </script> b", 1, true) == nil,
        "a '<' inside a translation must be escaped so it cannot end the boot script")
    end)

    helpers.it("seeds nothing when the host supplies no strings", function()
      local html = WH.build_app_html(DRIVER_ROOT, "healthcheck", "en")
      helpers.assert_true(html:find("window._i18n_strings=", 1, true) == nil,
        "the tooling path builds pages without a catalogue")
    end)
  end)

  helpers.describe("webview_manager.show()", function()
    helpers.it("hands the page builder the locale catalogue (host-delivers-catalogue)", function()
      -- ui/webview_manager, selected by a declaration unique to it.
      local source = helpers.read_driver_unit("function M.prepare_app_contextual_title(")
      helpers.assert_true(type(source) == "string" and source ~= "", "webview_manager.lua must be readable")
      helpers.assert_true(source:find('require("core.i18n.engine.locale").catalogue()', 1, true) ~= nil,
        "show() must read the full catalogue, active over English over French")
      helpers.assert_true(source:find("build_app_html(root, app_name, active_locale, catalogue)", 1, true) ~= nil,
        "show() must pass that catalogue to the page builder")
    end)
  end)

  -- (harness-loads-production-page) tests/hardware/run_page_errors.lua is the
  -- only place a real WebKitGTK parses these pages. It built them itself,
  -- without the catalogue, so the seeded boot script every window runs never
  -- ran in a real engine and a seed WebKitGTK rejected would have stayed green.
  helpers.describe("webview_manager.build_page_html()", function()
    helpers.it("builds the page a window loads, with the whole catalogue seeded (harness-loads-production-page)", function()
      local manager = require("core.ui.ui.webview_manager")
      helpers.assert_true(type(manager.build_page_html) == "function",
        "webview_manager must expose the one builder show() loads")
      local catalogue = require("core.i18n.engine.locale").catalogue()
      local expected = 0
      for _ in pairs(catalogue) do expected = expected + 1 end
      helpers.assert_true(expected > 1000, "the locale catalogue must load for this check to mean anything")

      local html = manager.build_page_html("healthcheck", "en")
      local marker = "window._i18n_strings="
      local seed_at = html:find(marker, 1, true)
      local i18n_at = html:find("function resolve_locale_url", 1, true)
      helpers.assert_true(seed_at ~= nil, "the page must carry its strings")
      helpers.assert_true(i18n_at ~= nil and seed_at < i18n_at, "the strings must be in place before i18n.js runs")
      -- "<" is escaped inside the seed, so the first "</script>" ends the boot script
      local seed_end = html:find(";</script>", seed_at, true)
      helpers.assert_true(seed_end ~= nil, "the seed statement must close the boot script")
      local seeded = require("core.text.engine.json").decode(html:sub(seed_at + #marker, seed_end - 1))
      local count = 0
      for _ in pairs(seeded) do count = count + 1 end
      helpers.assert_eq(count, expected, "the page must carry every string of the catalogue")
      helpers.assert_eq(seeded["healthcheck.toolbar.refresh"], catalogue["healthcheck.toolbar.refresh"],
        "the page's labels must read as text, not as keys")
    end)

    helpers.it("is what the WebKitGTK page-error harness loads (harness-loads-production-page)", function()
      local handle = io.open(DRIVER_ROOT .. "/tests/hardware/run_page_errors.lua", "r")
      local source = handle and handle:read("*a") or nil
      if handle then handle:close() end
      helpers.assert_true(type(source) == "string" and source ~= "", "run_page_errors.lua must be readable")
      local code = source:gsub("%-%-[^\n]*", "")
      helpers.assert_true(code:find("build_page_html(", 1, true) ~= nil,
        "the harness must build each page through webview_manager.build_page_html()")
      helpers.assert_true(code:find("build_app_html(", 1, true) == nil,
        "the harness must not build its own copy of a page")
      helpers.assert_true(code:find('inspect("healthcheck"', 1, true) ~= nil,
        "the harness must load the diagnostics page, the one a failed boot sends users to")
    end)
  end)

end)

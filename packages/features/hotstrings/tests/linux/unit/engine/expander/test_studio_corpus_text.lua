--- tests/unit/hotstrings/engine/expander/test_studio_corpus_text.lua

--- ==============================================================================
--- MODULE: Studio Corpus Text Tests (Linux)
--- DESCRIPTION:
--- Replays the shared Studio corpus text contract through the Linux layout
--- registry's studio_corpus_text: the shared entry builds the download URL on
--- the registry's branch and hands the request to the shared read, over the
--- ports this driver fills with the registry's HTTP owner (HttpClient.download) and the XDG cache folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
local Registry = require("layouts.engine.registry.registry_core")

local settings = assert(LayoutRegistry.settings())
local located = {}
for key, value in pairs(settings) do located[key] = value end
-- The texts are downloaded below the parent of the manifest's corpus folder.
located.folder = require("core.text._generated.repo_paths").ids.corpus:match("^(.+)/corpus$")

require("tests.lua.layouts.studio_corpus_text_contract").run(helpers, function(payload, ports, on_done)
	LayoutRegistry.studio_corpus_text(payload, on_done, {
		settings = settings,
		read_bounded = ports.read_bounded,
		delete = ports.delete,
		studio_corpus_text = {
			cache_dir = ports.cache_dir,
			size = ports.size,
			ensure_dir = ports.ensure_dir,
			rename = ports.rename,
			download = ports.download,
		},
	})
end, Registry.raw_url(located, ""), "core.logger.engine.shim")

helpers.describe("Studio corpus text ports (Linux)", function()
	helpers.it("hands curl's classified receipt to the corpus reader (offline-corpus-text)", function()
		local names = { "core.network.adapters.http_client", "layouts.engine.registry.registry" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local seen_options, answer
		package.loaded[names[1]] = setmetatable({
			download = function(_, _, _, options, callback)
				seen_options = options
				callback({ ok = false, status = 0, error = "Could not resolve host", failure_receipt = {
					stage = "connect", backend = "curl", failure_provenance = "verified", curl_exit = 6,
					http_status = 0, proxy_mode = "direct", tls_verification = "enforced" } })
				return true
			end,
		}, { __index = saved[names[1]] or require(names[1]) })
		local ok, err = pcall(function()
			package.loaded[names[2]] = nil
			local Fresh = require(names[2])
			Fresh._default_deps(assert(Fresh.settings())).studio_corpus_text.download("https://example.invalid/a.txt", "/tmp/a", 10,
				function(...) answer = { ... } end)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
		helpers.assert_eq(seen_options.failure_log_level, "info", "the reader, not curl, names a missing network")
		helpers.assert_eq(answer[1], false)
		helpers.assert_eq(answer[2], "Could not resolve host")
		helpers.assert_eq(type(answer[3]) == "table" and answer[3].kind, "offline")
	end)

	helpers.it("fills every port the shared read needs from the driver (studio-corpus-text)", function()
		-- Found by what it declares, not by its path, so a move keeps the check.
		local text = assert(helpers.read_driver_unit("studio_corpus_text = {"))
		local body = text:match("studio_corpus_text = {(.-)\n\t\t},\n")
		helpers.assert_true(body ~= nil, "the default collaborators carry studio_corpus_text")
		for _, port in ipairs({ "cache_dir", "size", "ensure_dir", "rename", "download" }) do
			helpers.assert_true(body:find("\n\t\t\t" .. port .. " = ", 1, true) ~= nil, port .. " is filled")
		end
	end)
end)

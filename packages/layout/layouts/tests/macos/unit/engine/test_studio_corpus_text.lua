--- tests/unit/layouts/engine/test_studio_corpus_text.lua

--- ==============================================================================
--- MODULE: Studio Corpus Text Tests (macOS)
--- DESCRIPTION:
--- Replays the shared Studio corpus text contract through the macOS layout
--- registry's studio_corpus_text: the shared entry builds the download URL on
--- the registry's branch and hands the request to the shared read, over the
--- ports this driver fills with the registry's HTTP client and the Caches folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local LayoutRegistry = helpers.load_with_stubs("layouts.engine.registry.registry")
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
end, Registry.raw_url(located, ""), "core.logger.engine.logger")

helpers.describe("Studio corpus text ports (macOS)", function()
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

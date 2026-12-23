--- _shared/tests/lua/layouts/download_only_contract.lua

--- ==============================================================================
--- MODULE: Download-Only Layouts Contract
--- DESCRIPTION:
--- A layout whose licence keeps it out of the installers is listed by the
--- shipped index (distribution = "download") with no file beside it. « Others… »
--- greys it and says to install it first, the quick rows leave it out, and once
--- installed it is an ordinary choice and an ordinary source of the composer.
--- Both Lua drivers register this contract; test_quick_picker.ahk holds the
--- Windows twin.
--- ==============================================================================

local M = {}

local LAYOUTS = {
	{ id = "bepo", name = "bépo", file = "bepo/bepo.keylayout", platforms = { "linux", "macos" } },
	{ id = "nonfree", name = "Nonfree", file = "nonfree/nonfree.keylayout", platforms = { "linux", "macos" },
		distribution = "download", sha256 = "digest", version = "1", keycode_convention = "iso", size = 4 },
}

--- The shared menu rows, loaded when a test runs.
--- @return table rows
local function Rows() return require("layouts.engine.emulation.menu") end

--- The menu options over the two layouts.
--- @param id string The layout in force.
--- @param installed table The installed layouts by id.
--- @param fold table text_fold.json's folding map, which orders the layouts.
--- @return table opts
local function options(id, installed, fold)
	return {
		t = function(key) return key end,
		saved = { list = function() return {} end, choose = function() return false end, composer_id = "composed" },
		settings = { id = id, recents = { "nonfree", "bepo" } },
		snapshot = { index = { layouts = LAYOUTS }, installed = installed },
		fold = fold,
		choose = function() return true end,
		open_picker = function() end,
		others_rows = function() return { { label = "others" } } end,
	}
end

--- The picker's row of the download-only layout.
local function picker_row(opts)
	for _, choice in ipairs(Rows().picker_choices(opts)) do
		if choice.id == "nonfree" then return choice end
	end
	error("the picker lists no download-only layout")
end

--- The labels of the quick rows, joined.
local function quick_labels(opts)
	local labels = {}
	for _, item in ipairs(Rows().choice_rows(opts)[1].items) do labels[#labels + 1] = item.label end
	return table.concat(labels, ",")
end

--- Registers the menu's side: the picker and the quick rows.
--- @param helpers table The driver's test helpers.
--- @param fold table The folding map.
local function register_menu(helpers, fold)
	helpers.describe("layouts the app only downloads (download-only-layouts)", function()
		helpers.it("greys one that is not installed, with why, and keeps it out of the quick rows", function()
			local opts = options("bepo", {}, fold)
			local row = picker_row(opts)
			helpers.assert_true(row.disabled == true, "installed from the layout manager only")
			helpers.assert_eq(row.reason, "emulation_picker.reason.download_first")
			helpers.assert_true(quick_labels(opts):find("bépo", 1, true) ~= nil, "a shipped layout chosen last is offered")
			helpers.assert_true(quick_labels(opts):find("Nonfree", 1, true) == nil, "a layout to install first is not")
		end)

		helpers.it("offers it like any other once installed", function()
			local opts = options("bepo", { nonfree = { name = "Nonfree" } }, fold)
			local row = picker_row(opts)
			helpers.assert_true(not row.disabled and row.reason == nil)
			helpers.assert_true(quick_labels(opts):find("Nonfree", 1, true) ~= nil)
		end)

		helpers.it("still names it while it is the layout in force", function()
			local opts = options("nonfree", {}, fold)
			helpers.assert_true(quick_labels(opts):find("Nonfree", 1, true) ~= nil, "never shown as None")
			helpers.assert_true(picker_row(opts).disabled == true)
		end)
	end)
end

--- Registers the composer's side: the layouts it offers as sources.
--- @param helpers table The driver's test helpers.
local function register_composer(helpers)
	local Composer = require("layouts.engine.composer.composer")
	helpers.describe("composer sources the app only downloads (download-only-layouts)", function()
		helpers.it("is a composer source from its installed copy, never from the shipped folder", function()
			local reads, warnings, sources = {}, 0, nil
			local function run(installed)
				Composer.sources({
					platform = "linux", composer_id = "composed", bundled_index = { layouts = { LAYOUTS[2] } },
					bundled_dir = "/shipped/", local_dir = "/local/", installed = installed,
					read = function(path) reads[#reads + 1] = path; return path:sub(1, 7) == "/local/" and "text" or nil end,
					sha256 = function(_, on_done) on_done("digest") end,
					log = function() warnings = warnings + 1 end,
				}, function(found) sources = found end)
			end
			run({})
			helpers.assert_eq(#sources, 0)
			helpers.assert_eq(#reads, 0, "no shipped file is expected")
			run({ nonfree = LAYOUTS[2] })
			helpers.assert_eq(#sources, 1, "the installed copy is offered")
			helpers.assert_eq(sources[1].text, "text")
			helpers.assert_eq(reads[1], "/local/nonfree.keylayout")
			helpers.assert_eq(warnings, 0, "nothing is wrong in either case")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under _shared.
function M.register(helpers, shared)
	register_menu(helpers, require("core.text.engine.fold_collation").load(require("core.fs.adapters.file_system").read, shared))
	register_composer(helpers)
end

return M

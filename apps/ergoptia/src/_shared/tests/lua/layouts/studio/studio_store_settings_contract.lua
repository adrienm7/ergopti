--- _shared/tests/lua/layouts/studio/studio_store_settings_contract.lua

--- ==============================================================================
--- MODULE: Studio Store Settings Contract
--- DESCRIPTION:
--- What _shared/layouts/engine/composer/studio_store.lua accepts from the
--- studio table of the layout defaults and from a page's save request: every
--- name, pattern, bound and failure code is checked on both sides, so a damaged
--- defaults file stops the store instead of writing to a wrong place.
--- ==============================================================================

local M = {}

local StudioStore = require("layouts.engine.composer.studio_store")

local FAILURES = { "invalid", "write", "unreadable", "corpus", "setup_stub" }
local INTEGERS = { "id_max_length", "max_layouts", "max_layout_bytes", "max_corpus_bytes", "max_profile_bytes",
	"max_workspace_bytes", "max_setup_stub_bytes" }

--- Layout defaults whose values are all distinct, so a swapped field shows.
local function defaults()
	return {
		source = { folder = "src_dir" },
		studio = {
			file = "layouts.json", profile_file = "profile.json", workspace_file = "workspace.json",
			id_pattern = "^user_[a-z]+$", corpus_id_pattern = "^[a-z_]+$", corpus_folder = "ui/corpus",
			corpus_prefix = "pre_", setup_stub_file = "ui/bin/setup-1.exe", id_max_length = 20, max_layouts = 3,
			max_layout_bytes = 100, max_corpus_bytes = 200, max_profile_bytes = 30, max_workspace_bytes = 40,
			max_setup_stub_bytes = 50,
			failures = { invalid = "e_invalid", write = "e_write", unreadable = "e_unreadable", corpus = "e_corpus",
				setup_stub = "e_stub" },
		},
	}
end

--- Settings of the defaults after one change.
local function settings_after(section, field, value)
	local data = defaults()
	data[section][field] = value
	return { StudioStore.settings(data) }
end

local function refused(helpers, section, field, values, message)
	for _, value in ipairs(values) do
		helpers.assert_eq(settings_after(section, field, value ~= "nil" and value or nil), { nil, message })
	end
end

local function register_names(helpers)
	helpers.describe("studio store settings: names (studio-store-settings)", function()
		helpers.it("reads every value of the defaults", function()
			local settings, err = StudioStore.settings(defaults())
			helpers.assert_nil(err)
			helpers.assert_eq(settings, {
				folder = "src_dir", file = "layouts.json", id_pattern = "^user_[a-z]+$", id_max_length = 20,
				max_layouts = 3, max_layout_bytes = 100, corpus_folder = "ui/corpus", corpus_prefix = "pre_",
				corpus_id_pattern = "^[a-z_]+$", max_corpus_bytes = 200, profile_file = "profile.json",
				max_profile_bytes = 30, workspace_file = "workspace.json", max_workspace_bytes = 40,
				setup_stub_file = "ui/bin/setup-1.exe", max_setup_stub_bytes = 50,
				failures = { invalid = "e_invalid", write = "e_write", unreadable = "e_unreadable", corpus = "e_corpus",
					setup_stub = "e_stub" },
			})
		end)

		helpers.it("needs both the source and the studio table", function()
			local message = "the layout defaults have no source or studio table"
			for _, data in ipairs({ {}, { source = {} }, { studio = {} }, { source = "x", studio = {} },
				{ source = {}, studio = "x" } }) do
				helpers.assert_eq({ StudioStore.settings(data) }, { nil, message })
			end
			helpers.assert_eq({ StudioStore.settings(nil) }, { nil, message })
			helpers.assert_eq({ StudioStore.settings("x") }, { nil, message })
		end)

		helpers.it("refuses a missing or unsafe folder or file name (studio-store-missing-name)", function()
			local message = "the studio folder or file is not a plain name"
			local bad = { "nil", 7, "", "a/b", "a b" }
			refused(helpers, "source", "folder", bad, message)
			refused(helpers, "studio", "file", bad, message)
			refused(helpers, "studio", "profile_file", bad, message)
			refused(helpers, "studio", "workspace_file", bad, message)
		end)

		helpers.it("requires anchored id patterns", function()
			for _, field in ipairs({ "id_pattern", "corpus_id_pattern" }) do
				refused(helpers, "studio", field, { "nil", 7, "user_$", "^user_", "" },
					"the studio " .. field .. " is not an anchored pattern")
			end
		end)
	end)
end

local function register_paths(helpers)
	helpers.describe("studio store settings: paths and bounds (studio-store-settings)", function()
		helpers.it("takes a relative corpus folder and plain prefix only", function()
			refused(helpers, "studio", "corpus_folder", { "nil", 7, "/ui", "ui/", "ui//corpus", "Ui/corpus", "u", "ui/../x" },
				"the studio corpus_folder is not a plain relative folder")
			helpers.assert_eq(settings_after("studio", "corpus_folder", "ab")[1].corpus_folder, "ab")
			refused(helpers, "studio", "corpus_prefix", { "nil", 7, "", "a/", "A_" }, "the studio corpus_prefix is not a plain name")
		end)

		helpers.it("takes a relative setup stub file only", function()
			refused(helpers, "studio", "setup_stub_file",
				{ "nil", 7, "setup.exe", "/ui/a.exe", "ui//a.exe", "ui/bin/..a.exe", "ui/A.exe", "ui/" },
				"the studio setup_stub_file is not a plain relative file")
		end)

		helpers.it("requires positive whole bounds", function()
			for _, field in ipairs(INTEGERS) do
				refused(helpers, "studio", field, { "nil", "3", 0, -1, 1.5 }, "the studio " .. field .. " is not a positive integer")
				helpers.assert_eq(settings_after("studio", field, 1)[1][field], 1)
			end
		end)

		helpers.it("requires every failure code", function()
			for _, code in ipairs(FAILURES) do
				for _, value in ipairs({ "nil", 7, "", "Bad", "a-b" }) do
					local data = defaults()
					data.studio.failures[code] = value ~= "nil" and value or nil
					helpers.assert_eq({ StudioStore.settings(data) }, { nil, "the studio failures name no " .. code .. " code" })
				end
			end
			refused(helpers, "studio", "failures", { "nil", "x" }, "the studio failures name no invalid code")
		end)
	end)
end

local function register_check(helpers)
	helpers.describe("studio store save request (studio-store-settings)", function()
		local settings = assert(StudioStore.settings(defaults()))

		helpers.it("keeps ids matching the pattern within the length bound", function()
			helpers.assert_eq(StudioStore.valid_id(settings, "user_" .. string.rep("a", 15)), true)
			for _, id in ipairs({ "user_" .. string.rep("a", 16), "user_1", "bepo", 7 }) do
				helpers.assert_eq(StudioStore.valid_id(settings, id), false)
			end
			helpers.assert_eq(StudioStore.valid_id(settings, nil), false)
		end)

		helpers.it("accepts a layout naming its id, up to the size bound", function()
			local text = '{"id":"user_a"}'
			text = text .. string.rep(" ", 100 - #text)
			helpers.assert_eq({ StudioStore.check(settings, { id = "user_a", text = text }) }, { true })
		end)

		helpers.it("says why it refuses one", function()
			local good = '{"id":"user_a"}'
			for _, case in ipairs({
				{ "x", "the save request is not a table" },
				{ { id = "bepo", text = good }, "the layout id is not a personal layout id" },
				{ { id = "user_a" }, "the layout is empty" },
				{ { id = "user_a", text = 7 }, "the layout is empty" },
				{ { id = "user_a", text = "" }, "the layout is empty" },
				{ { id = "user_a", text = good .. string.rep(" ", 101 - #good) }, "the layout is larger than its bound" },
				{ { id = "user_a", text = "{" }, "the layout is not a JSON object" },
				{ { id = "user_a", text = "5" }, "the layout is not a JSON object" },
				{ { id = "user_a", text = '{"id":"user_b"}' }, "the layout names another id" },
			}) do
				helpers.assert_eq({ StudioStore.check(settings, case[1]) }, { false, case[2] })
			end
			helpers.assert_eq({ StudioStore.check(settings, nil) }, { false, "the save request is not a table" })
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_names(helpers)
	register_paths(helpers)
	register_check(helpers)
end

return M

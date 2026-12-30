--- _shared/tests/lua/layouts/layers/layer_preset_contract.lua

--- ==============================================================================
--- MODULE: Recommended Layer Import Contract
--- DESCRIPTION:
--- The import of the recommended navigation layer never touches a layers.toml
--- the user owns, its undo removes only the bytes it wrote, and a native lock
--- an operation left behind is settled before the next one.
--- ==============================================================================

local M = {}

local Store = require("tests.lua.layouts.layers.layer_store_fixture")
local assert_blames = require("tests.lua.layouts.layers.layer_fixture").assert_blames

local THIS_FILE = "layer_preset_contract"
local VOCABULARY = "/shipped/layouts/data/layer_actions.toml"
local PRESET = "/shipped/layouts/data/layers.recommended.toml"
local USER = "/config/mine.toml"

--- @return table files The shipped files; their text names what the decoder answers.
local function shipped()
	return { [VOCABULARY] = "vocabulary", [PRESET] = "preset" }
end

--- @param answers table|nil text -> decoded value, over the valid ones.
--- @return function decode
local function decoder(answers)
	return function(text)
		if answers and answers[text] ~= nil then return answers[text] end
		if text == "vocabulary" then return { _meta = { user_file = "mine.toml" } } end
		return { layers = { nav = {} } }
	end
end

--- Runs fn over the shipped files and returns its result, raising its error.
local function over(files, fn)
	local _, ok, result = Store.with_shipped(files, fn)
	if not ok then error(result, 0) end
	return result
end

local function register_read(helpers, Preset)
	helpers.describe("layer preset: the shipped files", function()
		helpers.it("gives the preset's text, its layer and the user's file name", function()
			local opened, ok, preset = Store.with_shipped(shipped(), function() return Preset.read("/shipped//", decoder()) end)
			helpers.assert_true(ok, tostring(preset))
			helpers.assert_eq(preset, { text = "preset", user_file = "mine.toml", layer_id = "nav" })
			helpers.assert_eq(opened, { { path = VOCABULARY, mode = "rb", closed = 1 }, { path = PRESET, mode = "rb", closed = 1 } })
		end)

		local broken = {
			-- { name, handle, message, handles closed }
			{ "cannot be opened", { open_error = "denied" }, "cannot read " .. PRESET .. ": denied" },
			{ "cannot be read", { read_error = "I/O error" }, "cannot read " .. PRESET .. ": I/O error", 1 },
			{ "raises while read", { read_raises = "closed" }, "cannot read " .. PRESET .. ": closed", 1 },
			{ "cannot be closed", { content = "preset", close_error = "disk" }, "cannot close " .. PRESET .. ": disk", 1 },
			{ "raises while closed", { content = "preset", close_raises = "gone" }, "cannot close " .. PRESET .. ": gone", 1 },
			-- An error value of true is still a failure, never the acknowledgement.
			{ "raises true while closed", { content = "preset", close_raises = true }, "cannot close " .. PRESET .. ": true", 1 },
			{ "is empty", "", PRESET .. " is empty", 1 },
		}
		for _, row in ipairs(broken) do
			helpers.it("raises when a file " .. row[1], function()
				local files = shipped()
				files[PRESET] = row[2]
				local opened, ok, err = Store.with_shipped(files, function() return Preset.read("/shipped", decoder()) end)
				helpers.assert_eq({ ok, err }, { false, "layer_preset: " .. row[3] })
				helpers.assert_eq(opened[2] and opened[2].closed, row[4], "a handle opened is always closed")
			end)
		end

		local no_name = "layouts/data/layer_actions.toml names no [_meta].user_file"
		local not_one = "layouts/data/layers.recommended.toml must define exactly one layer"
		local malformed = {
			{ "vocabulary", false, no_name }, { "vocabulary", {}, no_name }, { "vocabulary", { _meta = {} }, no_name },
			{ "vocabulary", { _meta = "x" }, no_name }, { "vocabulary", { _meta = { user_file = 5 } }, no_name },
			{ "vocabulary", { _meta = { user_file = "" } }, no_name },
			{ "preset", false, not_one }, { "preset", {}, not_one }, { "preset", { layers = 5 }, not_one },
			{ "preset", { layers = {} }, not_one }, { "preset", { layers = { {} } }, not_one },
			{ "preset", { layers = { a = {}, b = {} } }, not_one },
		}
		for i, row in ipairs(malformed) do
			helpers.it("raises on a malformed " .. row[1] .. " (" .. i .. ")", function()
				assert_blames(helpers, function()
					over(shipped(), function()
						local preset = Preset.read("/shipped", decoder({ [row[1]] = row[2] }))
						return preset
					end)
				end, THIS_FILE, "layer_preset: " .. row[3])
			end)
		end
		for _, root in ipairs({ "", false }) do
			helpers.it("raises without a shared folder: " .. tostring(root), function()
				assert_blames(helpers, function() local p = Preset.read(root, decoder()); return p end, THIS_FILE,
					"layer_preset: the _shared tree is unreachable")
			end)
		end
	end)
end

local function register_studio(helpers, Preset)
	helpers.describe("layer preset: the text the layout editor opens", function()
		local function studio(files, fault)
			local adapter = Store.adapter(files)
			adapter.fault.read = fault
			return over(shipped(), function()
				local result = { Preset.studio_text({ shared_root = "/shipped", path = USER, toml_decode = decoder(), file_adapter = adapter }) }
				return result
			end)
		end
		helpers.it("is the user's file, else the preset", function()
			helpers.assert_eq(studio({ [USER] = "mine" }), { "mine", "user" })
			helpers.assert_eq(studio({ [USER] = "" }), { "", "user" })
			helpers.assert_eq(studio({}), { "preset", "preset" })
		end)
		helpers.it("is never the preset over an unreadable file", function()
			assert_blames(helpers, function() studio({}, "denied") end, THIS_FILE, "layer_preset: '" .. USER .. "' is unreadable: denied")
		end)
		for i, opts in ipairs({ false, {}, { path = 5 }, { path = "" } }) do
			helpers.it("needs the user's path (" .. i .. ")", function()
				assert_blames(helpers, function() local text = Preset.studio_text(opts); return text end, THIS_FILE,
					"layer_preset.studio_text needs the user's layers.toml path")
			end)
		end
	end)
end

--- Imports over the shipped files and returns every value.
local function import(Preset, adapter)
	return over(shipped(), function()
		local result, err, failed = Preset.import_if_absent({ shared_root = "/shipped", config_dir = "/config/",
			toml_decode = decoder(), file_adapter = adapter })
		return { result = result, err = err, failed = failed }
	end)
end

local function register_import(helpers, Preset)
	helpers.describe("layer preset: import", function()
		helpers.it("creates the absent file with the preset's bytes", function()
			local files = { ["/config/other"] = "x" }
			local adapter = Store.adapter(files)
			helpers.assert_eq(import(Preset, adapter), { result = { status = "imported", path = USER, content = "preset" } })
			helpers.assert_eq(files, { ["/config/other"] = "x", [USER] = "preset" })
			helpers.assert_eq({ Preset.IMPORTED, Preset.KEPT }, { "imported", "kept" })
		end)
		helpers.it("keeps a file the user has, even an empty one", function()
			for _, text in ipairs({ "mine", "" }) do
				local files = { [USER] = text }
				local adapter = Store.adapter(files)
				helpers.assert_eq(import(Preset, adapter), { result = { status = "kept", path = USER } })
				helpers.assert_eq({ files, adapter.calls }, { { [USER] = text }, {} })
			end
		end)
		helpers.it("writes nothing over a path it cannot read", function()
			local adapter = Store.adapter({})
			adapter.fault.read = "denied"
			helpers.assert_eq(import(Preset, adapter), { err = USER .. ": denied" })
			helpers.assert_eq(adapter.calls, {})
		end)
		helpers.it("reports a refused write, with the lock it left", function()
			local adapter = Store.adapter({})
			adapter.fault.write = "read-only"
			helpers.assert_eq(import(Preset, adapter), { err = USER .. ": read-only" })
			adapter.fault.cleanup = function() return true end
			helpers.assert_eq(import(Preset, adapter), { err = USER .. ": read-only",
				failed = { status = "imported", path = USER, content = "preset", publication_cleanup = adapter.fault.cleanup } })
		end)
		for i, opts in ipairs({ false, {}, { toml_decode = "x" } }) do
			helpers.it("needs the TOML decoder (" .. i .. ")", function()
				assert_blames(helpers, function() local r = Preset.import_if_absent(opts); return r end, THIS_FILE,
					"layer_preset.import_if_absent needs the TOML decoder")
			end)
		end
		for _, dir in ipairs({ "", false }) do
			helpers.it("needs the configuration folder: " .. tostring(dir), function()
				assert_blames(helpers, function()
					over(shipped(), function()
						local r = Preset.import_if_absent({ shared_root = "/shipped", config_dir = dir, toml_decode = decoder() })
						return r
					end)
				end, THIS_FILE, "layer_preset: the configuration folder is unknown")
			end)
		end
	end)
end

local function register_undo(helpers, Preset)
	--- Undoes an import record over the given files.
	local function undo(files, record, fault)
		local adapter = Store.adapter(files)
		adapter.fault = fault or {}
		return { Preset.undo(record, adapter) }, adapter.calls
	end
	local function imported() return { status = "imported", path = USER, content = "preset" } end

	helpers.describe("layer preset: undo", function()
		helpers.it("removes the file it created", function()
			local files = { [USER] = "preset" }
			local answer, calls = undo(files, imported())
			helpers.assert_eq({ answer, calls, files }, { { true }, { "remove " .. USER }, {} })
		end)
		helpers.it("leaves everything else", function()
			local rows = {
				{ { [USER] = "preset, edited" }, imported() }, { {}, imported() }, { { [USER] = "preset" }, nil },
				{ { [USER] = "preset" }, { status = "kept", path = USER, content = "preset" } },
			}
			for i = 1, 4 do
				local before = rows[i][1][USER]
				local answer, calls = undo(rows[i][1], rows[i][2])
				helpers.assert_eq({ answer, calls }, { { true }, {} }, "case " .. i)
				helpers.assert_eq(rows[i][1][USER], before)
			end
		end)
		helpers.it("reports a file it cannot read or remove", function()
			local files = { [USER] = "preset" }
			local record = imported()
			helpers.assert_eq(undo(files, record, { read = "denied" }), { false, "the imported layer cannot be read: denied" })
			helpers.assert_eq(undo(files, record, { remove = "busy" }), { false, "busy" })
			helpers.assert_nil(record.removal_cleanup, "no lock was left")
		end)
		helpers.it("settles the lock a removal left before it tries again", function()
			local files, record, settled = { [USER] = "preset" }, imported(), 0
			local release = function() settled = settled + 1; return true end
			undo(files, record, { remove = "busy", cleanup = release })
			helpers.assert_true(rawequal(record.removal_cleanup, release))
			helpers.assert_eq(settled, 0)
			helpers.assert_eq({ undo(files, record) }, { { true }, { "remove " .. USER } })
			helpers.assert_eq({ settled, record.removal_cleanup, files }, { 1, nil, {} })
		end)
		helpers.it("touches no file while a lock is pending", function()
			local files, record = { [USER] = "preset" }, imported()
			record.removal_cleanup = function() return false, "still held" end
			helpers.assert_eq({ undo(files, record) }, { { false, "still held" }, {} })
			helpers.assert_eq(files, { [USER] = "preset" })
		end)
	end)
end

local function register_cleanup(helpers, Preset)
	helpers.describe("layer preset: a lock left behind", function()
		local function retry(record) return { Preset.retry_undo_cleanup(record) } end
		helpers.it("nothing owed is settled", function()
			helpers.assert_eq({ retry(nil), retry({ status = "imported" }) }, { { true }, { true } })
		end)
		helpers.it("a write's lock tells whether the file was published", function()
			for published, status in pairs({ [true] = "imported", [false] = "kept" }) do
				local record = { status = "imported", publication_cleanup = function() return true, nil, published end }
				helpers.assert_eq(retry(record), { true })
				helpers.assert_eq({ record.status, record.publication_cleanup }, { status, nil })
			end
		end)
		helpers.it("both locks are settled in one call, the write's first", function()
			local order = {}
			local record = { status = "imported",
				publication_cleanup = function() order[#order + 1] = "write"; return true, nil, true end,
				removal_cleanup = function() order[#order + 1] = "removal"; return true end }
			helpers.assert_eq(retry(record), { true })
			helpers.assert_eq({ order, record.removal_cleanup }, { { "write", "removal" }, nil })
		end)
		helpers.it("a write's lock still held stops there and is kept", function()
			local removals = 0
			local held = function() return false, "write held" end
			local record = { status = "imported", publication_cleanup = held,
				removal_cleanup = function() removals = removals + 1; return true end }
			helpers.assert_eq(retry(record), { false, "write held" })
			helpers.assert_eq({ removals, record.publication_cleanup, record.status }, { 0, held, "imported" })
		end)
		local pending = {
			-- { name, cleanup, reason }: only a literal true releases.
			{ "refused with a reason", function() return false, "held" end, "held" },
			{ "refused without one", function() return false end, "removal cleanup remains pending" },
			{ "answered something else", function() return "maybe" end, "maybe" },
			{ "raised", function() error("lost", 0) end, "lost" },
			{ "raised true", function() error(true, 0) end, "true" },
		}
		for _, row in ipairs(pending) do
			helpers.it("a removal's lock that " .. row[1] .. " stays owed", function()
				local record = { status = "imported", removal_cleanup = row[2] }
				helpers.assert_eq(retry(record), { false, row[3] })
				helpers.assert_true(rawequal(record.removal_cleanup, row[2]))
			end)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Preset = require("layouts.engine.layers.preset")
	register_read(helpers, Preset)
	register_studio(helpers, Preset)
	register_import(helpers, Preset)
	register_undo(helpers, Preset)
	register_cleanup(helpers, Preset)
end

return M

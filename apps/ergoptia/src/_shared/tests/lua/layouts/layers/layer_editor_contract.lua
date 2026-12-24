--- _shared/tests/lua/layouts/layers/layer_editor_contract.lua

--- ==============================================================================
--- MODULE: Layer File Save Contract
--- DESCRIPTION:
--- What a save of the user's layers.toml accepts, what it answers when it
--- refuses, and how the drivers read the files around it. The loader and the
--- shared writer are the real ones, over files in memory.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.layers.layer_fixture")
local Store = require("tests.lua.layouts.layers.layer_store_fixture")

local USER = "/config/mine.toml"
local VALID = "[_meta]\nschema_version = 7\n[layers.nav.all]\nKeyA = 'once'\n"

local decode = require("core.text.engine.toml_codec").decode

local function register_validation(helpers, Editor, ctx)
	helpers.describe("layer save: validation", function()
		--- @return table answer Every value validate() returns.
		local function validate(text) return { Editor.validate(text, ctx, decode) } end
		--- A comment of exactly `bytes` bytes, which is a valid layer file.
		local function comment(bytes) return "#" .. string.rep("a", bytes - 1) end

		helpers.it("accepts what every system loads", function()
			helpers.assert_eq(validate(VALID), { true, {} })
			helpers.assert_eq(validate(""), { true, {} })
		end)
		helpers.it("refuses what is not text before any loader reads it", function()
			for _, payload in ipairs({ 5, false, {} }) do
				helpers.assert_eq(validate(payload),
					{ false, { { code = "invalid_payload", detail = "the save carries no layer file text" } } })
			end
			helpers.assert_eq({ Editor.validate(nil, ctx, decode) },
				{ false, { { code = "invalid_payload", detail = "the save carries no layer file text" } } })
		end)
		helpers.it("accepts a file of the largest size and refuses one byte more", function()
			local limit = Editor.MAX_TEXT_BYTES
			helpers.assert_eq(validate(comment(limit)), { true, {} })
			helpers.assert_eq(validate(comment(limit + 1)), { false, { { code = "invalid_payload",
				detail = "the layer file is " .. (limit + 1) .. " bytes, more than " .. limit } } })
		end)
		helpers.it("names each error once, whichever systems meet it", function()
			-- zoom exists on macOS only: Windows and Linux both miss it, and the
			-- first of them to say so keeps its words.
			helpers.assert_eq(validate(VALID .. "KeyB = 'missing'\nKeyC = 'zoom'\n"), { false, {
				{ code = "unknown_action", layer = "nav", section = "all", key = "KeyB", detail = '"missing" is not a layer action' },
				{ code = "unavailable_on_os", layer = "nav", section = "all", key = "KeyC",
					detail = 'action "zoom" has no resolution on windows', reason_key = "why.zoom" },
			} })
			helpers.assert_eq(validate("[_meta]\nschema_version = 7\n[layers.nav.all]\nKeyC = 'keystroke:fn+End'\nKeyA = 'repeat_count:2'\n")[2], {
				{ code = "unavailable_on_os", layer = "nav", section = "all", key = "KeyC",
					detail = 'modifier "fn" does not exist on windows', reason_key = "why.fn" },
				{ code = "unavailable_on_os", layer = "nav", section = "all", key = "KeyA",
					detail = "repeat_count does not exist on linux", reason_key = "why.count" },
			}, "an error of the last system alone counts too")
		end)
	end)
end

local function register_save(helpers, Editor, ctx)
	helpers.describe("layer save: publication", function()
		--- Saves a text over the given files.
		local function save(files, text, fault)
			local adapter = Store.adapter(files)
			adapter.fault = fault or {}
			local result = Editor.save({ text = text, ctx = ctx, config_dir = "/config/", toml_decode = decode, file_adapter = adapter })
			return result, adapter.calls
		end
		helpers.it("creates the file, or replaces the one it read", function()
			for _, before in ipairs({ false, "", "old" }) do
				local files = { ["/config/other"] = "x", [USER] = before or nil }
				local result, calls = save(files, VALID)
				helpers.assert_eq(result, { saved = true, path = USER, errors = {} })
				helpers.assert_eq({ files, calls }, { { ["/config/other"] = "x", [USER] = VALID }, { "write " .. USER } })
			end
		end)
		helpers.it("writes nothing when the text is refused", function()
			local files = { [USER] = "old" }
			local result, calls = save(files, 5)
			helpers.assert_eq(result, { saved = false, path = USER,
				errors = { { code = "invalid_payload", detail = "the save carries no layer file text" } } })
			helpers.assert_eq({ files, calls }, { { [USER] = "old" }, {} })
		end)
		helpers.it("writes nothing over a file it cannot read", function()
			local files = { [USER] = "old" }
			local result, calls = save(files, VALID, { read = "denied" })
			helpers.assert_eq(result, { saved = false, path = USER, errors = { { code = "write_failed", detail = "denied" } } })
			helpers.assert_eq({ files, calls }, { { [USER] = "old" }, {} })
		end)
		helpers.it("reports a refused write", function()
			local files = { [USER] = "old" }
			helpers.assert_eq(save(files, VALID, { write = "read-only" }),
				{ saved = false, path = USER, errors = { { code = "write_failed", detail = "read-only" } } })
			helpers.assert_eq(files, { [USER] = "old" })
		end)
	end)
end

local function register_reads(helpers, Editor)
	helpers.describe("layer save: files read", function()
		helpers.it("gives a file's bytes and closes it", function()
			local opened, ok, content = Store.with_shipped({ ["/a"] = "\1\r\n" }, function() return Editor.read_file("/a") end)
			helpers.assert_eq({ ok, content, opened }, { true, "\1\r\n", { { path = "/a", mode = "rb", closed = 1 } } })
		end)
		helpers.it("tells an absent file from one it cannot open or read", function()
			local files = { ["/locked"] = { open_error = "/locked: Permission denied" }, ["/bad"] = { read_error = "I/O error" } }
			local opened, _, answers = Store.with_shipped(files, function()
				return { absent = { pcall(Editor.read_file, "/none") }, locked = { pcall(Editor.read_file, "/locked") },
					bad = { pcall(Editor.read_file, "/bad") } }
			end)
			helpers.assert_eq(answers, { absent = { true, nil }, locked = { false, "/locked: Permission denied" },
				bad = { false, "cannot read /bad" } })
			helpers.assert_eq(opened, { { path = "/bad", mode = "rb", closed = 1 } })
		end)
		helpers.it("a shipped file must exist", function()
			local _, _, answers = Store.with_shipped({ ["/a"] = "x" }, function()
				return { { pcall(Editor.read_shipped, "/a") }, { pcall(Editor.read_shipped, "/none") } }
			end)
			helpers.assert_eq(answers, { { true, "x" }, { false, "layer file: shipped file missing: /none" } })
		end)
		helpers.it("loads the shipped registry and vocabulary with the shared decoders", function()
			local vocabulary = '[_meta]\nlayers_schema_version = 7\nuser_file = "mine.toml"\nplatforms = ["linux"]\nmodifier_order = ["ctrl"]\n'
				.. '[primary_modifier]\nlinux = "ctrl"\n[call_handlers]\nlinux = []\n[parameters.repeat_count]\nmin = 1\nmax = 2\n'
				.. 'platforms = ["linux"]\n[actions.once]\nall = "keystroke:KeyA"\n'
			local _, ok, ctx = Store.with_shipped({
				["/shipped/layouts/data/keycodes/physical_keys.json"] = '{ "keys": { "KeyA": { "kind": "key" } } }',
				["/shipped/layouts/data/layer_actions.toml"] = vocabulary,
			}, function() return Editor.load_context("/shipped/") end)
			helpers.assert_true(ok, tostring(ctx))
			helpers.assert_eq({ ctx.registry.keys.KeyA, ctx.platforms, ctx.vocabulary.actions },
				{ { kind = "key" }, { "linux" }, { once = { all = "keystroke:KeyA" } } })
		end)
	end)

	helpers.describe("layer save: a driver's own key identifier", function()
		local ctx = { registry = { keys = { KeyA = { native = 30 }, KeyB = { native = 48 }, KeyC = {} } } }
		local function native(entry) return entry.native end
		helpers.it("names the registry key that carries it, or none", function()
			helpers.assert_eq({ Editor.code_of(ctx, native, 30), Editor.code_of(ctx, native, 48) }, { "KeyA", "KeyB" })
			helpers.assert_nil(Editor.code_of(ctx, native, 99))
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Editor = require("layouts.engine.layers.editor")
	local ctx = Fixture.context(require("layouts.engine.layers.layers"))
	register_validation(helpers, Editor, ctx)
	register_save(helpers, Editor, ctx)
	register_reads(helpers, Editor)
end

return M

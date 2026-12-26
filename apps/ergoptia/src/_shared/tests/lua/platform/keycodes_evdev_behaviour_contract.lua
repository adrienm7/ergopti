--- _shared/tests/lua/platform/keycodes_evdev_behaviour_contract.lua

--- ==============================================================================
--- MODULE: evdev Keycode Loader Behaviour
--- DESCRIPTION:
--- Drives the shared loader over injected readers, roots and decoders: the path
--- it asks for, the map it builds, and the exact message of every failure.
--- ==============================================================================

local ROOT = "/fixture/_shared/"
local PATH = ROOT .. "layouts/data/keycodes/evdev.json"

--- The path read, the shared root and the decoder asked for.
local function reading_cases(helpers, Evdev, Json)
	helpers.describe("evdev keycode loader", function()
		helpers.it("reads the shared file under the given root and decodes its text", function()
			local asked, decoded = {}, {}
			local layouts, err = Evdev.load(function(raw)
				decoded[#decoded + 1] = raw
				return { layouts = { qwerty = { unshifted = { ["30"] = "a" }, shifted = { ["30"] = "A" } } } }
			end, function(path)
				asked[#asked + 1] = path
				return "the text"
			end, function() return ROOT end)
			helpers.assert_eq(err, nil)
			helpers.assert_eq(asked, { PATH })
			helpers.assert_eq(decoded, { "the text" })
			helpers.assert_eq(layouts, { qwerty = { unshifted = { [30] = "a" }, shifted = { [30] = "A" } } })
		end)

		helpers.it("opens the file itself without an injected reader", function()
			local root = os.tmpname()
			os.remove(root)
			local layouts, err = Evdev.load(Json.decode, nil, function() return root .. "/" end)
			local path = root .. "/layouts/data/keycodes/evdev.json"
			helpers.assert_eq(layouts, nil)
			helpers.assert_eq(err, "cannot open " .. path .. ": " .. path .. ": No such file or directory")
		end)

		helpers.it("finds the shared root from its own file when none is given or usable", function()
			local expected = Evdev.load(Json.decode)
			helpers.assert_eq(expected.qwerty.unshifted[30], "a")
			helpers.assert_eq(expected.azerty.shifted[30], "Q")
			for _, root in ipairs({ function() return nil end, function() error("/raised/") end, "/not/a/function/" }) do
				helpers.assert_eq(Evdev.load(Json.decode, nil, root), expected)
			end
		end)

		helpers.it("asks an injected reader for the file of its own shared tree", function()
			local asked
			Evdev.load(Json.decode, function(path) asked = path end)
			-- The runner's search path may double a separator in front of the tree's folder.
			local path = asked:gsub("/+", "/")
			helpers.assert_true(path:find("/_shared/layouts/data/keycodes/evdev.json", 1, true) ~= nil, asked)
		end)

		helpers.it("refuses a missing decoder", function()
			for _, decoder in ipairs({ false, "decode", {} }) do
				local layouts, err = Evdev.load(decoder)
				helpers.assert_eq(layouts, nil)
				helpers.assert_eq(err, "json_decode must be a function")
			end
		end)
	end)
end

--- Every failing read or document, and the map built.
local function document_cases(helpers, Evdev, load_document)
	helpers.describe("evdev keycode loader: documents", function()
		helpers.it("reports an unreadable or empty file by its path", function()
			for _, reader in ipairs({ function() return nil end, function() return "" end,
				function() return 42 end, function() error("text") end }) do
				local decoded = false
				local layouts, err = Evdev.load(function() decoded = true end, reader, function() return ROOT end)
				helpers.assert_eq(layouts, nil)
				helpers.assert_eq(err, "empty or unreadable file: " .. PATH)
				helpers.assert_eq(decoded, false, "nothing is decoded")
			end
		end)

		helpers.it("reports a decoder that raises or returns no table", function()
			for _, decoder in ipairs({ function() return "text" end, function() return nil end,
				-- A raised table is still a failure, not a document.
				function() error({ layouts = { qwerty = { unshifted = { ["30"] = "a" } } } }, 0) end }) do
				local layouts, err = Evdev.load(decoder, function() return "raw" end, function() return ROOT end)
				helpers.assert_eq(layouts, nil)
				helpers.assert_eq(err, "JSON decode failed for " .. PATH)
			end
		end)

		helpers.it("reports a document without layouts or without a usable one", function()
			for _, document in ipairs({ {}, { layouts = "qwerty" } }) do
				local layouts, err = load_document(document)
				helpers.assert_eq(layouts, nil)
				helpers.assert_eq(err, "missing 'layouts' key in evdev.json")
			end
			for _, map in ipairs({ {}, { qwerty = "text" }, { qwerty = { shifted = { ["30"] = "A" } } },
				{ qwerty = { unshifted = "text" } } }) do
				local layouts, err = load_document({ layouts = map })
				helpers.assert_eq(layouts, nil)
				helpers.assert_eq(err, "no valid layouts found in evdev.json")
			end
		end)

		helpers.it("keeps the numbered keys and the usable layouts only", function()
			local layouts = load_document({ layouts = {
				full = { unshifted = { ["16"] = "a", ["17"] = false, note = "x", [18] = "e" }, shifted = { ["16"] = "A" } },
				plain = { unshifted = { ["2"] = "&" }, shifted = "text" },
				broken = 12,
				upper_only = { shifted = { ["2"] = "1" } },
			} })
			helpers.assert_eq(layouts, {
				full = { unshifted = { [16] = "a", [18] = "e" }, shifted = { [16] = "A" } },
				plain = { unshifted = { [2] = "&" } },
			})
		end)
	end)
end

--- Runs body with one global or package slot replaced.
local function replaced(owner, key, value, body)
	local previous = owner[key]
	owner[key] = value
	local ok, err = pcall(body)
	owner[key] = previous
	if not ok then error(err, 0) end
end

--- Where the shared root comes from and what is left of an opened file.
local function root_cases(helpers, Json)
	helpers.describe("evdev keycode loader: its own root and file", function()
		helpers.it("takes the root from its own file, whoever calls it", function()
			local call = load([[local evdev, reader = ... evdev.load(function() end, reader) return]],
				"@/elsewhere/a/b/c/caller.lua")
			local asked
			call(require("platform.input.keycodes.evdev"), function(path) asked = path end)
			helpers.assert_true(asked:find("/elsewhere/", 1, true) == nil, asked)
		end)

		helpers.it("says the root cannot be resolved when its own path leads nowhere", function()
			local module = "platform.input.keycodes.evdev"
			replaced(package.loaded, "core.fs.engine.native_path", { dirname = function() return nil end }, function()
				replaced(package.loaded, module, nil, function()
					local layouts, err = require(module).load(Json.decode)
					helpers.assert_eq(layouts, nil)
					helpers.assert_eq(err, "cannot resolve _shared/ root")
				end)
			end)
		end)

		helpers.it("closes the file it read", function()
			local closed = 0
			replaced(io, "open", function()
				return { read = function() return "raw" end, close = function() closed = closed + 1 end }
			end, function()
				require("platform.input.keycodes.evdev").load(function() return {} end, nil,
					function() return ROOT end)
			end)
			helpers.assert_eq(closed, 1)
		end)
	end)
end

return function(helpers)
	local Evdev = require("platform.input.keycodes.evdev")
	local Json = require("core.text.engine.json")

	--- Loads over one decoded document, bypassing the file system.
	--- @param document any What the decoder returns.
	--- @return table|nil layouts
	--- @return string|nil err
	local function load_document(document)
		return Evdev.load(function() return document end, function() return "raw" end, function() return ROOT end)
	end

	reading_cases(helpers, Evdev, Json)
	root_cases(helpers, Json)
	document_cases(helpers, Evdev, load_document)
end

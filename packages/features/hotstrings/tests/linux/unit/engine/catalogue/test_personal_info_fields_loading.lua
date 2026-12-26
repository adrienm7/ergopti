--- tests/unit/hotstrings/engine/catalogue/test_personal_info_fields_loading.lua

--- ==============================================================================
--- MODULE: Personal-Info Field Classification Loading
--- DESCRIPTION:
--- Each way the shared declaration can fail to load: the secrets stay hidden,
--- the log names which failure it was, and the answer is kept so the preview
--- path does not open the file again.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogRecorder = require("tests.support.hotstrings.log_recorder")
local Paths = require("core.fs.engine.paths")
local FileReader = require("core.fs.engine.regular_file_reader")
local Codec = require("core.text.engine.toml_codec")

local OWNER = "hotstrings.engine.catalogue.personal_info_fields"
local DECLARATION = "hotstrings/data/personal_info/fields.toml"
local POLICY = '[policy]\nmask_char = "*"\nreveal_head = 1\nreveal_tail = 2\n'
	.. "min_length_to_reveal = 5\npreserve_separators = true\n"
local VALID = POLICY .. "[fields.secret]\nmasked = true\n[fields.open]\nmasked = false\n"

-- A value with both separators, and what a driver without a usable
-- declaration shows of it: every character hidden, separators included.
local VALUE = "ab 12-cd"
local HIDDEN = string.rep("\226\128\162", #VALUE)

--- Runs `body` over a fresh classification reading `content`.
--- @param setup table { content, open, decode, unresolved } — how loading behaves.
--- @param body function body(fields, said, world)
local function with_declaration(setup, body)
	local path = os.tmpname()
	if setup.content then
		local handle = assert(io.open(path, "wb"))
		handle:write(setup.content)
		handle:close()
	else
		os.remove(path)
	end
	local shared, open, decode, count = Paths.shared, FileReader.open_source, Codec.decode_with_shapes, {}
	Paths.shared = function(relative)
		if relative == DECLARATION and not setup.unresolved then return path end
		return nil
	end
	FileReader.open_source = function(asked)
		count.opens = (count.opens or 0) + 1
		if setup.open then return setup.open(asked) end
		return open(asked)
	end
	if setup.decode then Codec.decode_with_shapes = setup.decode end
	local ok, problem = pcall(LogRecorder.run, function(said)
		local lines = {}
		local logger = package.loaded["core.logger.engine.shim"]
		logger.debug = function(source, format, ...)
			lines[#lines + 1] = "debug " .. source .. " " .. format:format(...)
		end
		body(helpers.fresh_module(OWNER), function() return said() .. "\n" .. table.concat(lines, "\n") end,
			{ path = path, count = count })
	end)
	Paths.shared, FileReader.open_source, Codec.decode_with_shapes = shared, open, decode
	os.remove(path)
	if not ok then error(problem, 0) end
end

--- Asserts that everything is hidden, twice, after one logged failure.
--- @param setup table See with_declaration.
--- @param ... string|function Fragments of the one error line; a function gets the world.
local function assert_fails_closed(setup, ...)
	local fragments = { ... }
	with_declaration(setup, function(fields, said, world)
		for _ = 1, 2 do
			helpers.assert_eq(fields.is_masked("open"), true)
			helpers.assert_eq(fields.for_preview(VALUE, "open"), HIDDEN)
			helpers.assert_eq(fields.for_log(VALUE), HIDDEN)
		end
		local log = said():gsub("\n+$", "")
		helpers.assert_eq(log:find("\n", 1, true), nil, "one failure is logged once: " .. log)
		helpers.assert_contains(log, "error " .. OWNER .. " ")
		helpers.assert_contains(log, "masking everything")
		for _, fragment in ipairs(fragments) do
			if type(fragment) == "function" then fragment = fragment(world) end
			helpers.assert_contains(log, fragment)
		end
		helpers.assert_true((world.count.opens or 0) <= 1, "the refusal is cached")
	end)
end

--- A handle whose read and close answer as the test says.
local function handle(read, close)
	return function()
		return { read = read, close = close }
	end
end

local function whole() return VALID end
local function closed() return true end

--- A decoder answering this document and these receipts.
local function decoded(fields, shapes)
	return function()
		local policy = assert(Codec.decode(POLICY)).policy
		return { policy = policy, fields = fields }, shapes
	end
end

helpers.describe("personal info loading: the file cannot be had", function()
	helpers.it("hides everything when the shared path cannot be resolved", function()
		assert_fails_closed({ unresolved = true }, "Cannot resolve the shared field declaration")
	end)

	helpers.it("names the file it cannot open", function()
		assert_fails_closed({}, "Cannot open '", function(world) return world.path end)
	end)

	helpers.it("names a read that raises", function()
		assert_fails_closed({ open = handle(function() error("injected read raise", 0) end, closed) },
			"Cannot read and close '", "(injected read raise)")
	end)

	helpers.it("names a read that answers an error", function()
		assert_fails_closed({ open = handle(function() return nil, "injected read error" end, closed) },
			"Cannot read and close '", "(injected read error)")
	end)

	helpers.it("names a close that raises", function()
		assert_fails_closed({ open = handle(whole, function() error("injected close raise", 0) end) },
			"Cannot read and close '", "(injected close raise)")
	end)

	helpers.it("names a close that is refused", function()
		assert_fails_closed({ open = handle(whole, function() return nil, "injected close error" end) },
			"Cannot read and close '", "(injected close error)")
	end)
end)

helpers.describe("personal info loading: the content cannot be used", function()
	helpers.it("calls unreadable TOML malformed", function()
		assert_fails_closed({ content = "[policy\nbroken" }, "Could not parse '", "(malformed)")
	end)

	helpers.it("calls a file without a policy table malformed", function()
		assert_fails_closed({ content = "policy = 3\n" }, "Could not parse '", "(malformed)")
	end)

	helpers.it("names a decoder that raises", function()
		assert_fails_closed({ content = VALID, decode = function() error("injected decode raise", 0) end },
			"Could not parse '", "(injected decode raise)")
	end)

	helpers.it("refuses a document that comes without its array receipts", function()
		for _, shapes in ipairs({ false, {} }) do
			assert_fails_closed({ content = VALID, decode = decoded({ open = { masked = false } }, shapes or nil) },
				"Could not parse '", "(malformed)")
		end
	end)

	helpers.it("names the invalid policy entry", function()
		assert_fails_closed({ content = (VALID:gsub("reveal_head = 1", "reveal_head = -1")) },
			"The shared policy is invalid at 'reveal_head'")
	end)

	for name, content in pairs({
		["a scalar in place of the fields"] = 'fields = "open"\n' .. POLICY,
		["an array in place of the fields"] = "fields = []\n" .. POLICY,
		["a scalar field entry"] = VALID .. '[fields]\nother = "open"\n',
		["an array field entry"] = VALID .. "[fields]\nother = []\n",
		["a masked flag that is not a boolean"] = VALID .. '[fields.other]\nmasked = "no"\n',
	}) do
		helpers.it("refuses " .. name, function()
			assert_fails_closed({ content = content }, "The shared field classification is malformed")
		end)
	end

	helpers.it("refuses a field that has no name", function()
		assert_fails_closed({ content = VALID, decode = decoded({ { masked = false } }, { arrays = {} }) },
			"The shared field classification is malformed")
	end)
end)

helpers.describe("personal info loading: a usable declaration", function()
	helpers.it("applies it, says how many fields it declares and reads it once", function()
		with_declaration({ content = VALID }, function(fields, said, world)
			helpers.assert_eq(fields.is_masked("open"), false)
			helpers.assert_eq(fields.is_masked("secret"), true)
			helpers.assert_eq(fields.for_preview(VALUE, "open"), VALUE)
			helpers.assert_eq(fields.for_preview(VALUE, "secret"), "a* **-cd")
			helpers.assert_eq(fields.for_log(VALUE), "********")
			helpers.assert_eq(said():gsub("^\n+", ""),
				"debug " .. OWNER .. " Field classification loaded (2 field(s) declared).")
			helpers.assert_eq(world.count.opens, 1)
		end)
	end)

	helpers.it("accepts a policy with no field declared, and hides every field", function()
		with_declaration({ content = POLICY }, function(fields, said)
			helpers.assert_eq(fields.is_masked("open"), true)
			helpers.assert_eq(fields.for_preview(VALUE, "open"), "a* **-cd")
			helpers.assert_contains(said(), "Field classification loaded (0 field(s) declared).")
		end)
	end)

	helpers.it("reads the file again after a reset", function()
		with_declaration({ content = VALID }, function(fields, _, world)
			fields.is_masked("open")
			fields._reset()
			helpers.assert_eq(fields.is_masked("open"), false)
			helpers.assert_eq(world.count.opens, 2)
		end)
	end)
end)

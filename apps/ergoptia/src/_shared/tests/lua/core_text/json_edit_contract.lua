--- _shared/tests/lua/core_text/json_edit_contract.lua

--- ==============================================================================
--- MODULE: JSON Member Edit Contract
--- DESCRIPTION:
--- The refusals of the root member edits of _shared/core/text/engine/json.lua,
--- each with the diagnostic a caller logs, and the values an edit keeps intact.
--- json_root_source_contract.lua owns the byte-level expectations. A codec
--- whose public encoder or quoting lies stands for a corrupted write: the edit
--- must be refused by the reparse, never published.
--- ==============================================================================

local M = {}

local INVALID_RECEIPT = "Invalid JSON source receipt"
local INVALID_CELLS = "Invalid JSON source update cells"

local function set(value) return { present = true, value = value } end

--- A private codec whose public functions a test may replace.
local function private_codec(Json)
	return assert(loadfile(debug.getinfo(Json.decode, "S").source:sub(2)))()
end

--- Splices `updates` in `raw` and asserts the refusal and its diagnostic.
local function refuses(helpers, codec, raw, updates, diagnostic)
	local _, receipt = codec.decode_root_object_source(raw)
	local candidate, failure, fresh = codec.splice_root_object_source(receipt, updates)
	helpers.assert_eq(candidate, nil)
	helpers.assert_eq(failure, diagnostic)
	helpers.assert_eq(fresh, nil)
end

--- Splices `updates` in `raw` and returns the candidate text and model.
local function splice(codec, raw, updates)
	local _, receipt = codec.decode_root_object_source(raw)
	return codec.splice_root_object_source(receipt, updates)
end

--- What a receipt is, and what is none.
local function receipts(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("JSON member edits: receipts", function()
		helpers.it("names a source that is no strict root object", function()
			for _, raw in ipairs({ "[]", "null", "{", "1", '[{"a":1}]' }) do
				local model, failure = Json.decode_root_object_source(raw)
				eq(model, nil)
				eq(failure, "JSON source requires a strict root object")
			end
		end)

		helpers.it("keeps a receipt immutable and its metatable closed", function()
			local _, receipt = Json.decode_root_object_source("{}")
			local failure = helpers.assert_throws(function() receipt.raw = "{}" end)
			helpers.assert_contains(failure, "json_edit_contract.lua")
			helpers.assert_contains(failure, "JSON source receipts are immutable")
			eq(getmetatable(receipt), false)
		end)

		helpers.it("refuses anything but an untouched receipt", function()
			local _, touched = Json.decode_root_object_source("{}")
			rawset(touched, "raw", "{}")
			for _, forged in ipairs({ touched, {}, "receipt", 1, false }) do
				local candidate, failure = Json.splice_root_object_source(forged, {})
				eq(candidate, nil)
				eq(failure, INVALID_RECEIPT)
			end
			local candidate, failure = Json.splice_root_object_source(nil, {})
			eq(candidate, nil)
			eq(failure, INVALID_RECEIPT)
		end)
	end)
end

--- Which update cells an edit accepts.
local function update_cells(helpers, Json)
	local eq = helpers.assert_eq

	helpers.describe("JSON member edits: update cells", function()
		helpers.it("refuses a malformed set of cells", function()
			local array_cell = Json.array({})
			array_cell.present, array_cell.value = true, 1
			local array_updates = Json.array({})
			array_updates.x = set(1)
			for _, updates in ipairs({ false, "x", 1, { set(1) }, array_updates, setmetatable({ x = set(1) }, {}),
				{ x = 1 }, { x = {} }, { x = { present = 1, value = 1 } }, { x = array_cell },
				{ x = setmetatable(set(1), {}) }, { x = { present = true, value = 1, extra = 1 } },
				{ x = { present = false, value = 1 } }, { x = { present = false, value = false } }, { x = set(nil) } }) do
				refuses(helpers, Json, '{"keep":1}', updates, INVALID_CELLS)
			end
			refuses(helpers, Json, '{"keep":1}', nil, INVALID_CELLS)
		end)

		helpers.it("refuses a value JSON cannot hold, at any depth", function()
			local cycle = {}
			cycle[1] = { cycle }
			local holed = Json.array({ 1, 2, 3 })
			holed[2] = nil
			for _, value in ipairs({ print, math.huge, -math.huge, 0 / 0, { [2] = 1 }, { [0] = 1 }, { 1, a = 2 }, holed, cycle,
				setmetatable({}, {}) }) do
				refuses(helpers, Json, "{}", { x = set(value) }, INVALID_CELLS)
				refuses(helpers, Json, "{}", { x = set({ "first", { deep = value } }) }, INVALID_CELLS)
			end
		end)

		helpers.it("accepts every value JSON holds, one table used twice included", function()
			local null, shared = Json.decode_lossless("null"), { 1 }
			local source, model = splice(Json, "{}", { x = set({ a = shared, b = shared, c = null, d = Json.array({ null }), e = "é" }) })
			eq(source, '{"x":{"a":[1],"b":[1],"c":null,"d":[null],"e":"é"}}')
			eq(Json.is_array(model.x.a), true)
			eq(Json.is_null(model.x.c), true)
			eq(splice(Json, '{"x":1}', { x = set("text") }), '{"x":"text"}')
			eq(splice(Json, '{"x":1}', { x = set(2.5) }), '{"x":2.5}')
			eq(splice(Json, '{"x":1}', { x = set({}) }), '{"x":{}}')
			eq(splice(Json, '{"x":1}', { x = set(0) }), '{"x":0}')
		end)

		helpers.it("refuses an encoder that changed the value", function()
			for _, lie in ipairs({
				{ true, "false" }, { 1, '"1"' }, { 1, "2" }, { 0, "-0.0" }, { "a", '"b"' }, { {}, "[]" }, { true, nil },
				{ { a = 1 }, "{}" }, { { a = 1 }, '{"a":2}' }, { { a = 1 }, '{"a":1,"b":2}' }, { { 1 }, "[1,2]" }, { { 1, 2 }, "[1]" },
				{ { a = { b = 1 } }, '{"a":{"b":2}}' }, { true, "true false" }, { true, 1 }, { nil, "{" },
			}) do
				local codec = private_codec(Json)
				codec.encode = function() return lie[2] end
				refuses(helpers, codec, '{"keep":1}', { x = set(lie[1]) }, INVALID_CELLS)
			end
			local codec = private_codec(Json)
			-- The text it raises is the very JSON of the value.
			codec.encode = function() error("true", 0) end
			refuses(helpers, codec, '{"keep":1}', { x = set(true) }, INVALID_CELLS)
		end)
	end)
end

--- What the strict reparse of the candidate refuses.
local function reparse(helpers, Json)
	helpers.describe("JSON member edits: the reparse of the candidate", function()
		--- Refuses the edits when the codec quotes every new key as `quoted`.
		local function refuses_quoting(quoted, updates, diagnostic)
			local codec = private_codec(Json)
			codec.quote = function() return quoted end
			refuses(helpers, codec, '{"keep":1,"gone":2}', updates, diagnostic)
		end

		helpers.it("refuses a key that could not be quoted", function()
			local failure = "JSON source key encoding failed"
			refuses_quoting(nil, { x = set(true) }, failure)
			refuses_quoting(1, { x = set(true) }, failure)
			local codec = private_codec(Json)
			codec.quote = function() error("the quoting failed") end
			refuses(helpers, codec, "{}", { x = set(true) }, failure)
		end)

		helpers.it("refuses a candidate that is not strict JSON", function()
			local failure = "JSON source candidate failed strict reparse"
			refuses_quoting('"x",', { x = set(true) }, failure)
			refuses_quoting('"keep"', { x = set(true) }, failure)
		end)

		helpers.it("refuses a candidate that does not hold the requested cells", function()
			local failure = "JSON source candidate disagrees with update cells"
			refuses_quoting('"other"', { x = set(true) }, failure)
			refuses_quoting('"x":false,"other"', { x = set(true) }, failure)
			refuses_quoting('"gone":2,"x"', { x = set(true), gone = { present = false } }, failure)
		end)

		helpers.it("refuses a candidate holding a member nobody asked for", function()
			refuses_quoting('"x":true,"foreign"', { x = set(true) }, "JSON source candidate introduced an unowned member")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param Json table The shared codec.
function M.register(helpers, Json)
	receipts(helpers, Json)
	update_cells(helpers, Json)
	reparse(helpers, Json)
end

return M

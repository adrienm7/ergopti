--- common/tests/lua/hotstrings/editor/phone_exchange_contract.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Between A Computer And A Phone
--- DESCRIPTION:
--- Replays the shared phone_exchange.cases.json the readers of macOS and Linux. The phones read a computer's personal
--- file with engines of their own (Java and Swift); this contract holds them to
--- what a computer makes of the same file: the same hotstrings, texts and flags,
--- and the same files refused. It also reads the file a phone exports.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Reader = require("core.text.engine.toml_codec.reader")
local SendInput = require("platform.input.send_input")
local Priority = require("hotstrings.engine.priority")

-- The bits of the flags of a phone.
local WORD, AUTO, FOLD, STRICT, FINAL = 1, 2, 4, 8, 16

--- What the output writes, or nil when it also presses a key that writes nothing.
local function typed(output, vocabulary, keys)
	local parts = {}
	for _, token in ipairs(SendInput.parse_output(output, vocabulary).tokens) do
		if token.kind == "text" then parts[#parts + 1] = token.value
		elseif keys[token.id] then parts[#parts + 1] = keys[token.id]:rep(token.count)
		else return nil end
	end
	return table.concat(parts)
end

local function flags(entry)
	return (entry.is_word and WORD or 0) + (entry.auto_expand and AUTO or 0) + (entry.final_result and FINAL or 0)
		+ (entry.is_case_sensitive_strict and STRICT or entry.is_case_sensitive and FOLD or 0)
end

--- Why a phone leaves an entry, or nil when it takes it.
local function why(entry, text)
	if entry.enabled == false then return "off" end
	if entry.action ~= nil then return "action" end
	if entry.alternatives ~= nil or entry.pick ~= nil then return "template" end
	if entry.template and entry.output:find("[{}]") then return "template" end
	if entry.output == "" then return "empty" end
	return text == nil and "key" or nil
end

--- Keeps what an entry says, in the place of one of a lower priority; why it is left, or nil.
local function keep(kept, order, said, priority, reason)
	local other = kept[said.trigger]
	if reason then return reason end
	if not other then order[#order + 1] = said.trigger end
	if not other or priority > other.priority then kept[said.trigger] = { priority = priority, said = said } end
	return other and "twice" or nil
end

--- Every entry of a document, in the order of its sections, with its priority.
local function entries_of(document)
	local all = {}
	for _, name in ipairs(document.sections_order) do
		for _, entry in ipairs((document.sections[name] or {}).entries or {}) do
			all[#all + 1] = { entry = entry, priority = Priority.resolve(entry.priority,
				(document.meta.sections[name] or {}).priority, document.meta.priority, "personal") }
		end
	end
	return all
end

--- What a computer makes of a file, told as a phone tells it; nil when it refuses the file.
local function exchange(text, vocabulary, keys)
	local document, committed = Reader.parse_text(text)
	if not committed then return nil end
	local kept, order, left, entries = {}, {}, {}, {}
	for _, one in ipairs(entries_of(document)) do
		local entry = one.entry
		local said = { trigger = entry.trigger, output = typed(entry.output, vocabulary, keys), flags = flags(entry) }
		local reason = keep(kept, order, said, one.priority, why(entry, said.output))
		if reason then left[#left + 1] = { name = entry.trigger, why = reason } end
	end
	for index, trigger in ipairs(order) do entries[index] = kept[trigger].said end
	for _, line in ipairs(document.refused_lines or {}) do left[#left + 1] = { name = tostring(line), why = "line" } end
	return { entries = entries, left = left }
end

local function read(name)
	local file = assert(io.open(Paths.shared(name), "rb"))
	local content = file:read("*a")
	file:close()
	return Json.decode(content)
end

local M = {}

--- Registers the vector tests.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	local cases = read("tests/corpus/hotstrings/phone_exchange.cases.json")
	local vocabulary = read("shortcuts/data/actions/send_keys.json")
	helpers.describe("personal hotstrings between a computer and a phone", function()
		helpers.assert_true(#cases.vectors > 40, "the cases are read")
		for _, vector in ipairs(cases.vectors) do
			helpers.it(vector.id, function()
				local said = exchange(vector.text, vocabulary, cases.keys)
				if vector.damaged then return helpers.assert_eq(said, nil, "the whole file is refused") end
				helpers.assert_true(said ~= nil, "the file is read")
				helpers.assert_eq(said.entries, vector.entries, "what a phone takes")
				helpers.assert_eq(said.left, vector.left, "what a phone leaves, and why")
			end)
		end

		helpers.it("a computer reads the file a phone added one to, and all it held before", function()
			helpers.assert_true(#cases.adds > 19)
			for _, add in ipairs(cases.adds) do
				if add.file then
					local before, after = exchange(add.text, vocabulary, cases.keys), exchange(add.file, vocabulary, cases.keys)
					helpers.assert_true(before ~= nil and after ~= nil, add.id .. ": both are read")
					helpers.assert_eq(#after.entries, #before.entries + 1, add.id)
					local held = false
					for _, entry in ipairs(after.entries) do
						held = held or entry.trigger == add.entry.trigger and entry.output == add.entry.output
							and entry.flags == add.entry.flags
					end
					helpers.assert_true(held, add.id .. ": the new one")
				end
			end
		end)

		helpers.it("a computer reads the file a phone exports", function()
			helpers.assert_true(#cases.written.entries > 0)
			local said = exchange(cases.written.file, vocabulary, cases.keys)
			helpers.assert_eq(said, { entries = cases.written.entries, left = {} })
		end)
	end)
end

return M

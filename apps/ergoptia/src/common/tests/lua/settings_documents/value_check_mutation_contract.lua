--- common/tests/lua/settings_documents/value_check_mutation_contract.lua

--- ==============================================================================
--- MODULE: User Value Check Results Contract
--- DESCRIPTION:
--- Compares whole results of the Lua value check on both sides of every bound:
--- the schema lookup, each declared type, the typed text with its unit, the
--- localized refusal and the guards of a consuming boundary. The vectors every
--- OS shares are replayed by value_check_contract.lua.
--- ==============================================================================

local ValueCheck = require("settings.engine.value_check")
local HUGE, NAN = math.huge, 0 / 0
local MS = ValueCheck.KEY.TAP_HOLDS_STICKY_TIMEOUT_MS

local function admitted(value) return { ok = true, value = value } end
local function refused(reason, entry) return { ok = false, reason = reason, min = entry.min, max = entry.max } end

--- The reader of the text of an error raised at a line of this contract.
local function raiser(helpers)
	return function(action)
		local message = tostring(helpers.assert_throws(action))
		local text = message:match("value_check_mutation_contract%.lua:%d+: (.*)$")
		helpers.assert_not_nil(text, "the error names the caller: " .. message)
		return text
	end
end

--- The closed lists the check answers with.
local function vocabulary_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("lists every refusal reason", function()
		helpers.assert_eq(ValueCheck.REASONS, { "empty", "wrong_type", "not_finite", "not_integer",
			"below_minimum", "above_maximum", "not_allowed", "too_long", "not_url" })
		helpers.assert_eq(tostring(ValueCheck.INHERIT), "ValueCheck.INHERIT")
	end)

	helpers.it("answers a declared key by its constant and refuses any other name or write", function()
		local data = require("settings._generated.value_schema_data")
		helpers.assert_eq(MS, "tap_holds.sticky_timeout_ms")
		helpers.assert_true(rawequal(ValueCheck.schema(), data))
		helpers.assert_true(rawequal(ValueCheck.declaration(MS), data.settings[MS]))
		helpers.assert_eq(raised_here(function() local key = ValueCheck.KEY.NO_SUCH; return key end),
			"value_check: no declared key named NO_SUCH")
		helpers.assert_eq(raised_here(function() local key = ValueCheck.KEY[false]; return key end),
			"value_check: no declared key named false")
		helpers.assert_eq(raised_here(function() ValueCheck.KEY.EXTRA = "extra" end),
			"value_check: the key table is read-only")
		helpers.assert_nil(rawget(ValueCheck.KEY, "EXTRA"))
	end)
end

--- Finding the declaration of a key.
local function lookup_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("finds an exact name first, then a pattern of as many segments", function()
		local exact, pattern, leading, twice = {}, {}, {}, {}
		local schema = { settings = { ["a.b.c"] = exact, ["a.*.c"] = pattern, ["*.x"] = leading,
			["p.*.*.z"] = twice, ["plain.name"] = {} } }
		local function find(key) return ValueCheck.entry_for(schema, key) end
		helpers.assert_true(rawequal(find("a.b.c"), exact))
		helpers.assert_true(rawequal(find("a.z.c"), pattern))
		helpers.assert_true(rawequal(find("a..c"), pattern))
		helpers.assert_true(rawequal(find("any.x"), leading))
		helpers.assert_true(rawequal(find("p.1.2.z"), twice))
		for _, key in ipairs({ "a.b.d", "b.b.c", "a.c", "a.b.b.c", "p.1.z", "plain.other", "any.x.", "" }) do
			helpers.assert_eq(raised_here(function() local entry = find(key); return entry end),
				"value_check: the value schema declares no setting " .. key)
		end
	end)

	helpers.it("raises at the caller of a lookup that cannot be answered", function()
		for _, schema in ipairs({ false, "schema", {}, { settings = "all" } }) do
			helpers.assert_eq(raised_here(function()
				local entry = ValueCheck.entry_for(schema, "a"); return entry
			end), "value_check: the value schema has no settings")
		end
		helpers.assert_eq(raised_here(function()
			local entry = ValueCheck.entry_for({ settings = {} }, 5); return entry
		end), "value_check: a setting key must be a string")
	end)
end

--- A stored value against its declared type.
local function stored_value_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("bounds a whole number, its special values included", function()
		local entry = { type = "integer", min = 5, max = 10,
			special = { { value = 0, label_key = "x" }, { value = -1, label_key = "y" } } }
		for _, value in ipairs({ 5, 7, 10, 0, -1 }) do
			helpers.assert_eq(ValueCheck.check_value(entry, value), admitted(value))
		end
		for value, reason in pairs({ [4] = "below_minimum", [-2] = "below_minimum", [11] = "above_maximum",
			[7.5] = "not_integer", ["7"] = "wrong_type", [true] = "wrong_type", [HUGE] = "not_finite",
			[-HUGE] = "not_finite" }) do
			helpers.assert_eq(ValueCheck.check_value(entry, value), refused(reason, entry), tostring(value))
		end
		helpers.assert_eq(ValueCheck.check_value(entry, NAN), refused("not_finite", entry))
		helpers.assert_eq(ValueCheck.check_value(entry, nil), refused("wrong_type", entry))
	end)

	helpers.it("bounds a decimal only where a bound is declared", function()
		helpers.assert_eq(ValueCheck.check_value({ type = "decimal", min = 0.5 }, 1e9), admitted(1e9))
		helpers.assert_eq(ValueCheck.check_value({ type = "decimal", min = 0.5 }, 0.25),
			{ ok = false, reason = "below_minimum", min = 0.5 })
		helpers.assert_eq(ValueCheck.check_value({ type = "decimal", max = 0.5 }, -1e9), admitted(-1e9))
		helpers.assert_eq(ValueCheck.check_value({ type = "decimal", max = 0.5 }, 0.75),
			{ ok = false, reason = "above_maximum", max = 0.5 })
		helpers.assert_eq(ValueCheck.check_value({ type = "decimal", special = "none" }, 0.5), admitted(0.5))
	end)

	helpers.it("admits only a declared boolean or enum value", function()
		local boolean, enum = { type = "boolean", min = 1, max = 2 }, { type = "enum", values = { "a", true }, min = 1, max = 2 }
		helpers.assert_eq(ValueCheck.check_value(boolean, false), admitted(false))
		helpers.assert_eq(ValueCheck.check_value(boolean, true), admitted(true))
		helpers.assert_eq(ValueCheck.check_value(boolean, "true"), refused("wrong_type", boolean))
		helpers.assert_eq(ValueCheck.check_value(enum, "a"), admitted("a"))
		helpers.assert_eq(ValueCheck.check_value(enum, true), admitted(true))
		helpers.assert_eq(ValueCheck.check_value(enum, "b"), refused("not_allowed", enum))
		helpers.assert_eq(ValueCheck.check_value(enum, false), refused("not_allowed", enum))
		helpers.assert_eq(ValueCheck.check_value(enum, 1), refused("wrong_type", enum))
	end)

	helpers.it("counts characters, not bytes, and refuses an empty text unless declared", function()
		for _, kind in ipairs({ "string", "path" }) do
			local entry = { type = kind, max_length = 3 }
			helpers.assert_eq(ValueCheck.check_value(entry, "é★b"), admitted("é★b"))
			helpers.assert_eq(ValueCheck.check_value(entry, "éabc"), refused("too_long", entry))
			helpers.assert_eq(ValueCheck.check_value(entry, 5), refused("wrong_type", entry))
			helpers.assert_eq(ValueCheck.check_value(entry, ""), refused("empty", entry))
			helpers.assert_eq(ValueCheck.check_value({ type = kind, allow_empty = true }, ""), admitted(""))
			helpers.assert_eq(ValueCheck.check_value({ type = kind, allow_empty = "yes" }, "").reason, "empty")
			helpers.assert_eq(ValueCheck.check_value({ type = kind }, ("x"):rep(9999)).ok, true)
			helpers.assert_eq(ValueCheck.check_value({ type = kind }, "no address").ok, true)
		end
	end)

	helpers.it("admits an http or https address without spaces or control characters", function()
		local entry = { type = "url", max_length = 20 }
		for _, address in ipairs({ "http://a", "https://a.b/?q=%s#é", "http://[::1]:80/~" }) do
			helpers.assert_eq(ValueCheck.check_value(entry, address), admitted(address))
		end
		for _, address in ipairs({ "http://", "https:/a", "HTTP://a", "ftp://a", "xhttp://a", "httpx://a", "http://a b",
			"http://a\tb", "http://a\127", "http://a\0", "http://a\n", " http://a", "a" }) do
			helpers.assert_eq(ValueCheck.check_value(entry, address), refused("not_url", entry), address)
		end
		helpers.assert_eq(ValueCheck.check_value(entry, "http://aaaaaaaaaaaaaaaaaaa"), refused("too_long", entry))
		helpers.assert_eq(ValueCheck.check_value(entry, ""), refused("empty", entry))
	end)

	helpers.it("raises at the caller of a check without a declared type", function()
		for _, entry in ipairs({ false, "integer", {}, { type = "number" } }) do
			helpers.assert_eq(raised_here(function()
				local result = ValueCheck.check_value(entry, 1); return result
			end), "value_check: a check needs a declared type")
		end
	end)
end

--- Typed numbers, their units and their bounds.
local function typed_number_cases(helpers)
	local WHOLE = { type = "integer", min = -5, max = 1000 }
	local SECONDS = { type = "decimal", min = 0.001, max = 10, entry_scale = 1000, entry_type = "integer" }

	helpers.it("reads a signed whole number and trims what surrounds it", function()
		for text, value in pairs({ ["7"] = 7, [" +350 "] = 350, ["-5"] = -5, ["007"] = 7, ["0"] = 0 }) do
			helpers.assert_eq(ValueCheck.parse_entry(WHOLE, text), admitted(value), text)
		end
		helpers.assert_eq(tostring(ValueCheck.parse_entry(WHOLE, "350").value), "350", "a whole number stays one")
		for text, reason in pairs({ ["1.5"] = "not_integer", ["1,5"] = "not_integer", ["-6"] = "below_minimum",
			["1001"] = "above_maximum", ["1e3"] = "wrong_type", ["0x10"] = "wrong_type", ["5 ms"] = "wrong_type",
			["x5"] = "wrong_type", ["1."] = "wrong_type", [".5"] = "wrong_type", ["--1"] = "wrong_type",
			["1.5x"] = "wrong_type", ["x1.5"] = "wrong_type", ["+"] = "wrong_type", [" "] = "empty", [""] = "empty" }) do
			helpers.assert_eq(ValueCheck.parse_entry(WHOLE, text), refused(reason, WHOLE), text)
		end
		helpers.assert_eq(ValueCheck.parse_entry(WHOLE, 5), refused("wrong_type", WHOLE))
		helpers.assert_eq(ValueCheck.parse_entry(WHOLE, ("9"):rep(400)), refused("not_finite", WHOLE))
	end)

	helpers.it("reads a decimal with either separator", function()
		local entry = { type = "decimal", min = -1, max = 1 }
		helpers.assert_eq(ValueCheck.parse_entry(entry, "0,75"), admitted(0.75))
		helpers.assert_eq(ValueCheck.parse_entry(entry, "+0.75"), admitted(0.75))
		helpers.assert_eq(ValueCheck.parse_entry(entry, "-0,75"), admitted(-0.75))
		helpers.assert_eq(ValueCheck.parse_entry(entry, "1"), admitted(1))
		helpers.assert_eq(ValueCheck.parse_entry(entry, "1,5"), refused("above_maximum", entry))
	end)

	helpers.it("stores a typed unit in its own and refuses in the typed one", function()
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, "350"), admitted(0.35))
		local function typed(reason) return { ok = false, reason = reason, min = 1, max = 10000 } end
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, "0"), typed("below_minimum"))
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, "10001"), typed("above_maximum"))
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, "1.5"), typed("not_integer"))
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, "a"), typed("wrong_type"))
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, ""), typed("empty"))
		helpers.assert_eq(ValueCheck.parse_entry(SECONDS, false), typed("wrong_type"))
		helpers.assert_eq(ValueCheck.parse_entry({ type = "decimal", entry_scale = 1000 }, "1.5"), admitted(0.0015))
	end)

	helpers.it("rounds a scaled bound to the microunit on either side of zero", function()
		local function bounds(min, max, scale)
			local result = ValueCheck.parse_entry({ type = "decimal", min = min, max = max, entry_scale = scale }, "")
			return { result.min, result.max }
		end
		helpers.assert_eq(bounds(-0.0011, 0.0011, 1000), { -1.1, 1.1 })
		helpers.assert_eq(bounds(-0.00000074, 0.00000074, 1), { -0.000001, 0.000001 })
		helpers.assert_eq(bounds(-0.00000024, 0.00000024, 1), { 0, 0 })
		helpers.assert_eq(bounds(-0.5, 0.5, 1e-6), { -0.000001, 0.000001 }, "a half rounds away from zero")
		helpers.assert_eq(bounds(0, 3, 0.5), { 0, 1.5 })
		helpers.assert_eq(ValueCheck.format_number(bounds(0, 3, 2)[1]), "0", "a zero bound keeps no sign")
		helpers.assert_eq(bounds(nil, 3, 2), { nil, 6 })
		helpers.assert_eq(bounds(3, nil, 2), { 6, nil })
	end)
end

--- A blank number and typed texts.
local function typed_blank_and_text_cases(helpers)
	helpers.it("resets a blank number to its default or to the inherited value", function()
		for _, kind in ipairs({ "integer", "decimal" }) do
			local entry = { type = kind }
			helpers.assert_eq(ValueCheck.parse_entry(entry, " ", 5), { ok = true, value = 5, reset = true })
			helpers.assert_eq(ValueCheck.parse_entry(entry, "", false), { ok = true, value = false, reset = true })
			helpers.assert_eq(ValueCheck.parse_entry(entry, "", ValueCheck.INHERIT), { ok = true, inherit = true })
			helpers.assert_eq(ValueCheck.parse_entry(entry, "7", 5), admitted(7))
			helpers.assert_eq(ValueCheck.parse_entry(entry, "7", ValueCheck.INHERIT), admitted(7))
		end
		for _, entry in ipairs({ { type = "boolean" }, { type = "enum", values = { "a" } }, { type = "url" } }) do
			helpers.assert_eq(ValueCheck.parse_entry(entry, "", 5), { ok = false, reason = "empty" })
		end
	end)

	helpers.it("keeps a text as typed and trims a word", function()
		for _, kind in ipairs({ "string", "path" }) do
			helpers.assert_eq(ValueCheck.parse_entry({ type = kind }, " a "), admitted(" a "))
			helpers.assert_eq(ValueCheck.parse_entry({ type = kind }, "", 5), { ok = false, reason = "empty" })
		end
		local boolean = { type = "boolean", min = 1, max = 2, entry_scale = 3 }
		helpers.assert_eq(ValueCheck.parse_entry(boolean, " true "), admitted(true))
		helpers.assert_eq(ValueCheck.parse_entry(boolean, "false"), admitted(false))
		helpers.assert_eq(ValueCheck.parse_entry(boolean, "yes"), refused("wrong_type", boolean))
		helpers.assert_eq(ValueCheck.parse_entry({ type = "enum", values = { "a" } }, " a "), admitted("a"))
		helpers.assert_eq(ValueCheck.parse_entry({ type = "url" }, " http://a "), admitted("http://a"))
	end)
end

--- The sentences of a refusal.
local function refusal_text_cases(helpers)
	local raised_here = raiser(helpers)
	local function parts(entry, result) return ValueCheck.message_parts(entry, result) end

	helpers.it("names the range, its unit and each special value", function()
		local result = { min = 1, max = 9 }
		helpers.assert_eq(parts({ type = "integer" }, result),
			{ { key = "dialog.value_check.range_integer", args = { 1, 9 } } })
		helpers.assert_eq(parts({ type = "decimal", unit = "s" }, result),
			{ { key = "dialog.value_check.range_decimal_unit", args = { 1, 9, { key = "value_check.unit.s" } } } })
		helpers.assert_eq(parts({ type = "decimal", unit = "s", entry_unit = "ms", entry_type = "integer", entry_scale = 1000,
			special = { { value = 0.5, label_key = "half" }, { value = 0, label_key = "none" } } }, result), {
			{ key = "dialog.value_check.range_integer_unit", args = { 1, 9, { key = "value_check.unit.ms" } } },
			{ key = "dialog.value_check.special", args = { 500, { key = "half" } } },
			{ key = "dialog.value_check.special", args = { 0, { key = "none" } } },
		})
		helpers.assert_eq(parts({ type = "integer", special = { { value = 7, label_key = "x" } } }, result)[2],
			{ key = "dialog.value_check.special", args = { 7, { key = "x" } } })
	end)

	helpers.it("names what another type accepts", function()
		local entry = { type = "url", max_length = 12 }
		helpers.assert_eq(parts(entry, { reason = "too_long" }), { { key = "dialog.value_check.too_long", args = { 12 } } })
		for reason, key in pairs({ not_allowed = "not_allowed", not_url = "not_url", empty = "empty", wrong_type = "empty" }) do
			helpers.assert_eq(parts(entry, { reason = reason }), { { key = "dialog.value_check." .. key, args = {} } })
		end
	end)

	helpers.it("writes a number as the JS port does", function()
		for text, value in pairs({ ["0"] = 0, ["2"] = 2.0, ["-3"] = -3, ["0.1"] = 0.1, ["0.333333333333333"] = 1 / 3,
			["9007199254740991"] = 2 ^ 53 - 1, ["-9007199254740991"] = 1 - 2 ^ 53, ["9.00719925474099e+15"] = 2 ^ 53,
			["-9.00719925474099e+15"] = -2 ^ 53 }) do
			helpers.assert_eq({ ValueCheck.format_number(value) }, { text })
		end
	end)

	helpers.it("fills each placeholder and joins the sentences", function()
		local texts = { first = "{2} < {1} {3} {4}{0}", second = "{1}/{1}%", third = "{1}", unit = "50%1" }
		local rendered = ValueCheck.render_message({
			{ key = "first", args = { 2.0, "a%1", { key = "unit" } } },
			{ key = "second", args = { false } },
			{ key = "third", args = { 1 / 3 } },
		}, function(key) return texts[key] end)
		helpers.assert_eq(rendered, "a%1 < 2 50%1 {4}{0} false/false% 0.333333333333333")
		helpers.assert_eq(raised_here(function()
			local text = ValueCheck.render_message({ { key = "missing", args = {} } }, function() return nil end)
			return text
		end), "value_check: no text for missing")
	end)

	helpers.it("renders the refusal of a declared setting", function()
		local declared = ValueCheck.declaration(MS)
		local text = ValueCheck.refusal_text(MS, ValueCheck.check_value(declared, -1), function(key)
			return key .. "({1},{2})"
		end)
		helpers.assert_eq(text:sub(1, #"dialog.value_check.range_integer"), "dialog.value_check.range_integer")
		helpers.assert_contains(text, "(" .. ValueCheck.format_number(declared.min) .. ",2147483647)")
	end)
end

--- The guards of a consuming boundary.
local function consumer_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("checks a whole number held in another unit", function()
		local key = ValueCheck.KEY.TAP_HOLD_TIME_ACTIVATION_SECONDS
		local declared = ValueCheck.declaration(key)
		local function check(value) return { ValueCheck.check_whole_scaled(key, value, 0.001) } end
		local largest = math.floor(declared.max * 1000 + 0.5)
		helpers.assert_eq(check(200), { true })
		helpers.assert_eq(check(largest), { true })
		helpers.assert_eq(check(largest + 1), { false, "above_maximum" })
		helpers.assert_eq(check(-1), { false, "below_minimum" })
		helpers.assert_eq(check("200"), { false, "wrong_type" })
		helpers.assert_eq(check(HUGE), { false, "not_finite" })
		helpers.assert_eq(check(NAN), { false, "not_finite" })
		helpers.assert_eq(check(200.5), { false, "not_integer" })
	end)

	helpers.it("returns an admitted value and raises the rest at the consumer", function()
		local schema = { settings = { ["a.b"] = { type = "enum", values = { false, "x" } } } }
		helpers.assert_eq(ValueCheck.require_value(schema, "a.b", false), false)
		helpers.assert_eq(ValueCheck.require_value(schema, "a.b", "x"), "x")
		helpers.assert_eq(raised_here(function()
			local value = ValueCheck.require_value(schema, "a.b", true); return value
		end), "value_check: a.b refused (not_allowed): true")
		helpers.assert_eq(ValueCheck.require_value(nil, MS, 3000), 3000)
		helpers.assert_eq(raised_here(function()
			local value = ValueCheck.require_value(nil, MS, -1); return value
		end), "value_check: " .. MS .. " refused (below_minimum): -1")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("value check: vocabulary", function()
		vocabulary_cases(helpers)
	end)

	helpers.describe("value check: schema lookup", function()
		lookup_cases(helpers)
	end)

	helpers.describe("value check: stored values", function()
		stored_value_cases(helpers)
	end)

	helpers.describe("value check: typed text", function()
		typed_number_cases(helpers)
		typed_blank_and_text_cases(helpers)
	end)

	helpers.describe("value check: refusal text", function()
		refusal_text_cases(helpers)
	end)

	helpers.describe("value check: consuming boundaries", function()
		consumer_cases(helpers)
	end)
end

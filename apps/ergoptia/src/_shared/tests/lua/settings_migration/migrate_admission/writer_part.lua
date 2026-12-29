--- _shared/tests/lua/settings_migration/migrate_admission/writer_part.lua

--- ==============================================================================
--- MODULE: Migration Admission: Who May Construct The Writer
--- DESCRIPTION:
--- Only the canonical writer module obtains the admission, and only once.
--- ==============================================================================

local function register_writer_construction(fx)
	local helpers, Engine, Writer, WRITER, with_field = fx.helpers, fx.Engine, fx.Writer, fx.WRITER, fx.with_field
	local quiet, capture, read_check = fx.quiet, fx.capture, fx.read_check

	--- Calls the factory from a chunk with a source name, from its body or from a function in it.
	local function call_from(source, inner, ...)
		local body = "local factory, origin, ports = ...; "
			.. (inner and "local function run() local a, b, c = factory(origin, ports); return a, b, c end; return run()"
				or "local a, b, c = factory(origin, ports); return a, b, c")
		return pcall(assert((loadstring or load)(body, source)), Engine.writer_admission_factory, ...)
	end
	local canonical = debug.getinfo(Writer.read_classified, "S").source
	local ORIGIN = "writer admission must originate in its canonical constructor"

	helpers.it("binds one writer built by the canonical module, once", function()
		local origin = {}
		local ok, engine, first, second = call_from(canonical, false, origin, quiet)
		helpers.assert_eq(ok, true)
		helpers.assert_true(rawequal(engine, Engine) and rawequal(first, capture) and rawequal(second, read_check),
			"the constructor receives the same checks")
		for _, again in ipairs({ origin, Writer }) do
			local called, detail = call_from(canonical, false, again, quiet)
			helpers.assert_eq(called, false)
			helpers.assert_true(tostring(detail):find("writer constructor was already issued", 1, true) ~= nil, tostring(detail))
		end
	end)

	helpers.it("keeps no writer alive that everybody else dropped", function()
		local held = setmetatable({}, { __mode = "k" })
		do
			local origin = {}
			held[origin] = true
			helpers.assert_eq((call_from(canonical, false, origin, quiet)), true)
		end
		collectgarbage("collect"); collectgarbage("collect")
		helpers.assert_eq(next(held), nil)
	end)

	helpers.it("refuses any other caller or shape", function()
		for _, case in ipairs({ { "@/elsewhere/writer.lua", false, {}, quiet }, { canonical, true, {}, quiet },
			{ canonical, false, "text", quiet }, { canonical, false, {}, "text" } }) do
			local called, detail = call_from(case[1], case[2], case[3], case[4])
			helpers.assert_eq(called, false)
			helpers.assert_true(tostring(detail):find(ORIGIN, 1, true) ~= nil, tostring(detail))
		end
	end)

	helpers.it("refuses to work through a writer it did not issue", function()
		with_field(package.loaded, WRITER, {}, function()
			local ok, detail = pcall(Engine.read_only_reason, "/virtual/never.toml")
			helpers.assert_eq(ok, false)
			helpers.assert_true(detail:find("migration writer was not issued by the constructor", 1, true) ~= nil, detail)
		end)
		-- Nor through one whose ports name another writer or no function.
		for _, issued in ipairs({ { {}, quiet, quiet }, { false, "text", quiet }, { false, quiet, "text" } }) do
			local origin = {}
			helpers.assert_eq((call_from(canonical, false, origin, function()
				return issued[1] or origin, issued[2], issued[3]
			end)), true)
			with_field(package.loaded, WRITER, origin, function()
				local ok, detail = pcall(Engine.read_only_reason, "/virtual/never.toml")
				helpers.assert_eq(ok, false)
				helpers.assert_true(detail:find("migration writer origin is invalid", 1, true) ~= nil, detail)
			end)
		end
	end)
end

--- Registers the vectors in a driver suite.
--- @param fx table See fixture.lua.
return function(fx)
	fx.helpers.describe("migration admission: who may construct the writer", function()
		register_writer_construction(fx)
	end)
end

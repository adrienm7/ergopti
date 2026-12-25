--- _shared/tests/lua/onboarding/publication_mutation_contract.lua

--- ==============================================================================
--- MODULE: Wizard Publication Guard Contract
--- DESCRIPTION:
--- Each guard of the wizard's publication receiver on its own: the canonical
--- inverse, every pinned provider and helper, the retained file record and the
--- private host stack. The inverse is replaced by a controlled one compiled
--- under the canonical source name, so its two ports answer what a case orders.
--- ==============================================================================

local Fixture = require("tests.lua.onboarding.publication_mutation_fixture")

--- What the receiver accepts as its inverse and ports.
local function construction_cases(helpers, F)
	local INVERSE, WRITER, CANONICAL, COHORT = F.INVERSE, F.WRITER, F.CANONICAL, F.COHORT
	local NEEDS, FORGED, compile, with_inverse = F.NEEDS, F.FORGED, F.compile, F.with_inverse
	local host, receiver, refused = F.host, F.receiver, F.refused
	helpers.it("accepts an inverse compiled under its canonical source", function()
		with_inverse(function()
			helpers.assert_eq(receiver(host()).ready(), true)
		end)
	end)

	helpers.it("accepts an inverse loaded through a path relative to the working directory", function()
		local directory = require("core.fs.engine.module_source_directory").capture()
		local source = debug.getinfo(require(INVERSE).for_current_writer, "S").source:sub(2)
		if source:sub(1, 1) ~= "/" then return end
		local _, depth = directory:gsub("[^/]+", "")
		local relative = "@" .. string.rep("../", depth) .. source:sub(2)
		local chunk = assert(compile(FORGED, relative))
		with_inverse(function(spec, _, Writer)
			package.loaded[INVERSE] = chunk(spec, Writer, INVERSE, WRITER)
			helpers.assert_eq(receiver(host()).ready(), true)
		end)
	end)

	helpers.it("refuses a factory from another source or inherited through a metatable", function()
		with_inverse(function(_, forged)
			local factory = forged.for_current_writer
			forged.for_current_writer = function() return factory() end
			refused(function() receiver(host()) end, CANONICAL)
			forged.for_current_writer = nil
			refused(function() receiver(host()) end, CANONICAL)
			setmetatable(forged, { __index = { for_current_writer = factory } })
			refused(function() receiver(host()) end, CANONICAL)
		end)
	end)

	helpers.it("refuses an inverse that does not belong to the current cohort", function()
		local function foreign() return true end
		local forges = {
			function(inverse, _, Writer) package.loaded[INVERSE] = {}; return inverse, Writer end,
			function(inverse, module, Writer) module.for_current_writer = foreign; return inverse, Writer end,
			function(inverse) return inverse, {} end,
			function(inverse, _, Writer) package.loaded[WRITER] = {}; return inverse, Writer end,
			function(_, _, Writer) return "inverse", Writer end,
			function(inverse, _, Writer) return setmetatable(inverse, {}), Writer end,
			function(inverse, _, Writer) inverse.settle_publication = nil; return inverse, Writer end,
			function(inverse, _, Writer) inverse.restore = nil; return inverse, Writer end,
			function(inverse, _, Writer) inverse.settle_publication = foreign; return inverse, Writer end,
			function(inverse, _, Writer) inverse.restore = foreign; return inverse, Writer end,
		}
		for index, forge in ipairs(forges) do
			with_inverse(function(spec)
				spec.forge = forge
				local err = tostring(helpers.assert_throws(function() receiver(host()) end, "case " .. index))
				helpers.assert_eq(err:sub(-#COHORT), COHORT, "case " .. index)
			end)
		end
	end)

	helpers.it("requires the native file and batch owners", function()
		with_inverse(function()
			refused(function() require("onboarding.engine.publication").new(nil) end, NEEDS)
			for _, breaking in ipairs({
				function(o) o.files = "files" end,
				function(o) o.files.read_with_status = nil end,
				function(o) o.write = "write" end,
				function(o) o.current = true end,
			}) do
				local h = host()
				breaking(h.options)
				refused(function() receiver(h) end, NEEDS)
			end
		end)
	end)
end

--- Every pinned provider, helper and admission.
local function pinned_owner_cases(helpers, F)
	local INVERSE, WRITER, PATH, UNSETTLED = F.INVERSE, F.WRITER, F.PATH, F.UNSETTLED
	local with_inverse, host, receiver = F.with_inverse, F.host, F.receiver
	helpers.it("withdraws readiness for each replaced file port and restores it", function()
		with_inverse(function()
			for _, name in ipairs({ "read_with_status", "write", "write_if_unchanged", "remove_if_unchanged",
				"remove_exact", "write_if_unchanged_admitted", "remove_if_unchanged_admitted" }) do
				local h = host()
				for _, port in ipairs({ "write", "write_if_unchanged", "remove_if_unchanged", "remove_exact",
					"write_if_unchanged_admitted", "remove_if_unchanged_admitted" }) do
					h.files[port] = function() end
				end
				local owner = receiver(h)
				local original = h.files[name]
				h.files[name] = function() end
				helpers.assert_eq(owner.ready(), false, name)
				helpers.assert_nil(owner.begin(), name)
				helpers.assert_eq({ owner.write(PATH, {}) }, { false, UNSETTLED }, name)
				helpers.assert_eq(#h.writes, 0, name)
				h.files[name] = original
				helpers.assert_eq(owner.ready(), true, name)
			end
		end)
	end)

	helpers.it("withdraws readiness for each replaced shared helper", function()
		with_inverse(function(spec, forged, Writer)
			local owner = receiver(host())
			local cases = {
				{ Writer, "retry_publication_cleanup" }, { Writer, "read_classified" },
				{ Writer, "publish_if_unchanged" }, { Writer, "remove_if_unchanged" },
				{ forged, "for_current_writer" }, { forged, "settle_publication" }, { forged, "restore" },
				{ spec.inverse, "settle_publication" }, { spec.inverse, "restore" },
				{ package.loaded, WRITER }, { package.loaded, INVERSE },
			}
			for _, case in ipairs(cases) do
				local holder, name = case[1], case[2]
				local original = holder[name]
				holder[name] = {}
				helpers.assert_eq(owner.ready(), false, name)
				holder[name] = original
				helpers.assert_eq(owner.ready(), true, name)
			end
		end)
	end)

	helpers.it("requires the host's literal admission", function()
		with_inverse(function()
			local h = host()
			local owner = receiver(h)
			for _, value in ipairs({ false, "yes" }) do
				h.admitted = value
				helpers.assert_eq(owner.ready(), false)
			end
			h.admitted = true
			h.on_current = function() error("host") end
			helpers.assert_eq(owner.ready(), false)
			h.on_current = nil
			helpers.assert_eq(owner.ready(), true)
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("wizard publication construction", function()
		construction_cases(helpers, F)
	end)

	helpers.describe("wizard publication pinned owners", function()
		pinned_owner_cases(helpers, F)
	end)

	require("tests.lua.onboarding.publication_write_mutation_contract")(helpers)
	require("tests.lua.onboarding.publication_settlement_mutation_contract")(helpers)
end

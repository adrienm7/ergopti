--- tests/unit/updater/engine/archive/artifact_steps.lua

--- ==============================================================================
--- MODULE: Native Artifact Steps
--- DESCRIPTION:
--- The transaction a caller runs against the modeled registry: reserve, stream,
--- verify, adopt, install and finish.
--- ==============================================================================

local World = require("tests.unit.updater.engine.archive.artifact_world")

local M = {}

M.META = { tag = "v1.2.3", download_url = "https://host/a.tar.gz", checksum_url = "https://host/a.sha256" }
M.ASSET = { key = "linux-amd64", version = "1.2.3", name = "ollama-linux-amd64.tar.zst",
	url = "https://github.com/ollama/ollama/releases/download/v1.2.3/ollama-linux-amd64.tar.zst",
	bytes = 3, sha256 = World.DIGEST }

local function lineage(world) return function() return world.source end end
local function phase(world) return function() return world.phase end end

--- Constructs the fixed updater registry and reserves one transfer.
function M.reserve(world)
	world.factory = assert(world.Output.native_artifact(World.BASENAME))
	world.transaction = {}
	world.brand, world.target = world.factory.reserve_transfer(M.META, world.transaction,
		lineage(world), phase(world), World.DEADLINE)
	return world
end

--- A master budget for the pinned flow.
function M.master(world)
	local master = { alive = true, limit = World.DEADLINE }
	master.current = function() return master.alive end
	master.deadline_ms = function()
		assert(not master.broken, "the master budget is gone")
		return master.limit
	end
	master.on_cancel = function(listener) master.listener = listener; return true end
	world.master = master
	return master
end

--- Constructs the pinned registry and reserves its transfer.
function M.reserve_pinned(world, asset)
	world.pinned = true
	world.factory = assert(world.Output.native_ollama_artifact(asset or M.ASSET))
	world.transaction = {}
	world.master = world.master or M.master(world)
	world.brand, world.target = world.factory.reserve_ollama(world.transaction, lineage(world),
		phase(world), world.master)
	return world
end

--- Streams three bytes through the reserved lease until the child has exited.
function M.stream(world)
	local producer = World.owner()
	world.producer = producer
	assert(world.lease:bind(world.ticket, { is_settled = producer.is_settled,
		on_settled = producer.on_settled }), "the reserved lease binds its producer")
	assert(world.lease:write(world.ticket, "abc", function() end))
	world.writes[#world.writes].ack(nil, 3)
	assert(world.lease:eof(world.ticket))
	producer.ack()
	return world
end

--- Starts the seal and adoption of the streamed archive.
function M.seal(world, expected, limit)
	world.operation = world.factory.seal_and_adopt(world.brand, world.ticket, expected,
		limit or World.HASH_DEADLINE, function(path, message, receipt)
			world.delivered[#world.delivered + 1] = { path = path, message = message, receipt = receipt }
			if world.on_delivered then world.on_delivered(world) end
		end)
	return world.operation
end

--- The hash owner settles, then answers.
function M.hashed(world, digest, err)
	world.hash.settled = true
	world.hash_request.done(digest, err)
	for _, listener in ipairs(world.hash.listeners) do listener() end
end

--- Binds the checksum, streams, seals and answers the hash. The descriptor is
--- closed afterwards but the deadline timer has not answered.
function M.verify(world)
	if not world.pinned then assert(world.factory.bind_checksum(world.brand, World.DIGEST)) end
	M.stream(world)
	M.seal(world, World.DIGEST)
	if world.hash_request then M.hashed(world, World.DIGEST) end
	return world
end

--- A committed artifact.
function M.commit(world)
	M.verify(world)
	world.timer.ack()
	return world
end

--- A committed artifact with an accepted local installation.
function M.installing(world)
	M.commit(M.reserve(world))
	world.execution = true
	world.token = world.factory.begin_install(world.brand, world.transaction, { "defaults" },
		function() return true end, function() return world.execution end)
	return world
end

--- A committed pinned artifact with an accepted local installation.
local function installing_pinned(world)
	M.commit(M.reserve_pinned(world))
	world.execution = true
	world.token = world.factory.begin_ollama_install(world.brand, world.transaction,
		function() return true end, function() return world.execution end)
	return world
end

--- Runs `body` over an accepted installation that records what it is told.
function M.run_installing(body, pinned)
	World.run(nil, function(world)
		if pinned then installing_pinned(world) else M.installing(world) end
		world.results, world.finished = {}, {}
		world.done = function(result) world.results[#world.results + 1] = result end
		body(world)
	end)
end

--- Asks for one reader child.
function M.feed(world, mode, callback)
	return world.factory.install_feed(world.token, mode or "extract", "/work", callback or world.done)
end

--- Ends the installation, keeping or discarding the artifact.
function M.finish(world, keep)
	return world.factory.finish_install(world.token, keep, function(result)
		world.finished[#world.finished + 1] = result
	end)
end

return M

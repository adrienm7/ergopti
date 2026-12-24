--- tests/manifests/ai_common.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, ai common
--- DESCRIPTION:
--- Test modules added for the AI code every driver shares.
--- ==============================================================================

return {
	"tests.unit.ai.engine.prediction.test_shared_prediction_behaviour",
	"tests.unit.ai.engine.test_shared_engine_behaviour",
	"tests.unit.ai.engine.test_shared_policy_behaviour",
}

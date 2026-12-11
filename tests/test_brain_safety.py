from core.brain import AdvancedBrain


def test_finance_does_not_fabricate_market_signals(tmp_path):
    brain = AdvancedBrain(knowledge_path=str(tmp_path / "knowledge.json"))
    result = brain.process_command("Analyze EURUSD")
    assert "disabled" in result.lower()
    assert "no market signal or trade" in result.lower()


def test_device_commands_never_claim_execution(tmp_path):
    brain = AdvancedBrain(knowledge_path=str(tmp_path / "knowledge.json"))
    result = brain.process_command("turn on the lights")
    assert "no device action was taken" in result.lower()


def test_search_does_not_claim_live_research(tmp_path):
    brain = AdvancedBrain(knowledge_path=str(tmp_path / "knowledge.json"))
    result = brain.process_command("research latest AI news")
    assert "no live sources were queried" in result.lower()


def test_learning_persists_only_when_explicitly_requested(tmp_path):
    path = tmp_path / "knowledge.json"
    brain = AdvancedBrain(knowledge_path=str(path))
    result = brain.process_command("learn I prefer concise status reports")
    assert "saved" in result.lower()
    assert path.is_file()
    restored = AdvancedBrain(knowledge_path=str(path))
    assert restored.get_stats()["knowledge_entries"] == 1


def test_remember_command_persists_explicit_note(tmp_path):
    path = tmp_path / "knowledge.json"
    brain = AdvancedBrain(knowledge_path=str(path))
    result = brain.process_command("remember I prefer the local-first setup")
    assert "saved" in result.lower()
    assert AdvancedBrain(knowledge_path=str(path)).get_stats()["knowledge_entries"] == 1



def test_knowledge_base_retention_is_bounded(tmp_path):
    brain = AdvancedBrain(knowledge_path=str(tmp_path / "knowledge.json"))
    brain.max_knowledge_entries = 100
    for index in range(105):
        brain._store_knowledge(f"note {index}")
    assert len(brain.knowledge_base) == 100

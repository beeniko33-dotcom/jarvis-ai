from core.conversations import ConversationStore


def test_conversation_turns_persist_in_user_assistant_order(tmp_path):
    db = tmp_path / "conversations.sqlite3"
    store = ConversationStore(str(db))
    store.append_turn("Hello JARVIS", "Hello. How can I help?")

    reopened = ConversationStore(str(db))
    messages = reopened.recent_messages()

    assert [item["role"] for item in messages] == ["user", "assistant"]
    assert [item["content"] for item in messages] == [
        "Hello JARVIS",
        "Hello. How can I help?",
    ]


def test_conversation_history_is_isolated_by_conversation_id(tmp_path):
    store = ConversationStore(str(tmp_path / "conversations.sqlite3"))
    store.append_turn("A user message", "A response", conversation_id="one")
    store.append_turn("B user message", "B response", conversation_id="two")

    assert [m["content"] for m in store.recent_messages("one")] == [
        "A user message",
        "A response",
    ]
    assert [m["content"] for m in store.recent_messages("two")] == [
        "B user message",
        "B response",
    ]


def test_conversation_limit_returns_latest_messages(tmp_path):
    store = ConversationStore(str(tmp_path / "conversations.sqlite3"))
    for index in range(4):
        store.append_turn(f"user {index}", f"assistant {index}")

    messages = store.recent_messages(limit=3)
    assert len(messages) == 3
    assert messages[-1]["content"] == "assistant 3"



def test_api_agent_persists_turns_across_instances(tmp_path, monkeypatch):
    import core.service as service

    db = tmp_path / "agent-conversations.sqlite3"
    monkeypatch.setenv("JARVIS_CONVERSATIONS_DB", str(db))
    monkeypatch.setattr(service, "VectorMemory", None)
    monkeypatch.setattr(service, "OLLAMA_AVAILABLE", False)

    first = service.SelfAwareAgent()
    first.process_command("what time is it?")
    assert [m["role"] for m in first.get_conversation()] == ["user", "assistant"]

    second = service.SelfAwareAgent()
    history = second.get_conversation()
    assert history[0]["content"] == "what time is it?"
    assert history[1]["role"] == "assistant"

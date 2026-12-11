import core.memory as memory_module


class FakeCollection:
    def __init__(self):
        self.records = {}

    def add(self, documents, metadatas, ids):
        for document, metadata, item_id in zip(documents, metadatas, ids):
            self.records[item_id] = {"document": document, "metadata": metadata}

    def count(self):
        return len(self.records)

    def get(self, include=None):
        ids = list(self.records)
        return {
            "ids": ids,
            "metadatas": [self.records[item_id]["metadata"] for item_id in ids],
        }

    def delete(self, ids):
        for item_id in ids:
            self.records.pop(item_id, None)

    def query(self, query_texts, n_results):
        docs = [record["document"] for record in self.records.values()]
        return {"documents": [docs[:n_results]]}


class FakeClient:
    def __init__(self):
        self.collection = FakeCollection()

    def get_or_create_collection(self, name, embedding_function=None):
        return self.collection


def test_vector_memory_accepts_string_metadata_and_prunes(monkeypatch, tmp_path):
    fake_client = FakeClient()
    monkeypatch.setattr(
        memory_module.chromadb,
        "PersistentClient",
        lambda path: fake_client,
    )
    monkeypatch.setattr(
        memory_module.embedding_functions,
        "DefaultEmbeddingFunction",
        lambda: object(),
    )
    monkeypatch.setenv("JARVIS_VECTOR_MEMORY_MAX_ENTRIES", "100")

    store = memory_module.VectorMemory(str(tmp_path / "vector-store"))
    store.add("first memory", "saved from a test")
    assert next(iter(fake_client.collection.records.values()))["metadata"]["note"] == "saved from a test"

    for index in range(104):
        store.add(f"memory {index}")

    assert fake_client.collection.count() <= 100
    assert store.query("memory", n_results=50)

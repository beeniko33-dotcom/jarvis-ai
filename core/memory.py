import os
import uuid
from datetime import datetime

import chromadb
from chromadb.utils import embedding_functions


class VectorMemory:
    def __init__(self, persist_dir=None):
        persist_dir = persist_dir or os.getenv("JARVIS_CHROMA_PATH", "./chroma_db")
        self.client = chromadb.PersistentClient(path=persist_dir)
        try:
            self.max_entries = max(100, min(int(os.getenv("JARVIS_VECTOR_MEMORY_MAX_ENTRIES", "5000")), 100000))
        except ValueError:
            self.max_entries = 5000
        self.embedding_fn = embedding_functions.DefaultEmbeddingFunction()
        self.collection = self.client.get_or_create_collection(
            "jarvis_memory",
            embedding_function=self.embedding_fn,
        )

    def add(self, text: str, metadata=None):
        if metadata is None:
            metadata = {}
        elif isinstance(metadata, str):
            metadata = {"note": metadata}
        elif not isinstance(metadata, dict):
            raise TypeError("metadata must be a dictionary, string, or None")

        safe_metadata = dict(metadata)
        safe_metadata.setdefault("timestamp", datetime.now().astimezone().isoformat())
        self.collection.add(
            documents=[text],
            metadatas=[safe_metadata],
            ids=[str(uuid.uuid4())],
        )
        self._prune_if_needed()

    def _prune_if_needed(self):
        count = self.collection.count()
        if count <= self.max_entries:
            return
        records = self.collection.get(include=["metadatas"])
        ids = records.get("ids", [])
        metadatas = records.get("metadatas", []) or []
        ordered = sorted(
            zip(ids, metadatas),
            key=lambda item: (item[1] or {}).get("timestamp", ""),
        )
        prune_target = max(1, self.max_entries - min(100, self.max_entries // 10))
        excess = count - prune_target
        stale_ids = [item[0] for item in ordered[:excess]]
        if stale_ids:
            self.collection.delete(ids=stale_ids)

    def query(self, query_text: str, n_results=5):
        if not query_text.strip():
            return []
        available = self.collection.count()
        if available <= 0:
            return []
        result_count = max(1, min(int(n_results), available))
        results = self.collection.query(
            query_texts=[query_text],
            n_results=result_count,
        )
        return results.get("documents", [[]])[0]

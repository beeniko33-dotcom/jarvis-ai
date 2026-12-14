import importlib.util
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1] / "termux" / "jarvis_local_api.py"

class StandaloneBackendTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        import os
        os.environ["HOME"] = cls.temp.name
        spec = importlib.util.spec_from_file_location("jarvis_local_api", MODULE)
        cls.api = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.api)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_greeting(self):
        self.assertIn("JARVIS local assistant is online", self.api.local_reply("hello"))

    def test_arithmetic(self):
        self.assertEqual(self.api.local_reply("12 * 8"), "The answer is 96.")

    def test_divide_by_zero(self):
        self.assertIn("undefined", self.api.local_reply("1 / 0"))

    def test_notes_persist(self):
        self.api.local_reply("remember call the team")
        self.assertIn("call the team", self.api.local_reply("show notes"))

    def test_financial_execution_is_blocked(self):
        self.assertIn("does not execute", self.api.local_reply("execute a forex trade"))

if __name__ == "__main__":
    unittest.main()

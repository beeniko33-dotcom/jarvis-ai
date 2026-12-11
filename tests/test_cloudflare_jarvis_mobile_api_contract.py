import unittest
from pathlib import Path


class CloudflareJarvisMobileApiContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.worker = Path("cloudflare/jarvis-mobile-api/src/index.ts").read_text()
        cls.schema = Path("cloudflare/jarvis-mobile-api/migrations/0001_messages.sql").read_text()
        cls.pairing_schema = Path("cloudflare/jarvis-mobile-api/migrations/0002_pairing_codes.sql").read_text()
        cls.flutter = Path("JarvisAppFlutter/lib/services/api_service.dart").read_text()

    def test_mobile_routes_match_flutter_client(self):
        for route in ('"/healthz"', '"/command"', '"/conversation"', '"/diagnostic"', '"/pair"'):
            self.assertIn(route, self.worker)
        self.assertIn("Uri.parse('$_baseUrl/healthz')", self.flutter)
        self.assertIn("Uri.parse('$_baseUrl/command')", self.flutter)
        self.assertIn("Uri.parse('$_baseUrl/conversation')", self.flutter)

    def test_private_routes_require_long_bearer_secret(self):
        self.assertIn("function authorized(request: Request, env: Env)", self.worker)
        self.assertIn("expected.length >= 32", self.worker)
        self.assertIn('return json({ detail: "Authentication required." }, 401, origin);', self.worker)

    def test_durable_conversation_storage_and_ai_binding(self):
        self.assertIn("env.DB.prepare", self.worker)
        self.assertIn("env.AI.run", self.worker)
        self.assertIn("CREATE TABLE IF NOT EXISTS messages", self.schema)
        self.assertIn("CHECK (role IN ('user', 'assistant'))", self.schema)

    def test_pairing_codes_are_hashed_single_use_and_expiring(self):
        self.assertIn("async function sha256Hex", self.worker)
        self.assertIn("UPDATE pairing_codes SET used = 1", self.worker)
        self.assertIn("expires_at > datetime('now')", self.worker)
        self.assertIn("CREATE TABLE IF NOT EXISTS pairing_codes", self.pairing_schema)

    def test_execution_boundaries_fail_closed(self):
        self.assertIn("Forex execution is disabled", self.worker)
        self.assertIn("External device and system actions are not connected", self.worker)
        self.assertIn("No command was executed", self.worker)

    def test_mobile_client_requires_real_remote_https_url(self):
        self.assertIn("Use HTTPS for a remote JARVIS API server.", self.flutter)
        self.assertIn("Set your deployed JARVIS HTTPS API URL in Connection settings.", self.flutter)


if __name__ == "__main__":
    unittest.main()

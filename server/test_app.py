import os
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch

os.environ.setdefault("FIREBASE_PROJECT_ID", "test-project")

import app as api


class ProgressApiTest(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        api.DATABASE_PATH = os.path.join(self.temp_dir.name, "progress.sqlite3")
        self.client = api.app.test_client()

    def tearDown(self):
        self.temp_dir.cleanup()

    @patch("app.verify_firebase_id_token", side_effect=lambda token: token)
    def test_progress_is_stored_by_verified_uid(self, _verify):
        saved = self.client.put(
            "/v1/progress",
            headers={"Authorization": "Bearer uid-a"},
            json={"data": {"version": 3, "favorites": {"karimen": ["q1"]}}},
        )
        self.assertEqual(saved.status_code, 200)

        loaded = self.client.get(
            "/v1/progress",
            headers={"Authorization": "Bearer uid-a"},
        )
        self.assertEqual(loaded.status_code, 200)
        self.assertEqual(loaded.json["data"]["favorites"]["karimen"], ["q1"])

        other_user = self.client.get(
            "/v1/progress",
            headers={"Authorization": "Bearer uid-b"},
        )
        self.assertEqual(other_user.status_code, 404)

    def put(self, body):
        return self.client.put(
            "/v1/progress", headers={"Authorization": "Bearer uid-a"}, json=body
        )

    def get(self):
        return self.client.get(
            "/v1/progress", headers={"Authorization": "Bearer uid-a"}
        )

    @patch("app.verify_firebase_id_token", side_effect=lambda token: token)
    def test_a_save_based_on_old_data_is_rejected(self, _verify):
        first = self.put({"data": {"n": 1}, "baseUpdatedAt": None}).json["updatedAt"]
        second = self.put({"data": {"n": 2}, "baseUpdatedAt": first})
        self.assertEqual(second.status_code, 200)

        for base in (first, None):
            stale = self.put({"data": {"n": 3}, "baseUpdatedAt": base})
            self.assertEqual(stale.status_code, 409)
            self.assertEqual(stale.json["data"], {"n": 2})
            self.assertEqual(stale.json["updatedAt"], second.json["updatedAt"])
        self.assertEqual(self.get().json["data"], {"n": 2})

    @patch("app.verify_firebase_id_token", side_effect=lambda token: token)
    def test_only_one_of_two_simultaneous_saves_succeeds(self, _verify):
        base = self.put({"data": {"n": 0}}).json["updatedAt"]

        def save(number):
            return api.app.test_client().put(
                "/v1/progress",
                headers={"Authorization": "Bearer uid-a"},
                json={"data": {"n": number}, "baseUpdatedAt": base},
            )

        with ThreadPoolExecutor(8) as executor:
            responses = list(executor.map(save, range(1, 9)))

        saved = [response for response in responses if response.status_code == 200]
        self.assertEqual(len(saved), 1)
        self.assertEqual(
            [response.status_code for response in responses].count(409), 7
        )
        self.assertEqual(self.get().json["updatedAt"], saved[0].json["updatedAt"])

    @patch("app.verify_firebase_id_token", side_effect=lambda token: token)
    def test_web_pages_without_a_base_version_can_still_save(self, _verify):
        self.put({"data": {"n": 1}})
        self.assertEqual(self.put({"data": {"n": 2}}).status_code, 200)
        self.assertEqual(self.get().json["data"], {"n": 2})

    @patch("app.verify_firebase_id_token", side_effect=lambda token: token)
    def test_a_save_succeeds_when_the_server_has_no_data(self, _verify):
        saved = self.put({"data": {"n": 1}, "baseUpdatedAt": "2026-01-01T00:00:00"})
        self.assertEqual(saved.status_code, 200)


if __name__ == "__main__":
    unittest.main()

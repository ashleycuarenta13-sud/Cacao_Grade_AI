"""Regression tests for CI-01: `auth.py` must import `re` for profile paths."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import auth  # noqa: E402


class ProfilePictureNormalizationTests(unittest.TestCase):
    def test_legacy_filename_is_normalized(self):
        self.assertEqual(
            auth._normalize_profile_picture("legacy-profile.jpg"),
            "/uploads/profile_pictures/legacy-profile.jpg",
        )

    def test_canonical_path_is_unchanged(self):
        value = "/uploads/profile_pictures/already.png"
        self.assertEqual(auth._normalize_profile_picture(value), value)

    def test_external_url_and_empty_value_are_preserved(self):
        self.assertEqual(
            auth._normalize_profile_picture("https://cdn.example.test/a.jpg"),
            "https://cdn.example.test/a.jpg",
        )
        self.assertEqual(auth._normalize_profile_picture(""), "")

    def test_profile_dict_uses_the_normalized_picture(self):
        row = [
            7,
            "Test Farmer",
            "farmer@example.test",
            "farmer",
            "",
            None,
            "old-avatar.PNG",  # profile_picture
            None,
            "",
            "",
            "",
            "",
            "",
            "",
            "",
            None,
            "",
            None,
            None,
            "",
        ]
        profile = auth._profile_dict(row)
        self.assertEqual(
            profile["profile_picture"],
            "/uploads/profile_pictures/old-avatar.PNG",
        )


if __name__ == "__main__":
    unittest.main()

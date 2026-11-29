import base64
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / '.github/scripts'))
from check_signing import NAMES, validate


class SigningConfigTests(unittest.TestCase):
    def test_missing_inputs_report_all_names(self):
        with self.assertRaises(ValueError) as error:
            validate({})
        for name in NAMES:
            self.assertIn(name, str(error.exception))

    def test_invalid_base64_does_not_disclose_value(self):
        env = dict.fromkeys(NAMES, 'private-password')
        with self.assertRaises(ValueError) as error:
            validate(env)
        self.assertNotIn('private-password', str(error.exception))

    def test_present_inputs_and_wrapped_base64(self):
        env = dict.fromkeys(NAMES, 'test-only')
        env[NAMES[0]] = base64.b64encode(b'test-keystore').decode() + '\n'
        validate(env)

    def test_empty_decoded_file(self):
        env = dict.fromkeys(NAMES, 'test-only')
        env[NAMES[0]] = ' \n'
        with self.assertRaises(ValueError):
            validate(env)

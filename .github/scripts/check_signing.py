"""Validate release inputs without printing secret values or writing a key file."""
import base64
import binascii
import os
import sys

NAMES = ("ANDROID_KEYSTORE_BASE64", "ANDROID_KEYSTORE_PASSWORD",
         "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD")


def validate(env):
    missing = [name for name in NAMES if not env.get(name)]
    if missing:
        raise ValueError("Missing repository Actions secrets: " + ", ".join(missing)
                         + ". See release/RELEASE.md for signing setup.")
    try:
        data = base64.b64decode("".join(env[NAMES[0]].split()), validate=True)
    except (ValueError, binascii.Error):
        raise ValueError("ANDROID_KEYSTORE_BASE64 must contain Base64-encoded keystore bytes") from None
    if not data:
        raise ValueError("ANDROID_KEYSTORE_BASE64 decodes to an empty file")


if __name__ == "__main__":
    try:
        validate(os.environ)
    except ValueError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        sys.exit(1)
    print("Signing inputs are present; the Android build will verify the key and passwords.")

"""Regenerate the extra name cases from the repository root.

Use Hypothesis 6.179.0 and Terraform 1.17.2. CI runs the committed HCL directly.
    python3 scripts/tests/generate_validation_rows.py
"""

from pathlib import Path
import string
import subprocess

from hypothesis import given, settings, strategies as st

SUITE = Path(__file__).resolve().parents[2] / "modules/wordpress-site/test-suites"
# Input, length, permitted interior alphabet, forbidden character.
CASES = (
    ("project_name", 24, string.ascii_lowercase + string.digits + "-", "_"),
    ("site_name", 22, string.ascii_lowercase + string.digits + "-", "."),
    ("name_discriminator", 4, string.ascii_lowercase + string.digits, "_"),
)


def generate():
    rows = []

    @settings(derandomize=True, max_examples=2, database=None, deadline=None)
    @given(st.data())
    def draw_names(data):
        for field, size, alphabet, invalid in CASES:
            middle = data.draw(st.text(alphabet, min_size=size - 2, max_size=size - 2))
            valid = "a" + middle + "9"
            pos = data.draw(st.integers(1, size - 2))
            broken = valid[:pos] + invalid + valid[pos + 1:]
            rows.append((field, valid, broken))

    draw_names()
    return rows


if __name__ == "__main__":
    target = SUITE / "validation-names.tftest.hcl"
    # Keep the same plan inputs as the hand-written boundary cases.
    header = (SUITE / "validation-inputs.tftest.hcl").read_text().split('run "', 1)[0]
    text = "# Regenerate with scripts/tests/generate_validation_rows.py.\n" + header
    for index, (field, valid, broken) in enumerate(generate()):
        text += f'''run "accept_{field}_{index}" {{
  command = plan
  variables {{ {field} = "{valid}" }}
}}

run "reject_{field}_{index}" {{
  command = plan
  variables {{ {field} = "{broken}" }}
  expect_failures = [var.{field}]
}}

'''
    target.write_text(text.rstrip() + "\n")
    subprocess.run(["terraform", "fmt", str(target)], check=True)

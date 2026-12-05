import json
import tempfile
import unittest
from pathlib import Path

from options import generate


class OptionsTest(unittest.TestCase):
    def test_groups_options_and_links_authored_guide(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            guide = root / "modules/nixos/services/networking/example/README.md"
            guide.parent.mkdir(parents=True)
            guide.write_text("# Example\n")
            source = root / "options.json"
            source.write_text(json.dumps({
                "fmf.services.networking.example.enable": {
                    "loc": ["fmf", "services", "networking", "example", "enable"],
                    "type": "boolean",
                    "description": "Enable the example service.",
                    "declarations": ["modules/nixos/services/networking/example/default.nix"],
                },
                "fmf.services.networking.example.port": {
                    "type": "port",
                },
                "fmf.services.networking.other.enable": {},
                "fmf.tools.git.enable": {},
            }))
            output = root / "generated"
            generate(source, output, root)
            page = output / "options/fmf/services/networking/example.md"
            text = page.read_text()
            self.assertIn("## `fmf.services.networking.example.enable`", text)
            self.assertIn("## `fmf.services.networking.example.port`", text)
            self.assertNotIn("fmf.services.networking.other", text)
            self.assertIn("## `fmf.services.networking.other.enable`", page.with_name("other.md").read_text())
            self.assertIn("## `fmf.tools.git.enable`", (output / "options/fmf/tools/git.md").read_text())
            self.assertIn("**Type:** boolean", text)
            self.assertIn("No description provided", text)
            self.assertIn("[Module guide](../../../../modules/nixos/services/networking/example/README.md)", text)
            self.assertNotIn("verified:", text)


if __name__ == "__main__":
    unittest.main()

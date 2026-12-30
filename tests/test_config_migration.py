import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import server


class ConfigMigrationTests(unittest.TestCase):
    def load_temporary_config(self, contents):
        temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(temporary_directory.cleanup)
        config_path = Path(temporary_directory.name) / ".env"
        config_path.write_text(contents, encoding="utf-8")
        with patch.object(server, "ENV_PATH", config_path):
            config = server.load_config()
        return config, config_path.read_text(encoding="utf-8")

    def test_every_example_setting_has_an_explanatory_comment(self):
        lines = Path(".env.example").read_text(encoding="utf-8").splitlines()
        setting_lines = [
            (index, line.partition("=")[0])
            for index, line in enumerate(lines)
            if line.partition("=")[0] in server.CONFIG_KEYS
        ]

        self.assertEqual({key for _, key in setting_lines}, set(server.CONFIG_KEYS))
        self.assertEqual(set(server.ENV_COMMENTS), set(server.CONFIG_KEYS))
        for index, key in setting_lines:
            self.assertGreater(index, 0, key)
            self.assertTrue(lines[index - 1].startswith("# "), key)

    def test_controller_migrates_legacy_addresses_to_player_fields(self):
        token = "t" * 32
        config, saved = self.load_temporary_config(
            "\n".join(
                (
                    'DEPLOY_ROLE="controller"',
                    'CONTROL_MODE="remote"',
                    'REMOTE_API_URL="http://agent.lan:8766"',
                    f'REMOTE_API_TOKEN="{token}"',
                    'AGENT_BIND="127.0.0.1"',
                    'AGENT_PORT="8766"',
                    'SERVER_IP="play.example.net"',
                    'SERVER_PORT="25566"',
                )
            )
        )

        self.assertEqual(config["GAME_AGENT_URL"], "http://agent.lan:8766")
        self.assertEqual(config["MINECRAFT_JOIN_HOST"], "play.example.net")
        self.assertEqual(config["MINECRAFT_JOIN_PORT"], "25566")
        self.assertEqual(config["MINECRAFT_STATUS_HOST"], "127.0.0.1")
        self.assertIn("GAME_AGENT_URL=", saved)
        self.assertIn("MINECRAFT_JOIN_HOST=", saved)
        self.assertNotIn("REMOTE_API_URL=", saved)
        self.assertNotIn("SERVER_IP=", saved)

    def test_game_server_migrates_legacy_address_to_local_status_probe(self):
        token = "t" * 32
        config, saved = self.load_temporary_config(
            "\n".join(
                (
                    'DEPLOY_ROLE="game-server"',
                    'CONTROL_MODE="local"',
                    'AGENT_BIND="0.0.0.0"',
                    'AGENT_PORT="8766"',
                    f'REMOTE_API_TOKEN="{token}"',
                    'SERVER_IP="127.0.0.1"',
                    'SERVER_PORT="25565"',
                )
            )
        )

        self.assertEqual(config["GAME_AGENT_BIND"], "0.0.0.0")
        self.assertEqual(config["MINECRAFT_STATUS_HOST"], "127.0.0.1")
        self.assertEqual(config["MINECRAFT_STATUS_PORT"], "25565")
        self.assertEqual(config["MINECRAFT_JOIN_HOST"], "127.0.0.1")
        self.assertIn("MINECRAFT_STATUS_HOST=", saved)
        keys = {line.partition("=")[0] for line in saved.splitlines() if "=" in line}
        self.assertNotIn("AGENT_BIND", keys)
        self.assertNotIn("SERVER_IP", keys)

    def test_changing_agent_url_requires_the_shared_token(self):
        config = {"GAME_AGENT_TOKEN": "t" * 32}

        server.authorize_agent_endpoint_change(config, "t" * 32)
        with self.assertRaisesRegex(ValueError, "shared game-agent token"):
            server.authorize_agent_endpoint_change(config, "wrong")
        with self.assertRaisesRegex(ValueError, "shared game-agent token"):
            server.authorize_agent_endpoint_change(config, "🔒" * 32)


if __name__ == "__main__":
    unittest.main()

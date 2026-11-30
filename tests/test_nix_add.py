import importlib.machinery
import importlib.util
import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import unittest

BIN_PATH = pathlib.Path(sys.argv.pop(1))


def load_module():
    loader = importlib.machinery.SourceFileLoader("nix_add", str(BIN_PATH))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = mod
    loader.exec_module(mod)
    return mod


MOD = load_module()


def make_fake_repo(root: pathlib.Path) -> pathlib.Path:
    repo = root / "nixos-config"
    (repo / "hosts" / "pangu").mkdir(parents=True)
    (repo / "hosts" / "gonggong").mkdir(parents=True)
    (repo / "modules" / "nixos" / "hardware").mkdir(parents=True)
    (repo / "modules" / "home-manager" / "programs").mkdir(parents=True)

    (repo / "flake.nix").write_text("{ outputs = _: {}; }\n", encoding="utf-8")
    (repo / "hosts" / "pangu" / "configuration.nix").write_text(
        """{ ... }: {
  imports = [
    ../../modules/nixos/bundle.nix
    ../../modules/nixos/desktop/bundle.nix
    ../../modules/nixos/hardware/logitech.nix
  ];
  services.flatpak.enable = true;
}
""",
        encoding="utf-8",
    )
    (repo / "hosts" / "pangu" / "home.nix").write_text(
        """{ ... }: {
  imports = [
    ../../modules/home-manager/bundle.nix
    ../../modules/home-manager/programs/vesktop.nix
    ../../modules/home-manager/programs/spicetify.nix
    ./packages.nix
  ];
  services.easyeffects.enable = true;
}
""",
        encoding="utf-8",
    )
    (repo / "hosts" / "pangu" / "packages.nix").write_text(
        """{ pkgs, ... }: {
  home.packages = with pkgs; [
    krita
    (reaper.override { jackLibrary = pipewire.jack; })
    pear-desktop
  ];
}
""",
        encoding="utf-8",
    )
    (repo / "hosts" / "gonggong" / "configuration.nix").write_text("{ ... }: {}\n", encoding="utf-8")
    (repo / "modules" / "nixos" / "hardware" / "logitech.nix").write_text("{}\n", encoding="utf-8")
    (repo / "modules" / "home-manager" / "programs" / "vesktop.nix").write_text("{}\n", encoding="utf-8")
    return repo


def make_fake_agy(root: pathlib.Path) -> tuple[pathlib.Path, pathlib.Path]:
    log_file = root / "agy-calls.jsonl"
    script = root / "fake-agy"
    script.write_text(
        f"""#!{sys.executable}
import json, os, sys

log_path = {str(log_file)!r}
with open(log_path, "a", encoding="utf-8") as fh:
    fh.write(json.dumps({{"cwd": os.getcwd(), "argv": sys.argv[1:]}}) + "\\n")

mode = os.environ.get("FAKE_AGY_MODE", "success")
if "--output-format" in sys.argv and "stream-json" in sys.argv:
    conv_id = os.environ.get("FAKE_CONV_ID", "11111111-2222-3333-4444-555555555555")
    print(json.dumps({{"event": "init", "conversation_id": conv_id, "init": {{"cwd": os.getcwd()}}}}), flush=True)
    print(json.dumps({{
        "event": "step_update",
        "step_update": {{
            "conversation_id": conv_id,
            "step_index": 1,
            "state": "ACTIVE",
            "step_type": "tool",
            "tool_name": "edit_file",
            "tool_info": {{"name": "edit_file", "parameters": {{"Path": os.path.join(os.getcwd(), "hosts/pangu/packages.nix")}}}},
        }},
    }}), flush=True)
    if mode == "escalate":
        resp = "Vesktop is already installed. Should I install official Discord too?\\n<!-- ADD_NEEDS_INTERACTIVE -->"
    elif mode == "error":
        print(json.dumps({{
            "event": "result",
            "result": {{"conversation_id": conv_id, "status": "ERROR", "response": "", "error": "boom", "duration_seconds": 0.4}},
        }}), flush=True)
        sys.exit(1)
    else:
        resp = "Added blender to hosts/pangu/packages.nix and switched."
    print(json.dumps({{
        "event": "result",
        "result": {{"conversation_id": conv_id, "status": "SUCCESS", "response": resp, "duration_seconds": 1.2}},
    }}), flush=True)
    sys.exit(0)

print("interactive-launched", flush=True)
""",
        encoding="utf-8",
    )
    script.chmod(script.stat().st_mode | stat.S_IXUSR)
    return script, log_file


class ParseArgsTests(unittest.TestCase):
    def test_flags_stop_before_natural_language(self):
        parsed = MOD.parse_args(["--host", "pangu", "support", "for", "-O3", "flag"])
        self.assertEqual(parsed.host, "pangu")
        self.assertEqual(parsed.request, "support for -O3 flag")

    def test_combined_short_flags_and_double_dash(self):
        parsed = MOD.parse_args(["-qv", "--", "--weird-name"])
        self.assertTrue(parsed.quick)
        self.assertTrue(parsed.verbose)
        self.assertEqual(parsed.request, "--weird-name")

    def test_quick_and_interactive_conflict(self):
        with self.assertRaises(ValueError):
            MOD.parse_args(["-q", "-i", "krita"])

    def test_invalid_effort_rejected(self):
        with self.assertRaises(ValueError):
            MOD.parse_args(["--effort", "turbo", "krita"])


class ClassifierAndContextTests(unittest.TestCase):
    def _make_ctx(self, repo: pathlib.Path, probes=None):
        host_packages = MOD.parse_packages_nix(repo / "hosts" / "pangu" / "packages.nix")
        cfg_i, cfg_f = MOD.parse_nix_imports_and_features(repo / "hosts" / "pangu" / "configuration.nix")
        hm_i, hm_f = MOD.parse_nix_imports_and_features(repo / "hosts" / "pangu" / "home.nix")
        return MOD.SystemContext(
            flake_root=repo,
            caller_cwd=repo,
            current_host="pangu",
            target_host="pangu",
            available_hosts=["gonggong", "pangu"],
            is_local_host=True,
            pangu_checkout=None,
            git_dirty=[],
            host_packages=host_packages,
            host_imports=sorted(set(cfg_i + hm_i)),
            host_features=sorted(set(cfg_f + hm_f)),
            available_modules=MOD.list_available_modules(repo),
            wayland_active=True,
            pangu_config_files=["compositor.json", "theme.json"],
            pangu_snippets={"compositor.json": {"rounding": 16}},
            default_audio_sink={"node.nick": "A50 Game"},
            easyeffects_presets={"output": ["A50", "A50 Gaming"]},
            package_probes=probes or [],
        )

    def test_package_nix_parsing_and_overlap(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = make_fake_repo(pathlib.Path(tmp))
            pkgs = MOD.parse_packages_nix(repo / "hosts" / "pangu" / "packages.nix")
            self.assertEqual(pkgs, ["krita", "reaper", "pear-desktop"])
            ctx = self._make_ctx(repo)
            self.assertIsNotNone(
                MOD.detect_overlap("discord", ctx.host_packages, ctx.host_imports, ctx.host_features)
            )
            self.assertIsNotNone(
                MOD.detect_overlap("spotify", ctx.host_packages, ctx.host_imports, ctx.host_features)
            )
            self.assertIsNone(
                MOD.detect_overlap("blender", ctx.host_packages, ctx.host_imports, ctx.host_features)
            )

    def test_routing_across_request_types(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = make_fake_repo(pathlib.Path(tmp))

            # 1. Clean new package -> quick
            ctx = self._make_ctx(
                repo,
                probes=[MOD.PackageProbe("blender", True, "3D suite", False, False, None)],
            )
            r = MOD.classify_request(MOD.parse_args(["blender"]), ctx)
            self.assertEqual((r.tier, r.mode), ("quick", "quick"))

            # 2. Overlapping package (discord vs vesktop) -> interactive
            ctx = self._make_ctx(
                repo,
                probes=[MOD.PackageProbe("discord", True, "Chat", False, False, "Vesktop")],
            )
            r = MOD.classify_request(MOD.parse_args(["discord"]), ctx)
            self.assertEqual((r.tier, r.mode), ("interactive", "interactive"))

            # 3. Exploratory music player -> interactive
            ctx = self._make_ctx(repo)
            r = MOD.classify_request(MOD.parse_args(["a", "good", "music", "player"]), ctx)
            self.assertEqual((r.tier, r.mode), ("interactive", "interactive"))

            # 4. Bass EQ for current headset -> interactive
            r = MOD.classify_request(
                MOD.parse_args(["a", "new", "bass", "eq", "to", "my", "current", "headset"]),
                ctx,
            )
            self.assertEqual((r.tier, r.mode), ("interactive", "interactive"))

            # 5. Rounded corners live tweak -> quick
            r = MOD.classify_request(
                MOD.parse_args(["more", "rounded", "corners", "to", "my", "windows"]),
                ctx,
            )
            self.assertEqual((r.tier, r.mode), ("quick", "quick"))

            # 6. Hardware support for Logitech A50 -> deep interactive
            r = MOD.classify_request(
                MOD.parse_args(["support", "for", "logitech", "a50"]),
                ctx,
            )
            self.assertEqual((r.tier, r.mode), ("deep", "interactive"))

            # 7. Forced --quick overrides deep
            r = MOD.classify_request(
                MOD.parse_args(["-q", "support", "for", "logitech", "a50"]),
                ctx,
            )
            self.assertEqual((r.tier, r.mode), ("quick", "quick"))


class EndToEndFakeAgyTests(unittest.TestCase):
    def _base_env(self, root: pathlib.Path, repo: pathlib.Path, fake_agy: pathlib.Path) -> dict[str, str]:
        pangu = root / "Pangu-Shell"
        pangu.mkdir(exist_ok=True)
        (pangu / "flake.nix").write_text("{}\n", encoding="utf-8")

        env = os.environ.copy()
        env.update(
            {
                "FLAKE": str(repo),
                "PANGU_SHELL_DIR": str(pangu),
                "XDG_STATE_HOME": str(root / "state"),
                "NIX_ADD_AGY_BIN": str(fake_agy),
                "NIX_ADD_SKIP_NIX_PROBE": "1",
                "NIX_ADD_SKIP_LIVE_PROBES": "1",
                "NO_COLOR": "1",
            }
        )
        return env

    def test_quick_mode_streams_uses_neon_high_and_saves_conversation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, log_file = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)

            proc = subprocess.run(
                [str(BIN_PATH), "--host", "pangu", "blender"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("Added blender", proc.stdout)
            self.assertIn("editing hosts/pangu/packages.nix", proc.stderr)

            calls = [json.loads(l) for l in log_file.read_text(encoding="utf-8").splitlines()]
            self.assertEqual(len(calls), 1)
            argv = calls[0]["argv"]
            self.assertIn("--agent", argv)
            self.assertIn("sys-integrator", argv)
            self.assertIn("--model", argv)
            self.assertIn("gemini-4-neon-high", argv)
            self.assertNotIn("--add-dir", argv)
            self.assertIn("--dangerously-skip-permissions", argv)
            self.assertIn("--output-format", argv)
            self.assertIn("stream-json", argv)
            self.assertEqual(pathlib.Path(calls[0]["cwd"]).resolve(), repo.resolve())

            state_file = root / "state" / "nix-add" / "last-conversation.json"
            self.assertTrue(state_file.is_file())
            saved = json.loads(state_file.read_text(encoding="utf-8"))
            self.assertEqual(saved["conversation_id"], "11111111-2222-3333-4444-555555555555")

    def test_quick_escalation_non_tty_returns_code_2_without_sentinel(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, _ = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)
            env["FAKE_AGY_MODE"] = "escalate"

            proc = subprocess.run(
                [str(BIN_PATH), "-q", "--host", "pangu", "discord"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 2)
            self.assertIn("Vesktop is already installed", proc.stdout)
            self.assertNotIn("ADD_NEEDS_INTERACTIVE", proc.stdout)

    def test_interactive_mode_clears_stale_conversation_and_passes_dry_run_plan_mode(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, log_file = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)

            state_file = root / "state" / "nix-add" / "last-conversation.json"
            state_file.parent.mkdir(parents=True)
            state_file.write_text(json.dumps({"conversation_id": "stale-id"}), encoding="utf-8")

            proc = subprocess.run(
                [str(BIN_PATH), "--host", "pangu", "--dry-run", "a", "good", "music", "player"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertFalse(state_file.exists())

            calls = [json.loads(l) for l in log_file.read_text(encoding="utf-8").splitlines()]
            argv = calls[0]["argv"]
            self.assertIn("-i", argv)
            self.assertIn("--add-dir", argv)
            self.assertIn("--mode", argv)
            self.assertIn("plan", argv)
            self.assertIn("gemini-4-neon-high", argv)
            prompt_idx = argv.index("-i") + 1
            self.assertIn("Apply Mode: dry-run", argv[prompt_idx])

    def test_continue_resumes_saved_conversation_id(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, log_file = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)

            state_file = root / "state" / "nix-add" / "last-conversation.json"
            state_file.parent.mkdir(parents=True)
            state_file.write_text(json.dumps({"conversation_id": "saved-conv-42"}), encoding="utf-8")

            proc = subprocess.run(
                [str(BIN_PATH), "--host", "pangu", "-c", "make", "it", "20"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            calls = [json.loads(l) for l in log_file.read_text(encoding="utf-8").splitlines()]
            argv = calls[0]["argv"]
            self.assertIn("--conversation", argv)
            self.assertIn("saved-conv-42", argv)
            self.assertIn("-i", argv)
            self.assertIn("make it 20", argv)

    def test_quick_escalation_tty_hands_off_conversation_id(self):
        import pty

        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, log_file = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)
            env["FAKE_AGY_MODE"] = "escalate"
            env["FAKE_CONV_ID"] = "escalate-conv-99"

            master_fd, slave_fd = pty.openpty()
            try:
                proc = subprocess.Popen(
                    [str(BIN_PATH), "-q", "--host", "pangu", "discord"],
                    env=env,
                    stdin=slave_fd,
                    stdout=slave_fd,
                    stderr=slave_fd,
                    close_fds=True,
                )
                os.close(slave_fd)
                slave_fd = -1
                chunks = []
                while True:
                    try:
                        data = os.read(master_fd, 4096)
                    except OSError:
                        break
                    if not data:
                        break
                    chunks.append(data)
                rc = proc.wait(timeout=10)
            finally:
                if slave_fd >= 0:
                    os.close(slave_fd)
                os.close(master_fd)

            output = b"".join(chunks).decode("utf-8", errors="replace")
            self.assertEqual(rc, 0, output)
            self.assertIn("interactive-launched", output)
            calls = [json.loads(l) for l in log_file.read_text(encoding="utf-8").splitlines()]
            self.assertEqual(len(calls), 2)
            self.assertIn("--output-format", calls[0]["argv"])
            self.assertIn("--conversation", calls[1]["argv"])
            self.assertIn("escalate-conv-99", calls[1]["argv"])

    def test_quick_error_returns_nonzero_and_prints_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            repo = make_fake_repo(root)
            fake_agy, _ = make_fake_agy(root)
            env = self._base_env(root, repo, fake_agy)
            env["FAKE_AGY_MODE"] = "error"

            proc = subprocess.run(
                [str(BIN_PATH), "-q", "--host", "pangu", "blender"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("boom", proc.stderr)


if __name__ == "__main__":
    unittest.main()

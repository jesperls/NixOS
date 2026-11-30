#!/usr/bin/env python3
"""Smart Antigravity-backed system integration CLI (`add` / `nix-add`)."""

from __future__ import annotations

import dataclasses
import json
import os
import pathlib
import re
import shutil
import signal
import socket
import subprocess
import sys
import time
from typing import Any

DEFAULT_MODEL = "gemini-4-neon-high"
AGENT_NAME = "sys-integrator"
ESCALATION_SENTINEL = "<!-- ADD_NEEDS_INTERACTIVE -->"

USAGE = """\
Usage: add [options] <request...>

Integrate packages, settings, hardware, audio presets, or shell features
into your NixOS system via Antigravity CLI (agy).

Options:
  -i, --interactive    Force interactive agy TUI session
  -q, --quick          Force inline headless execution
  -c, --continue       Continue the last `add` session (optional follow-up text)
  -n, --dry-run        Plan and inspect only; make no edits and do not switch
      --no-switch      Edit and verify config, but skip `nh os switch`
      --host HOST      Target host in hosts/ (default: current hostname)
      --model SLUG     Override agy model (default: gemini-4-neon-high)
      --effort LEVEL   Override reasoning effort (low|medium|high|xhigh|max)
  -v, --verbose        Show detailed tool details during inline execution
  -h, --help           Show this help message

Examples:
  add krita
  add discord
  add a good music player
  add more rounded corners to my windows
  add a new bass eq to my current headset
  add support for logitech a50
  add -c make the corners 20 instead
"""

# Overlap rules keyed by lowercase package/app token -> (module_or_pkg_substring, human label)
OVERLAP_RULES: dict[str, tuple[str, str]] = {
    "discord": ("vesktop", "Vesktop (Discord client with Vencord + Pangu theme)"),
    "discord-canary": ("vesktop", "Vesktop"),
    "discord-ptb": ("vesktop", "Vesktop"),
    "spotify": ("spicetify", "Spicetify (managed Spotify)"),
    "youtube-music": ("pear-desktop", "pear-desktop (YouTube Music)"),
    "ytmusic": ("pear-desktop", "pear-desktop (YouTube Music)"),
    "obs": ("programs/obs.nix", "OBS Studio Home Manager module"),
    "obs-studio": ("programs/obs.nix", "OBS Studio Home Manager module"),
    "firefox": ("programs/firefox.nix", "Firefox Home Manager module"),
    "easyeffects": ("easyeffects", "EasyEffects user service"),
}

DEEP_PATTERNS = (
    r"\bsupport\s+for\b",
    r"\b(udev|wireplumber|pipewire|alsa|kernel|driver|firmware|module)\b",
    r"\b(pangu|quickshell|qml|shader|hyprland|widget)\b",
    r"\b(nvidia|gpu|vulkan|cuda|bluetooth|webcam|camera|scanner|printer|tablet|stylus|controller)\b",
    r"\b(docker|container|nginx|systemd|daemon|service|server|vpn|tailscale|wireguard|ssh|wol|wake[- ]on[- ]lan)\b",
    r"\b(logitech|a50|scarlett|nuphy|vial|sunshine|dlna|pufferpanel|lazymc|flatpak|steam|gaming|proton)\b",
)

INTERACTIVE_PATTERNS = (
    r"\b(a\s+good|the\s+best|best|recommend|suggest|alternative\s+to|something\s+(for|to)|some\s+kind\s+of|which)\b",
    r"\b(music\s+player|audio\s+player|media\s+player|video\s+editor|photo\s+editor|note\s+app|text\s+editor|browser|terminal|file\s+manager)\b",
    r"\b(eq|equalizer|bass|treble|sound\s+profile|audio\s+profile|headset|headphones|mic|microphone)\b",
)

LIVE_TWEAK_PATTERNS = (
    r"\b(rounded\s+corners?|corner\s+radius|rounding|gaps?|border\s*(size|width|color)?|blur|shadow|opacity|font\s*size|oled|light\s*mode|dark\s*mode|night\s*light)\b",
    r"\b(alias|shortcut|keybind)\b",
    r"\bport\s+\d+\b",
)

AUDIO_KEYWORDS = (
    "audio",
    "eq",
    "equalizer",
    "bass",
    "treble",
    "headset",
    "headphone",
    "headphones",
    "mic",
    "microphone",
    "speaker",
    "sound",
    "pipewire",
    "wireplumber",
    "easyeffects",
    "preset",
    "a50",
    "scarlett",
    "volume",
)

DESKTOP_KEYWORDS = (
    "corner",
    "corners",
    "round",
    "rounding",
    "gap",
    "gaps",
    "border",
    "blur",
    "shadow",
    "window",
    "windows",
    "bar",
    "dock",
    "notch",
    "theme",
    "font",
    "oled",
    "light",
    "dark",
    "wallpaper",
    "pangu",
    "hyprland",
    "monitor",
    "workspace",
    "osd",
    "lockscreen",
    "night light",
)

PKG_TOKEN_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$")


@dataclasses.dataclass
class ParsedArgs:
    request: str = ""
    interactive: bool = False
    quick: bool = False
    cont: bool = False
    dry_run: bool = False
    no_switch: bool = False
    host: str | None = None
    model: str | None = None
    effort: str | None = None
    verbose: bool = False
    help: bool = False


@dataclasses.dataclass
class PackageProbe:
    token: str
    exists: bool | None
    description: str | None
    already_in_packages: bool
    on_path: bool
    overlap: str | None


@dataclasses.dataclass
class SystemContext:
    flake_root: pathlib.Path
    caller_cwd: pathlib.Path
    current_host: str
    target_host: str
    available_hosts: list[str]
    is_local_host: bool
    pangu_checkout: pathlib.Path | None
    git_dirty: list[str]
    host_packages: list[str]
    host_imports: list[str]
    host_features: list[str]
    available_modules: list[str]
    wayland_active: bool
    pangu_config_files: list[str]
    pangu_snippets: dict[str, Any]
    default_audio_sink: dict[str, str]
    easyeffects_presets: dict[str, list[str]]
    package_probes: list[PackageProbe]


@dataclasses.dataclass
class RouteDecision:
    tier: str  # "quick" | "interactive" | "deep"
    mode: str  # "quick" | "interactive"
    reason: str


def use_color(stream: Any) -> bool:
    if os.environ.get("NO_COLOR"):
        return False
    return hasattr(stream, "isatty") and stream.isatty()


def style(text: str, code: str, stream: Any = sys.stderr) -> str:
    if not use_color(stream):
        return text
    return f"\033[{code}m{text}\033[0m"


def parse_args(argv: list[str]) -> ParsedArgs:
    """Parse flags strictly before the natural-language request begins."""
    parsed = ParsedArgs()
    i = 0
    n = len(argv)

    def take_value(flag: str, inline: str | None) -> str:
        nonlocal i
        if inline is not None:
            return inline
        if i + 1 >= n:
            raise ValueError(f"Missing value for {flag}")
        i += 1
        return argv[i]

    while i < n:
        arg = argv[i]
        if arg == "--":
            i += 1
            break
        if not arg.startswith("-") or arg == "-":
            break

        flag, inline = (arg.split("=", 1) + [None])[:2] if "=" in arg else (arg, None)

        if flag in ("-h", "--help"):
            parsed.help = True
            return parsed
        if flag in ("-i", "--interactive"):
            parsed.interactive = True
        elif flag in ("-q", "--quick"):
            parsed.quick = True
        elif flag in ("-c", "--continue"):
            parsed.cont = True
        elif flag in ("-n", "--dry-run"):
            parsed.dry_run = True
        elif flag == "--no-switch":
            parsed.no_switch = True
        elif flag in ("-v", "--verbose"):
            parsed.verbose = True
        elif flag == "--host":
            parsed.host = take_value(flag, inline)
        elif flag == "--model":
            parsed.model = take_value(flag, inline)
        elif flag == "--effort":
            val = take_value(flag, inline)
            if val not in ("low", "medium", "high", "xhigh", "max"):
                raise ValueError(f"Invalid --effort value: {val}")
            parsed.effort = val
        elif flag.startswith("-") and not flag.startswith("--") and len(flag) > 2:
            # Combined short flags such as -qv or -cn
            for ch in flag[1:]:
                if ch == "i":
                    parsed.interactive = True
                elif ch == "q":
                    parsed.quick = True
                elif ch == "c":
                    parsed.cont = True
                elif ch == "n":
                    parsed.dry_run = True
                elif ch == "v":
                    parsed.verbose = True
                elif ch == "h":
                    parsed.help = True
                    return parsed
                else:
                    raise ValueError(f"Unknown option: -{ch}")
        else:
            raise ValueError(f"Unknown option: {arg}")
        i += 1

    if parsed.quick and parsed.interactive:
        raise ValueError("Cannot combine --quick (-q) and --interactive (-i)")

    parsed.request = " ".join(argv[i:]).strip()
    return parsed


def resolve_flake_root(caller_cwd: pathlib.Path) -> pathlib.Path:
    candidates: list[pathlib.Path] = []
    if env_flake := os.environ.get("FLAKE"):
        candidates.append(pathlib.Path(env_flake).expanduser())
    candidates.append(caller_cwd)
    candidates.extend(caller_cwd.parents)
    candidates.append(pathlib.Path.home() / "nixos-config")

    seen: set[pathlib.Path] = set()
    for candidate in candidates:
        resolved = candidate.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        if (resolved / "flake.nix").is_file() and (resolved / "hosts").is_dir():
            return resolved
    raise FileNotFoundError(
        "Could not locate nixos-config repository (set $FLAKE or checkout at ~/nixos-config)."
    )


def resolve_pangu_checkout() -> pathlib.Path | None:
    candidates: list[pathlib.Path] = []
    if env_dir := os.environ.get("PANGU_SHELL_DIR"):
        candidates.append(pathlib.Path(env_dir).expanduser())
    candidates.append(pathlib.Path.home() / "Source" / "Pangu-Shell")
    for candidate in candidates:
        if (candidate / "flake.nix").is_file():
            return candidate.resolve()
    return None


def state_file_path() -> pathlib.Path:
    base = pathlib.Path(
        os.environ.get("XDG_STATE_HOME", str(pathlib.Path.home() / ".local" / "state"))
    )
    return base / "nix-add" / "last-conversation.json"


def save_last_conversation(conversation_id: str, host: str, request: str) -> None:
    if not conversation_id:
        return
    path = state_file_path()
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "conversation_id": conversation_id,
            "host": host,
            "request": request,
            "timestamp": int(time.time()),
        }
        tmp = path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, path)
    except OSError:
        pass


def clear_last_conversation() -> None:
    try:
        state_file_path().unlink(missing_ok=True)
    except OSError:
        pass


def load_last_conversation() -> dict[str, Any] | None:
    path = state_file_path()
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("conversation_id"), str):
            return data
    except (OSError, json.JSONDecodeError):
        pass
    return None


def _run_quick_cmd(args: list[str], timeout: float = 2.0, cwd: pathlib.Path | None = None) -> tuple[int, str]:
    try:
        proc = subprocess.run(
            args,
            cwd=str(cwd) if cwd else None,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, proc.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def parse_packages_nix(path: pathlib.Path) -> list[str]:
    if not path.is_file():
        return []
    text = path.read_text(encoding="utf-8", errors="replace")
    match = re.search(r"home\.packages\s*=\s*(?:with\s+pkgs;\s*)?\[(.*?)\];", text, re.S)
    if not match:
        return []
    body = match.group(1)
    pkgs: list[str] = []
    for raw_line in body.splitlines():
        line = raw_line.split("#", 1)[0].strip()
        if not line:
            continue
        # Handles plain `krita`, `pkgs.krita`, and `(reaper.override { ... })`
        m = re.match(r"^\(?\s*(?:pkgs\.)?([A-Za-z0-9_][A-Za-z0-9._-]*?)(?:\.override\b|\s|$|\))", line)
        if m:
            pkgs.append(m.group(1))
    return pkgs


def parse_nix_imports_and_features(path: pathlib.Path) -> tuple[list[str], list[str]]:
    if not path.is_file():
        return [], []
    text = path.read_text(encoding="utf-8", errors="replace")
    imports: list[str] = []
    for m in re.finditer(r"(?:\.\./|\./)([A-Za-z0-9_./-]+\.nix)\b", text):
        rel = m.group(1)
        if "modules/" in rel:
            rel = rel[rel.index("modules/") :]
        imports.append(rel)

    features: list[str] = []
    for m in re.finditer(
        r"\b((?:services|programs|hardware)\.[A-Za-z0-9_.-]+)\s*=\s*(?:\{[^}]*?enable\s*=\s*true|true\b)",
        text,
        re.S,
    ):
        features.append(m.group(1))
    return imports, features


def list_available_modules(flake_root: pathlib.Path) -> list[str]:
    found: list[str] = []
    for rel_dir in (
        "modules/nixos/hardware",
        "modules/nixos/programs",
        "modules/nixos/services",
        "modules/home-manager/programs",
        "modules/home-manager/services",
    ):
        d = flake_root / rel_dir
        if not d.is_dir():
            continue
        for entry in sorted(d.glob("*.nix")):
            found.append(f"{rel_dir}/{entry.name}")
    return found


def extract_package_candidates(request: str) -> list[str]:
    """Return candidate nixpkgs attr names if the request looks like a simple package install."""
    if not request:
        return []
    lower = request.lower().strip()
    # Allow optional polite prefixes like "package krita" or "install krita"
    cleaned = re.sub(r"^(?:install|package|packages|app|program)\s+", "", lower)
    tokens = [t.strip(",") for t in cleaned.split() if t.strip(",")]
    if not (1 <= len(tokens) <= 3):
        return []
    # Reject natural-language phrasing with articles/prepositions/pronouns
    stopwords = {
        "a",
        "an",
        "the",
        "my",
        "to",
        "for",
        "with",
        "in",
        "on",
        "of",
        "new",
        "more",
        "less",
        "good",
        "best",
        "better",
        "some",
        "support",
        "config",
        "setting",
        "settings",
        "alias",
        "keybind",
        "shortcut",
        "port",
        "rounded",
        "corners",
        "windows",
        "bass",
        "eq",
        "headset",
    }
    if any(t in stopwords for t in tokens):
        return []
    if all(PKG_TOKEN_RE.match(t) for t in tokens):
        return tokens
    return []


def detect_overlap(token: str, host_packages: list[str], host_imports: list[str], host_features: list[str]) -> str | None:
    rule = OVERLAP_RULES.get(token.lower())
    if not rule:
        return None
    needle, label = rule
    haystack = " ".join(host_packages + host_imports + host_features).lower()
    if needle.lower() in haystack:
        return label
    return None


def probe_packages(
    tokens: list[str],
    flake_root: pathlib.Path,
    target_host: str,
    host_packages: list[str],
    host_imports: list[str],
    host_features: list[str],
    is_local_host: bool,
) -> list[PackageProbe]:
    skip_nix = os.environ.get("NIX_ADD_SKIP_NIX_PROBE") == "1"
    pkg_set = {p.lower() for p in host_packages}
    probes: list[PackageProbe] = []

    for tok in tokens:
        already = tok.lower() in pkg_set
        on_path = bool(is_local_host and shutil.which(tok))
        overlap = detect_overlap(tok, host_packages, host_imports, host_features)
        exists: bool | None = None
        desc: str | None = None

        if not skip_nix:
            expr = f"{flake_root}#nixosConfigurations.{target_host}.pkgs.{tok}.meta.description"
            rc, out = _run_quick_cmd(["nix", "eval", "--raw", expr], timeout=4.0)
            if rc == 0:
                exists = True
                desc = out.splitlines()[0][:140] if out else ""
            else:
                # Some packages have no meta.description; check .drvPath as fallback
                drv_expr = f"{flake_root}#nixosConfigurations.{target_host}.pkgs.{tok}.drvPath"
                rc2, _ = _run_quick_cmd(["nix", "eval", "--raw", drv_expr], timeout=3.0)
                exists = rc2 == 0

        probes.append(
            PackageProbe(
                token=tok,
                exists=exists,
                description=desc,
                already_in_packages=already,
                on_path=on_path,
                overlap=overlap,
            )
        )
    return probes


def gather_live_pangu_snippets(request_lower: str) -> tuple[list[str], dict[str, Any]]:
    cfg_dir = pathlib.Path.home() / ".config" / "pangu" / "config"
    if not cfg_dir.is_dir():
        return [], {}
    files = sorted(p.name for p in cfg_dir.glob("*.json"))
    snippets: dict[str, Any] = {}
    if not any(k in request_lower for k in DESKTOP_KEYWORDS):
        return files, snippets

    def read_keys(filename: str, keys: tuple[str, ...]) -> dict[str, Any]:
        p = cfg_dir / filename
        if not p.is_file():
            return {}
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return {}
        return {k: data[k] for k in keys if k in data}

    comp = read_keys(
        "compositor.json",
        (
            "rounding",
            "syncRoundness",
            "gapsIn",
            "gapsOut",
            "borderSize",
            "blurEnabled",
            "blurSize",
            "blurPasses",
            "shadowEnabled",
        ),
    )
    if comp:
        comp.setdefault("syncRoundness", False)
        snippets["compositor.json"] = comp

    theme = read_keys(
        "theme.json",
        ("roundness", "enableCorners", "font", "fontSize", "monoFont", "oledMode", "lightMode", "dynamicColors"),
    )
    if theme:
        snippets["theme.json"] = theme

    return files, snippets


def gather_live_audio_state(request_lower: str) -> tuple[dict[str, str], dict[str, list[str]]]:
    if not any(k in request_lower for k in AUDIO_KEYWORDS):
        return {}, {}

    sink: dict[str, str] = {}
    rc, out = _run_quick_cmd(["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"], timeout=1.5)
    if rc == 0 and out:
        for line in out.splitlines():
            for key in ("node.name", "node.description", "node.nick"):
                m = re.search(rf'\b{re.escape(key)}\s*=\s*"([^"]+)"', line)
                if m:
                    sink[key] = m.group(1)

    presets: dict[str, list[str]] = {}
    ee_base = pathlib.Path.home() / ".local" / "share" / "easyeffects"
    for direction in ("output", "input"):
        d = ee_base / direction
        if d.is_dir():
            names = sorted(p.stem for p in d.glob("*.json"))
            if names:
                presets[direction] = names
    return sink, presets


def gather_context(
    request: str,
    flake_root: pathlib.Path,
    caller_cwd: pathlib.Path,
    target_host_override: str | None = None,
) -> SystemContext:
    available_hosts = sorted(
        d.name for d in (flake_root / "hosts").iterdir() if d.is_dir() and (d / "configuration.nix").is_file()
    )
    current_host = socket.gethostname()
    target_host = target_host_override or current_host
    if target_host not in available_hosts:
        raise ValueError(
            f"Unknown host '{target_host}'. Available hosts in {flake_root / 'hosts'}: {', '.join(available_hosts)}"
        )
    is_local_host = target_host == current_host

    host_dir = flake_root / "hosts" / target_host
    host_packages = parse_packages_nix(host_dir / "packages.nix")
    cfg_imports, cfg_features = parse_nix_imports_and_features(host_dir / "configuration.nix")
    hm_imports, hm_features = parse_nix_imports_and_features(host_dir / "home.nix")
    host_imports = sorted(set(cfg_imports + hm_imports))
    host_features = sorted(set(cfg_features + hm_features))
    available_modules = list_available_modules(flake_root)

    _, git_out = _run_quick_cmd(["git", "-C", str(flake_root), "status", "--porcelain"], timeout=2.0)
    git_dirty = [line for line in git_out.splitlines() if line.strip()][:20]

    skip_live = os.environ.get("NIX_ADD_SKIP_LIVE_PROBES") == "1" or not is_local_host
    wayland_active = False
    pangu_files: list[str] = []
    pangu_snippets: dict[str, Any] = {}
    default_sink: dict[str, str] = {}
    ee_presets: dict[str, list[str]] = {}

    if not skip_live:
        wayland_active = bool(os.environ.get("WAYLAND_DISPLAY") or os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"))
        req_lower = request.lower()
        pangu_files, pangu_snippets = gather_live_pangu_snippets(req_lower)
        default_sink, ee_presets = gather_live_audio_state(req_lower)

    candidates = extract_package_candidates(request)
    probes = (
        probe_packages(
            candidates,
            flake_root,
            target_host,
            host_packages,
            host_imports,
            host_features,
            is_local_host,
        )
        if candidates
        else []
    )

    return SystemContext(
        flake_root=flake_root,
        caller_cwd=caller_cwd,
        current_host=current_host,
        target_host=target_host,
        available_hosts=available_hosts,
        is_local_host=is_local_host,
        pangu_checkout=resolve_pangu_checkout(),
        git_dirty=git_dirty,
        host_packages=host_packages,
        host_imports=host_imports,
        host_features=host_features,
        available_modules=available_modules,
        wayland_active=wayland_active,
        pangu_config_files=pangu_files,
        pangu_snippets=pangu_snippets,
        default_audio_sink=default_sink,
        easyeffects_presets=ee_presets,
        package_probes=probes,
    )


def classify_request(args: ParsedArgs, ctx: SystemContext) -> RouteDecision:
    if args.quick:
        return RouteDecision(tier="quick", mode="quick", reason="forced via --quick")
    if args.interactive:
        return RouteDecision(tier="interactive", mode="interactive", reason="forced via --interactive")
    if not args.request:
        return RouteDecision(tier="interactive", mode="interactive", reason="interactive session requested")

    req_lower = args.request.lower().strip()
    words = req_lower.split()

    # 1. Package-candidate path
    if ctx.package_probes:
        overlaps = [p for p in ctx.package_probes if p.overlap]
        if overlaps:
            return RouteDecision(
                tier="interactive",
                mode="interactive",
                reason=f"overlaps with existing {overlaps[0].overlap}",
            )
        unknown = [p for p in ctx.package_probes if p.exists is False]
        if unknown:
            return RouteDecision(
                tier="interactive",
                mode="interactive",
                reason=f"'{unknown[0].token}' not found directly in nixpkgs",
            )
        already = [p for p in ctx.package_probes if p.already_in_packages and p.on_path]
        if already and len(already) == len(ctx.package_probes):
            return RouteDecision(
                tier="interactive",
                mode="interactive",
                reason=f"'{already[0].token}' is already installed",
            )
        return RouteDecision(
            tier="quick",
            mode="quick",
            reason="verified nixpkgs package",
        )

    # 2. Exploratory / subjective / audio EQ requests -> interactive
    if any(re.search(pat, req_lower) for pat in INTERACTIVE_PATTERNS):
        return RouteDecision(
            tier="interactive",
            mode="interactive",
            reason="exploratory or preference-driven request",
        )

    # 3. Direct, bounded live desktop / alias / port tweaks -> quick (with auto-escalation safety net)
    if len(words) <= 12 and any(re.search(pat, req_lower) for pat in LIVE_TWEAK_PATTERNS):
        if not any(re.search(pat, req_lower) for pat in DEEP_PATTERNS):
            return RouteDecision(
                tier="quick",
                mode="quick",
                reason="direct configuration tweak",
            )

    # 4. Hardware, system services, Pangu-Shell dev, or long complex prompts -> deep interactive
    if len(words) > 18 or any(re.search(pat, req_lower) for pat in DEEP_PATTERNS):
        return RouteDecision(
            tier="deep",
            mode="interactive",
            reason="hardware, system service, or multi-component feature",
        )

    # 5. Short unambiguous requests default to quick (and escalate automatically if agent finds nuance)
    if len(words) <= 8 and "?" not in req_lower:
        return RouteDecision(
            tier="quick",
            mode="quick",
            reason="concise request (auto-escalates if clarification is needed)",
        )

    return RouteDecision(
        tier="interactive",
        mode="interactive",
        reason="open-ended request",
    )


def build_prompt(args: ParsedArgs, ctx: SystemContext, route: RouteDecision) -> str:
    if args.dry_run:
        apply_mode = "dry-run"
    elif args.no_switch or not ctx.is_local_host:
        apply_mode = "no-switch"
    else:
        apply_mode = "apply"

    lines: list[str] = [
        f"User Request: {args.request}",
        f"Execution Mode: {route.tier}",
        f"Apply Mode: {apply_mode}",
        f"Target Host: {ctx.target_host} (local: {'yes' if ctx.is_local_host else 'no'}, current: {ctx.current_host})",
        f"Flake Root: {ctx.flake_root}",
    ]
    if ctx.caller_cwd != ctx.flake_root:
        lines.append(f"Caller CWD: {ctx.caller_cwd}")
    if ctx.pangu_checkout:
        lines.append(f"Pangu-Shell Checkout: {ctx.pangu_checkout}")

    if ctx.git_dirty:
        dirty_files = [entry[3:].strip() if len(entry) > 3 else entry.strip() for entry in ctx.git_dirty]
        preview = ", ".join(dirty_files[:8])
        extra = f" (+{len(dirty_files) - 8} more)" if len(dirty_files) > 8 else ""
        lines.append(f"Pre-existing Uncommitted Git Files (DO NOT disturb): {preview}{extra}")
    else:
        lines.append("Git Working Tree: clean")

    if ctx.host_imports:
        compact_mods = sorted(
            {
                pathlib.Path(m).stem
                for m in ctx.host_imports
                if pathlib.Path(m).stem not in ("bundle", "hardware-configuration", "home", "packages")
            }
        )
        if compact_mods:
            lines.append(f"Host Modules ({ctx.target_host}): {', '.join(compact_mods)}")
    if ctx.host_features:
        lines.append(f"Host Enabled Services: {', '.join(ctx.host_features)}")

    if ctx.package_probes:
        lines.append("Pre-flight Package Probe:")
        for p in ctx.package_probes:
            bits = [f"attr={p.token}"]
            if p.exists is True:
                bits.append(f"nixpkgs=found ({p.description or 'no description'})")
            elif p.exists is False:
                bits.append("nixpkgs=NOT_FOUND")
            if p.already_in_packages:
                bits.append("already_in_packages.nix=yes")
            if p.on_path:
                bits.append("on_PATH=yes")
            if p.overlap:
                bits.append(f"OVERLAP={p.overlap}")
            lines.append("  - " + "; ".join(bits))

    if ctx.is_local_host:
        lines.append(
            f"Live Session: wayland={'yes' if ctx.wayland_active else 'no'}, "
            f"pangu_config={'present' if ctx.pangu_config_files else 'absent'}"
        )
        if ctx.pangu_snippets:
            lines.append(f"Current Pangu Config Snapshot: {json.dumps(ctx.pangu_snippets, separators=(',', ':'))}")
        if ctx.default_audio_sink:
            lines.append(
                f"Default Audio Sink: {json.dumps(ctx.default_audio_sink, separators=(',', ':'))}"
            )
        if ctx.easyeffects_presets:
            lines.append(
                f"Existing EasyEffects Presets: {json.dumps(ctx.easyeffects_presets, separators=(',', ':'))}"
            )

    if route.mode == "quick":
        lines.append(
            f"Quick-Mode Rule: If this request needs user clarification, has an overlap/choice, "
            f"or is more complex than a quick change, make NO speculative edits, explain concisely, "
            f"and end with {ESCALATION_SENTINEL} on its own final line."
        )

    return "\n".join(lines)


def find_agy_bin() -> str:
    if env_bin := os.environ.get("NIX_ADD_AGY_BIN"):
        return env_bin
    found = shutil.which("agy")
    if not found:
        raise FileNotFoundError(
            "Could not find `agy` (Antigravity CLI) on PATH. Install `antigravity-cli` and authenticate with `agy`."
        )
    return found


def build_common_agy_flags(
    args: ParsedArgs,
    ctx: SystemContext,
    *,
    include_agent: bool = True,
    include_pangu_dir: bool = True,
    use_plan_mode: bool = True,
) -> list[str]:
    model = args.model or os.environ.get("NIX_ADD_MODEL") or DEFAULT_MODEL
    cmd: list[str] = []
    if include_agent:
        cmd.extend(["--agent", AGENT_NAME])
    if model:
        cmd.extend(["--model", model])
    if args.effort:
        cmd.extend(["--effort", args.effort])
    if include_pangu_dir and ctx.pangu_checkout:
        cmd.extend(["--add-dir", str(ctx.pangu_checkout)])
    cmd.extend(["--settings", json.dumps({"allowNonWorkspaceAccess": True}, separators=(",", ":"))])
    if args.dry_run and use_plan_mode:
        cmd.extend(["--mode", "plan"])
    return cmd


def shorten_path(raw: str, flake_root: pathlib.Path) -> str:
    home = str(pathlib.Path.home())
    flake_str = str(flake_root)
    if raw.startswith(flake_str + "/"):
        return raw[len(flake_str) + 1 :]
    if raw.startswith(home + "/"):
        return "~/" + raw[len(home) + 1 :]
    return raw


def format_tool_activity(tool_name: str, tool_info: dict[str, Any], flake_root: pathlib.Path) -> str:
    params = tool_info.get("parameters") if isinstance(tool_info, dict) else None
    if not isinstance(params, dict):
        params = {}

    if tool_name == "read_file" and isinstance(params.get("Path"), str):
        return f"reading {shorten_path(params['Path'], flake_root)}"
    if tool_name in ("edit_file", "write_file") and isinstance(params.get("Path"), str):
        verb = "editing" if tool_name == "edit_file" else "writing"
        return f"{verb} {shorten_path(params['Path'], flake_root)}"
    if tool_name == "run_command":
        summary = params.get("toolSummary")
        cmd = params.get("CommandLine")
        if isinstance(cmd, str) and cmd.strip():
            first = cmd.strip().splitlines()[0]
            if len(first) > 76:
                first = first[:73] + "..."
            return f"running {first}"
        if isinstance(summary, str) and summary.strip():
            return summary.strip().lower()
    if tool_name == "search_web" and isinstance(params.get("query"), str):
        return f"searching web: {params['query'][:60]}"
    return tool_name.replace("_", " ")


def exec_agy(cmd: list[str], cwd: pathlib.Path) -> int:
    os.chdir(cwd)
    os.execvp(cmd[0], cmd)
    return 0


def run_interactive(
    agy_bin: str,
    args: ParsedArgs,
    ctx: SystemContext,
    route: RouteDecision,
    prompt: str | None,
) -> int:
    label = f":: add [{route.tier} · {ctx.target_host}]"
    if args.request:
        print(f"{style(label, '1;36')} {args.request}", file=sys.stderr)
    else:
        print(f"{style(label, '1;36')} interactive session", file=sys.stderr)

    clear_last_conversation()
    cmd = [agy_bin, *build_common_agy_flags(args, ctx)]
    if prompt:
        cmd.extend(["-i", prompt])
    return exec_agy(cmd, ctx.flake_root)


def run_quick(
    agy_bin: str,
    args: ParsedArgs,
    ctx: SystemContext,
    route: RouteDecision,
    prompt: str,
    *,
    conversation_id: str | None = None,
) -> int:
    header = f":: add [{route.tier} · {ctx.target_host}]"
    print(f"{style(header, '1;36')} {args.request}", file=sys.stderr)

    cmd = [
        agy_bin,
        *build_common_agy_flags(
            args,
            ctx,
            include_agent=conversation_id is None,
            include_pangu_dir=False,
            use_plan_mode=False,
        ),
    ]
    if conversation_id:
        cmd.extend(["--conversation", conversation_id])
    if not args.dry_run:
        cmd.append("--dangerously-skip-permissions")
    cmd.extend(["-p", prompt, "--output-format", "stream-json"])

    proc = subprocess.Popen(
        cmd,
        cwd=str(ctx.flake_root),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )

    seen_tools: set[int] = set()
    active_conv_id = conversation_id or ""
    result_payload: dict[str, Any] | None = None
    interrupted = False

    def handle_sigint(_signum: int, _frame: Any) -> None:
        nonlocal interrupted
        interrupted = True
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)

    prev_handler = signal.signal(signal.SIGINT, handle_sigint)
    try:
        assert proc.stdout is not None
        for raw_line in proc.stdout:
            line = raw_line.strip()
            if not line:
                continue
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                if args.verbose:
                    print(line, file=sys.stderr)
                continue

            etype = event.get("event")
            if etype == "init":
                cid = event.get("conversation_id")
                if isinstance(cid, str) and cid:
                    active_conv_id = cid
                    save_last_conversation(active_conv_id, ctx.target_host, args.request)
            elif etype == "step_update":
                step = event.get("step_update") or {}
                step_type = step.get("step_type")
                step_idx = step.get("step_index")
                state = step.get("state")
                if step_type == "tool" and isinstance(step_idx, int):
                    tool_name = str(step.get("tool_name") or "tool")
                    tool_info = step.get("tool_info") or {}
                    if step_idx not in seen_tools:
                        seen_tools.add(step_idx)
                        desc = format_tool_activity(tool_name, tool_info, ctx.flake_root)
                        print(f"  {style('▸', '36')} {style(desc, '2')}", file=sys.stderr)
                    elif args.verbose and state == "DONE":
                        dur = step.get("duration_seconds")
                        if isinstance(dur, (int, float)):
                            print(
                                f"    {style(f'done ({dur:.1f}s)', '2')}",
                                file=sys.stderr,
                            )
            elif etype == "result":
                result_payload = event.get("result") or {}
                cid = result_payload.get("conversation_id")
                if isinstance(cid, str) and cid:
                    active_conv_id = cid
                    save_last_conversation(active_conv_id, ctx.target_host, args.request)

        stderr_text = proc.stderr.read().strip() if proc.stderr else ""
        rc = proc.wait()
    finally:
        signal.signal(signal.SIGINT, prev_handler)

    if interrupted:
        if active_conv_id:
            print(
                style("Interrupted. Run `add -c` to resume this session.", "33"),
                file=sys.stderr,
            )
        return 130

    if result_payload is None:
        if stderr_text:
            print(stderr_text, file=sys.stderr)
        print(style("add failed: no result returned by agy.", "31"), file=sys.stderr)
        return rc or 1

    status = str(result_payload.get("status") or "ERROR")
    response = str(result_payload.get("response") or "").strip()
    error_msg = str(result_payload.get("error") or "").strip()
    duration = result_payload.get("duration_seconds")

    if status != "SUCCESS":
        msg = error_msg or stderr_text or f"agy exited with status {status}"
        print(style(f"✗ {msg}", "31"), file=sys.stderr)
        if active_conv_id:
            print(style("Run `add -c` to inspect or continue debugging.", "2"), file=sys.stderr)
        return rc or 1

    if ESCALATION_SENTINEL in response:
        cleaned = response.replace(ESCALATION_SENTINEL, "").strip()
        if cleaned:
            print(cleaned)
        if active_conv_id and sys.stdin.isatty() and sys.stdout.isatty():
            print(
                style(":: handing off to interactive agy session...", "1;33"),
                file=sys.stderr,
            )
            handoff_cmd = [
                agy_bin,
                *build_common_agy_flags(args, ctx, include_agent=False),
                "--conversation",
                active_conv_id,
            ]
            return exec_agy(handoff_cmd, ctx.flake_root)
        print(
            style("Needs interactive follow-up — run `add -c` in a terminal to continue.", "33"),
            file=sys.stderr,
        )
        return 2

    if response:
        print(response)

    dur_text = f" in {duration:.1f}s" if isinstance(duration, (int, float)) else ""
    print(
        style(f"✓ done{dur_text} · run `add -c` to adjust or follow up", "2"),
        file=sys.stderr,
    )
    return 0


def run_continue(agy_bin: str, args: ParsedArgs, ctx: SystemContext) -> int:
    saved = load_last_conversation()
    conv_id = saved.get("conversation_id") if saved else None

    if args.quick:
        if not args.request:
            print("Error: --quick with --continue requires a follow-up request.", file=sys.stderr)
            return 2
        if not conv_id:
            print("Error: no previous `add` conversation found to continue.", file=sys.stderr)
            return 1
        route = RouteDecision(tier="quick", mode="quick", reason="continued inline")
        return run_quick(agy_bin, args, ctx, route, args.request, conversation_id=conv_id)

    cmd = [agy_bin, *build_common_agy_flags(args, ctx, include_agent=False)]
    if conv_id:
        print(
            f"{style(':: add [continue]', '1;36')} resuming {conv_id[:8]}",
            file=sys.stderr,
        )
        cmd.extend(["--conversation", conv_id])
    else:
        print(
            f"{style(':: add [continue]', '1;36')} resuming most recent agy session",
            file=sys.stderr,
        )
        cmd.append("--continue")

    if args.request:
        cmd.extend(["-i", args.request])
    return exec_agy(cmd, ctx.flake_root)


def main(argv: list[str] | None = None) -> int:
    try:
        args = parse_args(sys.argv[1:] if argv is None else argv)
    except ValueError as err:
        print(f"Error: {err}\n", file=sys.stderr)
        print(USAGE, file=sys.stderr)
        return 2

    if args.help:
        print(USAGE)
        return 0

    try:
        caller_cwd = pathlib.Path.cwd()
        flake_root = resolve_flake_root(caller_cwd)
        agy_bin = find_agy_bin()
        ctx = gather_context(args.request, flake_root, caller_cwd, args.host)
    except (FileNotFoundError, ValueError) as err:
        print(style(f"Error: {err}", "31"), file=sys.stderr)
        return 1

    if args.cont:
        return run_continue(agy_bin, args, ctx)

    route = classify_request(args, ctx)
    prompt = build_prompt(args, ctx, route) if args.request else None

    if route.mode == "quick" and prompt is not None:
        return run_quick(agy_bin, args, ctx, route, prompt)
    return run_interactive(agy_bin, args, ctx, route, prompt)


if __name__ == "__main__":
    sys.exit(main())

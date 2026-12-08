import os
import stat
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def make_fake_compositor(patched=False, slot=0xA0, body_len=0x370):
    prefix = b"\x90" * 32
    # mov (%rsi), %r14; mov %rsi, -slot(%rbp); test %r14, %r14; je epilogue
    # mov 0xd4(%r14), %eax; cmp $1, %eax; mov %eax, -0x64(%rbp); je epilogue
    # subl $1, 0xd0(%r14); jne target
    store = bytes([0x48, 0x8B, 0x45, slot, 0x48, 0xC7, 0x00, 0, 0, 0, 0])
    body = b"\x90" * body_len

    # Offsets relative to jne_end:
    # je1_end -> +7+3+3+6+8+6 = +33 to jne_end
    jne_rel = body_len + len(store) - (len(store) if patched else 0)
    je2_rel = 8 + 6 + body_len + len(store)
    je1_rel = 7 + 3 + 3 + 6 + 8 + 6 + body_len + len(store)

    fn = (
        b"\x4c\x8b\x36"
        + bytes([0x48, 0x89, 0x75, slot])
        + b"\x4d\x85\xf6"
        + b"\x0f\x84"
        + struct.pack("<i", je1_rel)
        + b"\x41\x8b\x86\xd4\x00\x00\x00"
        + b"\x83\xf8\x01"
        + b"\x89\x45\x9c"
        + b"\x0f\x84"
        + struct.pack("<i", je2_rel)
        + b"\x41\x83\xae\xd0\x00\x00\x00\x01"
        + b"\x0f\x85"
        + struct.pack("<i", jne_rel)
        + body
        + store
        + b"\x48\x83\xc4\x48\xc3"
    )
    return prefix + fn + b"\xcc" * 16


def run(exe, *args):
    return subprocess.run(
        [exe, *args], capture_output=True, text=True, check=False
    )


def main():
    exe = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        target = d / "vrcompositor"
        orig_bytes = make_fake_compositor(patched=False)
        patched_bytes = make_fake_compositor(patched=True)
        target.write_bytes(orig_bytes)
        target.chmod(0o755)

        r = run(exe, "status", "--path", str(target))
        assert r.returncode == 0 and r.stdout.startswith("vulnerable:"), r

        r = run(exe, "apply", "--path", str(target))
        assert r.returncode == 0, r
        assert target.read_bytes() == patched_bytes
        assert (d / "vrcompositor.orig").read_bytes() == orig_bytes
        assert stat.S_IMODE(target.stat().st_mode) == 0o755

        # Idempotent re-apply must not rewrite file
        mtime_before = target.stat().st_mtime_ns
        r = run(exe, "apply", "--auto", "--path", str(target))
        assert r.returncode == 0 and "already patched" in r.stdout, r
        assert target.stat().st_mtime_ns == mtime_before

        r = run(exe, "revert", "--path", str(target))
        assert r.returncode == 0, r
        assert target.read_bytes() == orig_bytes

        # Unknown binary: fail manually, succeed with --auto
        unk = d / "unknown"
        unk.write_bytes(b"\x7fELF" + b"\x00" * 128)
        assert run(exe, "apply", "--path", str(unk)).returncode == 2
        assert run(exe, "apply", "--auto", "--path", str(unk)).returncode == 0

        # Missing binary: fail manually, succeed with --auto
        missing = d / "does-not-exist"
        assert run(exe, "apply", "--path", str(missing)).returncode == 1
        assert run(exe, "apply", "--auto", "--path", str(missing)).returncode == 0

        # Env var override works
        env = dict(os.environ, STEAMVR_COMPOSITOR=str(target))
        r = subprocess.run([exe, "status"], capture_output=True, text=True, env=env)
        assert r.returncode == 0 and r.stdout.startswith("vulnerable:"), r


if __name__ == "__main__":
    main()

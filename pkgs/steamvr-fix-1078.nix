{ writers }:

# Patches SteamVR 2.19.3+ vrcompositor DestroyTexture missing *ppTexture = nullptr (ValveSoftware/SteamVR-for-Linux#1078).
writers.writePython3Bin "steamvr-fix-1078" { } ''
  import argparse
  import hashlib
  import os
  import re
  import shutil
  import struct
  import sys
  from pathlib import Path

  DEFAULT_PATH = (
      Path.home()
      / ".local/share/Steam/steamapps/common/SteamVR/bin/linux64/vrcompositor"
  )

  # CVulkanVRRenderer::DestroyTexture preamble up to non-zero refcount branch:
  #   mov (%rsi), %r14; mov %rsi, -slot(%rbp); test %r14, %r14; je epilogue;
  #   mov 0xd4(%r14), %eax; cmp $1, %eax; mov %eax, -disp(%rbp); je epilogue;
  #   subl $1, 0xd0(%r14); jne target
  PATTERN = re.compile(
      rb"\x4c\x8b\x36"
      rb"\x48\x89\x75(.)"
      rb"\x4d\x85\xf6"
      rb"\x0f\x84(....)"
      rb"\x41\x8b\x86\xd4\x00\x00\x00"
      rb"\x83\xf8\x01"
      rb"\x89\x45."
      rb"\x0f\x84(....)"
      rb"\x41\x83\xae\xd0\x00\x00\x00\x01"
      rb"\x0f\x85(....)",
      re.DOTALL,
  )


  def inspect_bytes(data):
      matches = list(PATTERN.finditer(data))
      if len(matches) != 1:
          return "unknown", None
      m = matches[0]
      slot_byte = m.group(1)[0]
      je1_tgt = m.end(2) + struct.unpack("<i", m.group(2))[0]
      je2_tgt = m.end(3) + struct.unpack("<i", m.group(3))[0]
      jne_rel = struct.unpack("<i", m.group(4))[0]
      jne_tgt = m.end(4) + jne_rel
      if je1_tgt != je2_tgt:
          return "unknown", None

      # mov -slot(%rbp), %rax; movq $0x0, (%rax)
      store_seq = bytes(
          [0x48, 0x8B, 0x45, slot_byte, 0x48, 0xC7, 0x00, 0, 0, 0, 0]
      )
      store_off = je1_tgt - len(store_seq)
      if store_off < 0 or data[store_off:je1_tgt] != store_seq:
          return "unknown", None

      info = {
          "jne_rel_off": m.start(4),
          "jne_rel": jne_rel,
          "new_rel": jne_rel - len(store_seq),
          "epilogue": je1_tgt,
          "store_off": store_off,
      }
      if jne_tgt == je1_tgt:
          return "vulnerable", info
      if jne_tgt == store_off:
          return "patched", info
      return "unknown", info


  def atomic_write(target, data, mode_src):
      tmp = target.with_name(f".{target.name}.fix1078.tmp.{os.getpid()}")
      try:
          with open(tmp, "wb") as f:
              f.write(data)
          shutil.copymode(mode_src, tmp)
          os.replace(tmp, target)
      except BaseException:
          if tmp.exists():
              tmp.unlink()
          raise


  def cmd_status(target):
      if not target.is_file():
          print(f"missing: {target}")
          return 1
      data = target.read_bytes()
      state, info = inspect_bytes(data)
      digest = hashlib.sha256(data).hexdigest()[:12]
      if info:
          print(
              f"{state}: {target} (sha256={digest} "
              f"jne@0x{info['jne_rel_off']:x} "
              f"store@0x{info['store_off']:x})"
          )
      else:
          print(f"{state}: {target} (sha256={digest})")
      return 0


  def cmd_apply(target, auto=False):
      if not target.is_file():
          print(f"missing: {target}")
          return 0 if auto else 1

      data = bytearray(target.read_bytes())
      state, info = inspect_bytes(data)
      if state == "patched":
          print(f"already patched: {target}")
          return 0
      if state != "vulnerable":
          print(
              f"unrecognized binary (possibly fixed upstream): {target}"
          )
          return 0 if auto else 2

      backup = target.with_name(f"{target.name}.orig")
      shutil.copy2(target, backup)

      off = info["jne_rel_off"]
      struct.pack_into("<i", data, off, info["new_rel"])
      new_state, _ = inspect_bytes(data)
      if new_state != "patched":
          print("internal verification failed after patch", file=sys.stderr)
          return 1

      atomic_write(target, data, backup)
      print(
          f"patched {target} at 0x{off:x} "
          f"(backup: {backup})"
      )
      return 0


  def cmd_revert(target):
      backup = target.with_name(f"{target.name}.orig")
      if not backup.is_file():
          print(f"no backup found: {backup}", file=sys.stderr)
          return 1
      atomic_write(target, backup.read_bytes(), backup)
      print(f"reverted {target} from {backup}")
      return 0


  def main():
      default_path = Path(os.environ.get("STEAMVR_COMPOSITOR", DEFAULT_PATH))
      parser = argparse.ArgumentParser(
          description="Patch SteamVR vrcompositor DestroyTexture bug (#1078)"
      )
      parser.add_argument(
          "action",
          nargs="?",
          default="status",
          choices=["status", "apply", "revert"],
      )
      parser.add_argument("--path", type=Path, default=default_path)
      parser.add_argument(
          "--auto",
          action="store_true",
          help="Exit 0 when binary is missing or already updated upstream",
      )
      args = parser.parse_args()
      if args.action == "status":
          return cmd_status(args.path)
      if args.action == "apply":
          return cmd_apply(args.path, auto=args.auto)
      return cmd_revert(args.path)


  if __name__ == "__main__":
      sys.exit(main())
''

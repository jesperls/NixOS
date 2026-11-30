{
  python3,
  runCommand,
}:

runCommand "nix-add"
  {
    nativeBuildInputs = [ python3 ];
    meta = {
      description = "Antigravity-backed adaptive NixOS and desktop system integration CLI";
      mainProgram = "add";
    };
  }
  ''
    install -Dm755 ${./nix_add.py} "$out/bin/add"
    patchShebangs "$out/bin/add"
    ln -s add "$out/bin/nix-add"
    python3 -B -c "import py_compile; py_compile.compile('$out/bin/add', cfile='$TMPDIR/add.pyc', doraise=True)"
  ''

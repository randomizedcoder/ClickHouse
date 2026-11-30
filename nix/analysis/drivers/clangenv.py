"""Header search paths the nix cc-wrapper adds, for unwrapped clang tools.

The compile DB records the wrapped compiler (`.../clang-wrapper/bin/clang++`),
which injects glibc and the resource dir through its own flags. libclang and
clang-tidy do not run the wrapper, so ask the wrapper once, with the entry's
own flags (ClickHouse passes -nostdinc++ and uses contrib/llvm-project libc++),
which directories it searches, and pass them on explicitly.
"""

import subprocess


def wrapper_args(args, cwd):
    """-isystem/-resource-dir flags reproducing the wrapper's search path."""
    flags = [a for a in args[1:] if a.startswith(("-std", "-nostdinc", "-stdlib", "--target",
                                                  "-target", "--gcc-toolchain", "-isystem",
                                                  "-I", "-D", "-m"))]
    p = subprocess.run([args[0], "-E", "-x", "c++", "-v", "-", "-o", "/dev/null"] + flags,
                       cwd=cwd, input="", capture_output=True, text=True)
    dirs, inside = [], False
    for line in p.stderr.splitlines():
        if line.startswith("#include <...> search starts here:"):
            inside = True
            continue
        if line.startswith("End of search list."):
            break
        if inside:
            dirs.append(line.strip().split(" (")[0])
    rd = subprocess.run([args[0], "-print-resource-dir"], capture_output=True,
                        text=True).stdout.strip()
    out = [f"-resource-dir={rd}"] if rd else []
    for d in dirs:
        out += ["-isystem", d]
    return out

#!/usr/bin/env python3
"""T05: export the compile closure of //mecari_for_dart:mecari_c_api.

Runs INSIDE the T02 Docker container (it needs the Bazel workspace, the
execroot and the generated files). Python stdlib only.

What it does:
  1. bazel build --config=opt //mecari_for_dart:mecari_c_api
     (ensures all generated inputs exist)
  2. bazel aquery --config=opt 'mnemonic("CppCompile",
        deps(//mecari_for_dart:mecari_c_api))' --output=jsonproto
  3. Keeps only target-platform (non-tool) compile actions; every action
     contributes one source file plus its -D defines, include dirs
     (-iquote/-I) and language/semantic flags.
  4. Toolchain/host flags are dropped (see DROP_* below).
  5. Paths are rewritten:
        .                                  -> src/main
        external/<repo>/...                -> src/external/<repo>/...
        bazel-out/<cfg>/bin/...            -> src/gen/...
        <workspace source>                 -> src/main/<workspace source>
     and every referenced input file (sources + headers + generated files)
     is copied into <out>/src/. Include dirs under bazel-out that are not
     one of the two gen "roots" (virtual include trees) are materialised
     by copying their symlink trees (minus _objs).
  6. Emits <out>/CMakeLists.txt (SHARED library mecari_for_dart plus the
     mecari_smoke and mecari_bench executables) and <out>/manifest.json.
     Third-party sources off the hot path get -Oz appended to their
     per-source COMPILE_OPTIONS (OZ_SOURCE_PREFIXES below, T26); hot-path
     sources keep the build type's -O3.

The export is deterministic: the output tree is wiped and every list is
sorted, so two runs over the same inputs diff clean.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

TARGET = "//mecari_for_dart:mecari_c_api"
QUERY = 'mnemonic("CppCompile", deps(//mecari_for_dart:mecari_c_api))'
NO_VISUALIZATIONS = "--define=mecari_web_demo_no_visualizations=true"
EMBEDDED_ICU = "--copt=-DMECARI_EMBED_WASM_ICU_DATA=1"

SOURCE_EXTENSIONS = (".cc", ".cpp", ".cxx", ".c")

# Solo flags that are toolchain/build-mode specific and must not be exported.
DROP_SOLO = {"-MD", "-nostdinc++", "-fPIC"}
# Flag prefixes that are toolchain/build-mode specific (warnings, -O level,
# depfiles). Semantic flags (-fexceptions, -fno-exceptions, -funsigned-char,
# -fsized-deallocation, -std=*, -pthread, unwind tables) do not start with
# these prefixes and are kept.
DROP_PREFIXES = ("-frandom-seed", "-W", "-O")

# Include dirs under bazel-out that map exactly to these shapes are the two
# "generated roots" (the bin root and the per-repo gen root); the files under
# them arrive via the action input closure, so no tree is materialised.
GEN_ROOT = "src/gen"
GEN_REPO_ROOT_RE = re.compile(r"^src/gen/external/[^/]+$")

# T26: exported third-party modules that are off the analyze/load hot path
# get -Oz appended to their per-source COMPILE_OPTIONS (the flag lands
# after CMAKE_<LANG>_FLAGS_RELEASE's -O3, so it wins). Everything else --
# src/main, gloop+, marisa-trie+, flatbuffers+, xz+, xxhash+,
# subako_nlp+ and all generated code under src/gen -- keeps -O3.
# Per-group bench data (docs/tasks/reports/T26.md): abseil-cpp+ was moved
# back to -O3 (+12.3% analyze at -Oz, > 2% rule); the groups kept here
# measured within noise on analyze and <= 1.8% on load.
# Deliberately not configurable: edit this list to change the policy.
OZ_SOURCE_PREFIXES = (
    "src/external/icu+/",
    "src/external/libunibreak+/",
    "src/external/protobuf+/",
    "src/external/re2+/",
)

PATH_CHARS_RE = re.compile(r"^[A-Za-z0-9._+/-]+$")


def fail(msg):
    sys.exit("export_sources: ERROR: " + msg)


def run(cmd, cwd):
    p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, text=True)
    if p.returncode != 0:
        sys.stderr.write(p.stderr)
        fail("command failed: " + " ".join(cmd))
    return p.stdout


class Aquery(object):
    """Parses `bazel aquery --output=jsonproto` output."""

    def __init__(self, data):
        self.frags = {f["id"]: f for f in data.get("pathFragments", [])}
        self.artifacts = {a["id"]: self._frag_path(a["pathFragmentId"])
                          for a in data.get("artifacts", [])}
        self.depsets = {d["id"]: d for d in data.get("depSetOfFiles", [])}
        self.targets = {t["id"]: t.get("label", "") for t in data.get("targets", [])}
        self.actions = data.get("actions", [])
        self.configs = {c["id"]: c for c in data.get("configuration", [])}

    def _frag_path(self, i):
        parts = []
        while i is not None:
            f = self.frags[i]
            parts.append(f["label"])
            i = f.get("parentId")
        return "/".join(reversed(parts))

    def target_config(self):
        """The non-tool (target platform) configuration entries."""
        return [c for c in self.configs.values() if not c.get("isTool")]

    def resolve_depsets(self, ids):
        out = []
        stack = list(ids)
        seen = set()
        while stack:
            i = stack.pop()
            if i in seen:
                continue
            seen.add(i)
            d = self.depsets[i]
            out.extend(self.artifacts[a] for a in d.get("directArtifactIds", []))
            stack.extend(d.get("transitiveDepSetIds", []))
        return out


def parse_argv(argv):
    """Splits one CppCompile action command line.

    Returns (source, defines, includes, options, dropped) where
      defines   = ["NAME=VALUE", ...]              (argv order, -D stripped)
      includes  = [("iquote"|"I", <path>), ...]    (argv order, project paths)
      options   = ["-fexceptions", "-std=c++17", ...] (argv order)
      dropped   = normalized list of removed flags (for the report)
    """
    src = None
    defines, includes, options, dropped = [], [], [], []
    i = 1  # argv[0] is the compiler
    n = len(argv)
    while i < n:
        tok = argv[i]
        nxt = argv[i + 1] if i + 1 < n else None
        if tok in ("-c", "-o", "-MF"):
            if tok == "-c":
                if src is not None:
                    fail("multiple -c in one action")
                src = nxt
            i += 2
            continue
        if tok == "-MD" or tok in DROP_SOLO:
            dropped.append(tok)
            i += 1
            continue
        if tok.startswith("-frandom-seed"):
            dropped.append("-frandom-seed=<obj>")
            i += 1
            continue
        if tok == "-Wno-implicit-function-declaration":
            # Exception among the -W* drops: clang >= 15 makes implicit
            # function declarations a default *error* in C99+; zlib relies
            # on this flag to compile at all, so it is semantic.
            options.append(tok)
            i += 1
            continue
        if tok == "-iquote" or tok == "-I" or tok == "-isystem":
            if nxt is None:
                fail("dangling %s in argv" % tok)
            if nxt.startswith("/"):
                dropped.append("-isystem=<toolchain>")
            else:
                kind = "I" if tok == "-I" else tok.lstrip("-")
                includes.append((kind, nxt))
            i += 2
            continue
        if tok.startswith("-isystem/") or tok.startswith("-iquote/") or tok.startswith("-I"):
            # joined forms ("-Ifoo", "-isystem/foo")
            flag, path = tok[:2], tok[2:]
            if tok.startswith("-isystem"):
                flag, path = "isystem", tok[8:]
            elif tok.startswith("-iquote"):
                flag, path = "iquote", tok[7:]
            if path.startswith("/"):
                dropped.append("-isystem=<toolchain>")
            else:
                includes.append((flag, path))
            i += 1
            continue
        if tok.startswith(DROP_PREFIXES):
            dropped.append(tok)
            i += 1
            continue
        if tok.startswith("-D"):
            defines.append(tok[2:])
            i += 1
            continue
        options.append(tok)
        i += 1
        continue
    if src is None:
        fail("no source file found in argv")
    return src, defines, includes, options, dropped


def rewrite_path(p, cfg_bin):
    if p == ".":
        return "src/main"
    if p.startswith("external/"):
        return "src/" + p
    if p == cfg_bin:
        return "src/gen"
    if p.startswith(cfg_bin + "/"):
        return "src/gen/" + p[len(cfg_bin) + 1:]
    if p.startswith("bazel-out/"):
        fail("bazel-out path outside %s: %s" % (cfg_bin, p))
    if p.startswith("/"):
        fail("absolute path cannot be rewritten: %s" % p)
    return "src/main/" + p


def copy_file(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.exists(dst) and not os.access(dst, os.W_OK):
        os.chmod(dst, 0o644)
    shutil.copy2(src, dst)
    os.chmod(dst, 0o644)


def materialize_tree(src_dir, dst_dir, visited):
    """Copies a bazel-out include dir (symlink tree, minus _objs) to dst."""
    real = os.path.realpath(src_dir)
    if real in visited:
        return 0
    visited.add(real)
    count = 0
    os.makedirs(dst_dir, exist_ok=True)
    for name in sorted(os.listdir(src_dir)):
        if name == "_objs":
            continue
        s = os.path.join(src_dir, name)
        d = os.path.join(dst_dir, name)
        if os.path.isdir(s):
            count += materialize_tree(s, d, visited)
        elif os.path.isfile(s):
            copy_file(s, d)
            count += 1
    return count


def cmake_escape_define(value):
    return value.replace("\\", "\\\\").replace('"', '\\"')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workspace", required=True,
                    help="Bazel workspace (the staged tree)")
    ap.add_argument("--out", required=True, help="export tree to create")
    ap.add_argument("--native-dir", required=True,
                    help="repo native/ dir (for mecari_smoke.c, exports map)")
    args = ap.parse_args()

    ws = os.path.abspath(args.workspace)
    out = os.path.abspath(args.out)
    native = os.path.abspath(args.native_dir)

    # 1. Make sure all generated inputs exist.
    sys.stdout.write("[export] bazel build %s\n" % TARGET)
    run(["bazel", "build", "--config=opt", NO_VISUALIZATIONS, EMBEDDED_ICU,
         TARGET], cwd=ws)

    # 2. Query the compile actions.
    sys.stdout.write("[export] bazel aquery %s\n" % QUERY)
    text = run(["bazel", "aquery", "--config=opt", NO_VISUALIZATIONS,
                EMBEDDED_ICU, QUERY, "--output=jsonproto"], cwd=ws)
    aq = Aquery(json.loads(text))

    tgt_cfgs = aq.target_config()
    if len(tgt_cfgs) != 1:
        fail("expected exactly one target configuration, got %d" % len(tgt_cfgs))
    cfg = tgt_cfgs[0]
    cfg_bin = "bazel-out/%s/bin" % cfg["mnemonic"]

    execroot = run(["bazel", "info", "execution_root"], cwd=ws).strip().splitlines()[-1]
    output_base = run(["bazel", "info", "output_base"], cwd=ws).strip().splitlines()[-1]

    def resolve_input(p):
        """Filesystem path of an execroot-relative input.

        external/ repo files exist in the output base's external/ checkouts
        even when the execroot has no symlink for the repo: bazel only
        creates those symlinks for files reached through the execroot, and
        repos whose files are consumed exclusively inside sandboxed actions
        (the native closure reads no ICU source) never get one. Resolve
        against the output base as the canonical fallback.
        """
        s = os.path.join(execroot, p)
        if os.path.isfile(s):
            return s
        if p.startswith("external/"):
            s = os.path.join(output_base, p)
            if os.path.isfile(s):
                return s
        return None

    # 3. Collect per-source records (dedupe .o/.pic.o action pairs).
    by_source = {}
    dropped_flags = set()
    include_dirs = set()   # (kind, execroot-relative path)
    action_count = 0
    for action in aq.actions:
        if aq.configs[action["configurationId"]].get("isTool"):
            continue
        action_count += 1
        src, defines, includes, options, dropped = parse_argv(action["arguments"])
        dropped_flags.update(dropped)
        for kind, path in includes:
            include_dirs.add((kind, path))
        rec = {
            "source": src,
            "defines": defines,
            "includes": [(k, p) for k, p in includes],
            "options": options,
            "inputs": aq.resolve_depsets(action.get("inputDepSetIds", [])),
            "targets": {aq.targets.get(action["targetId"], "")},
        }
        prev = by_source.get(src)
        if prev is not None:
            # Same source reached through several targets (protobuf 37:
            # micro_string.cc is in both :micro_string and :protobuf_lite):
            # each target's own _virtual_includes dir (merged) and -W* flags differ.
            def sem(r):
                return (r["defines"],
                        {i for i in r["includes"] if "_virtual_includes" not in i[1]},
                        [o for o in r["options"] if not o.startswith("-W")])
            if sem(prev) != sem(rec):
                fail("conflicting compile flags for %s" % src)
            prev["includes"] += [i for i in rec["includes"] if i not in prev["includes"]]
            prev["inputs"] = list(set(prev["inputs"]) | set(rec["inputs"]))
            prev["targets"] |= rec["targets"]
        else:
            by_source[src] = rec

    sources = sorted(by_source)
    if len(sources) == 0:
        fail("no compile actions found")

    # 4. Rewrite paths; assemble the copy set (all declared inputs).
    all_inputs = set()
    for src in sources:
        rec = by_source[src]
        if src not in rec["inputs"]:
            fail("source %s is not a declared input of its action" % src)
        all_inputs.update(rec["inputs"])
        rec["rewritten"] = rewrite_path(src, cfg_bin)
        rec["rewritten_includes"] = [rewrite_path(p, cfg_bin)
                                     for _, p in rec["includes"]]

    for kind, path in include_dirs:
        rewrite_path(path, cfg_bin)  # validation: fail on unknown shapes

    # 4b. Materialize generated inputs the top-level build left lazy.
    # `bazel build` only materializes artifacts that some executed action
    # consumes; declared outputs with no consumer in this configuration
    # (e.g. cc_embed_data's generated .cc, whose prebuilt .o the native
    # build links and whose .cc only the wasm build compiles) are never
    # created, so the copy loop below would fail on a cold output base
    # (they only exist locally as leftovers of earlier builds). Building
    # them by output-file label materializes exactly the missing files.
    missing = [p for p in sorted(all_inputs)
               if p.startswith(cfg_bin + "/")
               and not os.path.isfile(os.path.join(execroot, p))]
    if missing:
        labels = []
        for p in missing:
            rel = p[len(cfg_bin) + 1:]
            if rel.startswith("external/"):
                repo, rest = rel[len("external/"):].split("/", 1)
                pkg, fname = os.path.split(rest)
                labels.append("@%s//%s:%s" % (repo, pkg, fname))
            else:
                pkg, fname = os.path.split(rel)
                labels.append("//%s:%s" % (pkg, fname))
        sys.stdout.write("[export] bazel build %d lazy generated input(s)\n"
                         % len(missing))
        for p in missing:
            sys.stdout.write("[export]   %s\n" % p)
        run(["bazel", "build", "--config=opt", NO_VISUALIZATIONS, EMBEDDED_ICU]
            + labels, cwd=ws)

    def ext(p):
        return os.path.splitext(p)[1]

    headers = sorted(p for p in all_inputs if ext(p) not in SOURCE_EXTENSIONS)
    gen_sources = sorted(p for p in sources if p.startswith("bazel-out/"))
    ws_sources = sorted(p for p in sources if not p.startswith("external/")
                        and not p.startswith("bazel-out/"))
    ext_sources = sorted(p for p in sources if p.startswith("external/"))

    # 5. Wipe and recreate the export tree, then copy everything.
    if os.path.exists(out):
        shutil.rmtree(out)
    os.makedirs(out)

    copied = 0
    for p in sorted(all_inputs):
        dst = os.path.join(out, rewrite_path(p, cfg_bin))
        s = resolve_input(p)
        if s is None:
            fail("input file missing in execroot: %s" % p)
        copy_file(s, dst)
        copied += 1

    # Include dirs under bazel-out that are not one of the gen roots are
    # virtual-include trees (symlinks to real headers): materialise them.
    materialized = {}
    for _, path in sorted(include_dirs):
        if not path.startswith(cfg_bin + "/"):
            continue
        mapped = rewrite_path(path, cfg_bin)
        if mapped == GEN_ROOT or GEN_REPO_ROOT_RE.match(mapped):
            continue
        s = os.path.join(execroot, path)
        if not os.path.isdir(s):
            materialized[mapped] = 0
            continue
        materialized[mapped] = materialize_tree(
            s, os.path.join(out, mapped), set())

    # Windows-only sources: referenced from _WIN32 branches of closure
    # sources (time_zone_lookup.cc) but never compiled on Linux, so aquery
    # never lists them. Copied like any other external source; the C ABI
    # smoke closure only compiles them on WIN32 (see step 7).
    win_only = [
        "external/abseil-cpp+/absl/time/internal/cctz/src/time_zone_name_win.h",
        "external/abseil-cpp+/absl/time/internal/cctz/src/time_zone_name_win.cc",
    ]
    for p in win_only:
        s = resolve_input(p)
        if s is None:
            fail("win-only input file missing in execroot: %s" % p)
        copy_file(s, os.path.join(out, rewrite_path(p, cfg_bin)))
        copied += 1

    for extra_src, extra_dst in [
            (os.path.join(native, "test", "mecari_smoke.c"),
             os.path.join(out, "mecari_smoke.c")),
            (os.path.join(native, "test", "mecari_bench.c"),
             os.path.join(out, "mecari_bench.c")),
            (os.path.join(native, "bazel", "mecari_exports.map"),
             os.path.join(out, "mecari_exports.map"))]:
        if not os.path.isfile(extra_src):
            fail("missing %s" % extra_src)
        copy_file(extra_src, extra_dst)

    # 6. Group sources by identical (defines, includes, options).
    def group_key(src):
        r = by_source[src]
        return (tuple(r["defines"]), tuple(r["rewritten_includes"]),
                tuple(r["options"]))

    groups = {}
    for src in sources:
        groups.setdefault(group_key(src), []).append(src)
    ordered_groups = sorted(groups, key=lambda k: (len(k[0]), k[0], len(k[1]), k[1], len(k[2]), k[2]))

    def cmake_list(values):
        return ";".join(values)

    # Deduplicate the three property lists across groups.
    def var_tables(selector):
        tables = {}
        for key in ordered_groups:
            value = cmake_list(selector(key))
            if value not in tables:
                tables[value] = len(tables)
        return tables

    def_tables = var_tables(lambda k: k[0])
    inc_tables = var_tables(lambda k: ["${CMAKE_CURRENT_SOURCE_DIR}/" + p for p in k[1]])
    opt_tables = var_tables(lambda k: list(k[2]))

    # The upstream revision is injected as a define on the C ABI TU.
    upstream_revision = None
    for src in sources:
        for d in by_source[src]["defines"]:
            if d.startswith("MECARI_UPSTREAM_REVISION="):
                upstream_revision = d.split("=", 1)[1]
    if upstream_revision is None:
        fail("MECARI_UPSTREAM_REVISION define not found")

    # 7. Generate CMakeLists.txt.
    lines = []
    w = lines.append
    w("# Generated by native/scripts/export_sources.py -- DO NOT EDIT.")
    w("# Provenance: google/mecari @ %s" % upstream_revision)
    w("# Bazel query: %s, configuration %s (%d CppCompile actions)." %
      (QUERY, cfg["mnemonic"], action_count))
    w("# Build: cmake -S <this dir> -B <build dir> -G Ninja -DCMAKE_BUILD_TYPE=Release")
    w("cmake_minimum_required(VERSION 3.16)")
    w("project(mecari_for_dart C CXX)")
    w("")
    w("if(NOT CMAKE_BUILD_TYPE)")
    w("  set(CMAKE_BUILD_TYPE Release)")
    w("endif()")
    w("")
    w("# Baseline C++ standard. Every C++ source also carries its exact -std=")
    w("# from the Bazel command line via per-source COMPILE_OPTIONS (marisa-")
    w("# trie compiles as C++17), and those win over this baseline.")
    w("set(CMAKE_CXX_STANDARD 20)")
    w("set(CMAKE_CXX_STANDARD_REQUIRED ON)")
    w("")
    w("add_library(mecari_for_dart SHARED)")
    w("")
    w("# Global semantic flags required by upstream (mecari .bazelrc) and")
    w("# AGENTS.md. Per-source options below can override (e.g. -fexceptions).")
    w("target_compile_options(mecari_for_dart PRIVATE")
    w("  -funsigned-char -fno-exceptions -fsized-deallocation")
    w("  -fvisibility=hidden -fvisibility-inlines-hidden)")
    w("")
    w("# ---- per-source compile settings exported from the Bazel actions ----")
    w("# T26: sources under the OZ_SOURCE_PREFIXES third-party modules get")
    w("# -Oz appended (size-optimized); hot-path sources keep Release -O3.")
    for value, idx in sorted(def_tables.items(), key=lambda kv: kv[1]):
        w("set(GRP_DEF_%d \"%s\")" % (idx, cmake_escape_define(value) if value else ""))
    for value, idx in sorted(inc_tables.items(), key=lambda kv: kv[1]):
        w("set(GRP_INC_%d \"%s\")" % (idx, value))
    for value, idx in sorted(opt_tables.items(), key=lambda kv: kv[1]):
        w("set(GRP_OPT_%d \"%s\")" % (idx, value))
    w("")

    def emit_group_properties(files, di, ii, oi, oz, group_has_options):
        w("set_source_files_properties(")
        for f in files:
            p = by_source[f]["rewritten"]
            if not PATH_CHARS_RE.match(p):
                fail("path not CMake-safe: %s" % p)
            w("  %s" % p)
        w("  PROPERTIES")
        w("  COMPILE_DEFINITIONS \"${GRP_DEF_%d}\"" % di)
        w("  INCLUDE_DIRECTORIES \"${GRP_INC_%d}\"" % ii)
        if oz:
            # "-Oz" alone when the group has no other options: ";-Oz"
            # would pass an empty flag to the compiler.
            opt = "-Oz" if not group_has_options else "${GRP_OPT_%d};-Oz" % oi
        else:
            opt = "${GRP_OPT_%d}" % oi
        w("  COMPILE_OPTIONS \"%s\"" % opt)
        w(")")
        w("")

    for key in ordered_groups:
        files = sorted(groups[key])
        di, ii, oi = (def_tables[cmake_list(key[0])],
                      inc_tables[cmake_list(["${CMAKE_CURRENT_SOURCE_DIR}/" + p for p in key[1]])],
                      opt_tables[cmake_list(list(key[2]))])
        # T26: one group can mix -Oz and -O3 origins, so split the
        # emission by flag variant (groups are currently homogeneous, but
        # the grouping is input-dependent).
        plain, oz = [], []
        for f in files:
            if by_source[f]["rewritten"].startswith(OZ_SOURCE_PREFIXES):
                oz.append(f)
            else:
                plain.append(f)
        if plain:
            emit_group_properties(plain, di, ii, oi, False, bool(key[2]))
        if oz:
            emit_group_properties(oz, di, ii, oi, True, bool(key[2]))
    w("target_sources(mecari_for_dart PRIVATE")
    chunk = []
    for src in sources:
        p = by_source[src]["rewritten"]
        chunk.append(p)
        if len(chunk) == 6:
            w("  " + " ".join(chunk))
            chunk = []
    if chunk:
        w("  " + " ".join(chunk))
    w(")")
    w("")

    # Windows-only cctz helper from win_only (step 5): time_zone_lookup.cc's
    # _WIN32 branch includes time_zone_name_win.h and needs its implementation
    # at link time. Compiled only on WIN32, with the cctz group's settings
    # (same defines as time_zone_lookup.cc, incl. NOMINMAX for windows.h).
    cctz_key = group_key("external/abseil-cpp+/absl/time/internal/cctz/src/"
                         "time_zone_lookup.cc")
    di = def_tables[cmake_list(cctz_key[0])]
    ii = inc_tables[cmake_list(["${CMAKE_CURRENT_SOURCE_DIR}/" + p
                                for p in cctz_key[1]])]
    oi = opt_tables[cmake_list(list(cctz_key[2]))]
    win_cc = rewrite_path(win_only[1], cfg_bin)
    w("if(WIN32)")
    w("  set_source_files_properties(%s" % win_cc)
    w("    PROPERTIES")
    w("    COMPILE_DEFINITIONS \"${GRP_DEF_%d}\"" % di)
    w("    INCLUDE_DIRECTORIES \"${GRP_INC_%d}\"" % ii)
    # T26: win-only sources follow OZ_SOURCE_PREFIXES like any other.
    w("    COMPILE_OPTIONS \"${GRP_OPT_%d}%s\""
      % (oi, ";-Oz" if win_cc.startswith(OZ_SOURCE_PREFIXES) else ""))
    w("  )")
    w("  target_sources(mecari_for_dart PRIVATE %s)" % win_cc)
    w("endif()")
    w("")
    w("# ---- symbol export: only the mecari_* C ABI ----")
    w("# mecari_c_api.h marks the API with visibility(\"default\")/_declspec")
    w("# (dllexport), so compile-time hidden visibility keeps everything else")
    w("# internal; the linker script additionally pins it down on Linux.")
    w("if(APPLE)")
    w("  # abseil time zone (cctz) uses CoreFoundation on Apple.")
    w("  target_link_libraries(mecari_for_dart PRIVATE \"-framework CoreFoundation\")")
    w("elseif(ANDROID)")
    w("  # abseil logging uses liblog on Android.")
    w("  target_link_libraries(mecari_for_dart PRIVATE log)")
    w("elseif(WIN32)")
    w("  # llvm-mingw: MECARI_API dllexport in mecari_c_api.h handles exports.")
    w("  # abseil's Windows stack-trace symbolizer needs DbgHelp (system DLL);")
    w("  # abseil thread_identity uses pthread TLS -> winpthreads, linked")
    w("  # statically by build_windows.sh's -static.")
    w("  target_link_libraries(mecari_for_dart PRIVATE dbghelp winpthread)")
    w("else()")
    w("  target_link_libraries(mecari_for_dart PRIVATE")
    w("    \"-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/mecari_exports.map\")")
    w("endif()")
    w("")
    w("# ---- smoke test (native/test/mecari_smoke.c) ----")
    w("add_executable(mecari_smoke mecari_smoke.c)")
    w("set_source_files_properties(mecari_smoke.c PROPERTIES COMPILE_OPTIONS \"-std=c99\")")
    w("target_include_directories(mecari_smoke PRIVATE")
    w("  ${CMAKE_CURRENT_SOURCE_DIR}/src/main/mecari_for_dart/include)")
    w("target_link_libraries(mecari_smoke PRIVATE mecari_for_dart)")
    w("")
    w("# ---- micro-benchmark (native/test/mecari_bench.c, T26) ----")
    w("add_executable(mecari_bench mecari_bench.c)")
    w("set_source_files_properties(mecari_bench.c PROPERTIES COMPILE_OPTIONS \"-std=c99\")")
    w("target_include_directories(mecari_bench PRIVATE")
    w("  ${CMAKE_CURRENT_SOURCE_DIR}/src/main/mecari_for_dart/include)")
    w("target_link_libraries(mecari_bench PRIVATE mecari_for_dart)")
    with open(os.path.join(out, "CMakeLists.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")

    # 8. manifest.json (review aid; deterministic, no timestamps, no
    #    absolute paths).
    manifest = {
        "upstreamRevision": upstream_revision,
        "query": QUERY,
        "configuration": cfg["mnemonic"],
        "counts": {
            "compileActions": action_count,
            "sources": len(sources),
            "headersAndOtherInputs": len(headers),
            "groups": len(ordered_groups),
            "copiedInputFiles": copied,
            "materializedIncludeDirs": len(materialized),
        },
        "sourcesByOrigin": {
            "workspace": len(ws_sources),
            "external": len(ext_sources),
            "generated": len(gen_sources),
        },
        "droppedFlags": sorted(dropped_flags),
        "files": [
            {
                "source": by_source[s]["rewritten"],
                "bazelTargets": sorted(by_source[s]["targets"]),
                "defines": by_source[s]["defines"],
                "includes": by_source[s]["rewritten_includes"],
                "options": by_source[s]["options"],
            }
            for s in sources
        ],
    }
    with open(os.path.join(out, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)
        f.write("\n")

    total_bytes = sum(
        os.path.getsize(os.path.join(dp, fn))
        for dp, _, fns in os.walk(out) for fn in fns)
    sys.stdout.write(
        "[export] %d sources (%d workspace / %d external / %d generated), "
        "%d other input files, %d groups\n"
        "[export] %d files copied, %d include dirs materialized, "
        "tree size %.1f MB -> %s\n"
        % (len(sources), len(ws_sources), len(ext_sources), len(gen_sources),
           len(headers), len(ordered_groups), copied, len(materialized),
           total_bytes / 1e6, out))


if __name__ == "__main__":
    main()

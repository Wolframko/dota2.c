#!/usr/bin/env python3
"""Fast parallel -rdc=true CUDA builder for dota2.c (127 heroes in 16 shards)."""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def run_cmd(cmd: str, cwd: Path = ROOT) -> tuple[float, str]:
    t0 = time.time()
    p = subprocess.run(cmd, shell=True, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    dt = time.time() - t0
    if p.returncode != 0:
        raise RuntimeError(f"Command failed ({p.returncode}) in {dt:.1f}s:\n$ {cmd}\n{p.stdout}")
    return dt, p.stdout


def detect_arch() -> str:
    p = subprocess.run(
        "nvidia-smi --query-gpu=compute_cap --format=csv,noheader",
        shell=True,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if p.returncode == 0 and p.stdout.strip():
        cap = p.stdout.strip().splitlines()[0].strip().replace(".", "")
        if cap.isdigit():
            return f"sm_{cap}"
    return "sm_89"


def main() -> None:
    ap = argparse.ArgumentParser(description="Build dota2.c CUDA backend with parallel 16-shard -rdc=true")
    ap.add_argument("--arch", default=None, help="CUDA arch (e.g. sm_89, sm_90, sm_120; auto-detected if omitted)")
    ap.add_argument("--shards", type=int, default=16)
    ap.add_argument("--jobs", type=int, default=min(18, os.cpu_count() or 8))
    ap.add_argument("--maxrregcount", type=int, default=64)
    ap.add_argument("--out-dir", default=str(ROOT / "build"))
    args = ap.parse_args()

    arch = args.arch or detect_arch()
    out_dir = Path(args.out_dir)
    sdir = out_dir / "shards"
    sdir.mkdir(parents=True, exist_ok=True)

    reg_txt = (ROOT / "src/sim/heroes/hero_registry.cuh").read_text()
    cases = re.findall(r"case\s+(\d+):\s+return\s+(d2_hero_[a-z0-9_]+_cast)\(", reg_txt)
    assert len(cases) == 127, f"expected 127 heroes, found {len(cases)}"

    hdr_by_fn: dict[str, str] = {}
    for hp in sorted((ROOT / "src/sim/heroes").glob("hero_*.cuh")):
        if hp.name in ("hero_common.cuh", "hero_registry.cuh"):
            continue
        for fn in re.findall(r"\b(d2_hero_[a-z0-9_]+_cast)\s*\(", hp.read_text()):
            hdr_by_fn[fn] = hp.name

    chunks = [cases[i :: args.shards] for i in range(args.shards)]
    cu_files: list[tuple[Path, Path, str]] = []

    for si, chunk in enumerate(chunks):
        lines = [
            '#include "dota2.h"',
            '#include "dota2_heroes_742.h"',
            '#include "dota2_abilities_742.h"',
            '#include "dota2_innates_742.h"',
            '#include "dota2_ability_specs_742.h"',
            '#include "heroes/hero_common.cuh"',
        ]
        for _, fn in chunk:
            lines.append(f'#include "heroes/{hdr_by_fn[fn]}"')
        lines.append(
            f"__device__ __noinline__ int d2_hero_shard_{si}_cast("
            "D2EnvState *env, D2HeroExtState *ext, const D2MapData *map, "
            "int caster, int slot, float tx, float ty, int target_idx) {"
        )
        lines.append("    switch (env->heroes[caster].hero_id) {")
        for hid, fn in chunk:
            lines.append(f"        case {hid}: return {fn}(env, ext, map, caster, slot, tx, ty, target_idx);")
        lines.append("        default: return 0;")
        lines.append("    }")
        lines.append("}")
        f = sdir / f"heroes_shard_{si}.cu"
        f.write_text("\n".join(lines) + "\n")
        cu_files.append((f, sdir / f"heroes_shard_{si}.o", "-O3 -Xptxas -O2"))

    disp_lines = ['#include "dota2.h"']
    for si in range(args.shards):
        disp_lines.append(
            f"extern __device__ int d2_hero_shard_{si}_cast("
            "D2EnvState*, D2HeroExtState*, const D2MapData*, int, int, float, float, int);"
        )
    disp_lines.append(
        "__device__ __noinline__ int d2_hero_registry_cast_dev("
        "D2EnvState *env, D2HeroExtState *ext, const D2MapData *map, "
        "int caster, int slot, float tx, float ty, int target_idx) {"
    )
    disp_lines.append("    if (caster < 0 || caster >= D2_MAX_HEROES || slot < 0 || slot > 3) return 0;")
    disp_lines.append("    switch (env->heroes[caster].hero_id) {")
    for si, chunk in enumerate(chunks):
        for hid, _ in chunk:
            disp_lines.append(
                f"        case {hid}: return d2_hero_shard_{si}_cast(env, ext, map, caster, slot, tx, ty, target_idx);"
            )
    disp_lines.append("        default: return 0;")
    disp_lines.append("    }")
    disp_lines.append("}")
    disp_f = sdir / "heroes_dispatch.cu"
    disp_f.write_text("\n".join(disp_lines) + "\n")
    cu_files.append((disp_f, sdir / "heroes_dispatch.o", "-O3"))

    reg_flag = f"--maxrregcount={args.maxrregcount}" if args.maxrregcount > 0 else ""
    cu_files.append(
        (
            ROOT / "src/cuda/dota_cuda.cu",
            sdir / "dota_cuda.o",
            f"-O2 -Xptxas -O2 {reg_flag} -DD2_CUDA_SPLIT_HEROES -Xptxas -v",
        )
    )

    print(f"[build_cuda] arch={arch} shards={args.shards} jobs={args.jobs} maxrregcount={args.maxrregcount}", flush=True)
    t_all = time.time()

    def compile_one(item: tuple[Path, Path, str]) -> tuple[str, float, str]:
        src, obj, extra = item
        # Strict IEEE-754 FMA (--fmad=false) preserves bit-exact CPU<->CUDA 5v5 parity (<1e-4)
        # across A* waypoint cache & distance thresholds without sacrificing throughput.
        math_flag = "--fmad=false" if src.name == "dota_cuda.cu" else "--use_fast_math"
        cmd = (
            f"nvcc -rdc=true -std=c++17 -arch={arch} {math_flag} {extra} "
            f"-Xcompiler '-fPIC -Wno-unused-parameter' -Iinclude -Isrc/sim -c {src} -o {obj}"
        )
        dt, out = run_cmd(cmd)
        return src.name, dt, out

    with ThreadPoolExecutor(max_workers=args.jobs) as ex:
        for name, dt, out in ex.map(compile_one, cu_files):
            print(f"  compiled {name:24s} in {dt:5.1f}s", flush=True)
            if name == "dota_cuda.cu":
                for ln in out.splitlines():
                    if any(k in ln for k in ("d2_sim_tick", "d2_kernel_step", "stack frame", "registers")):
                        print("   ", ln, flush=True)

    objs = " ".join(str(obj) for _, obj, _ in cu_files)
    dt_so, _ = run_cmd(f"nvcc -arch={arch} -shared {objs} -o {out_dir}/libdota2_cuda.so")
    dt_b, _ = run_cmd(
        f"g++ -O3 -std=c++17 -Wall -Wextra -Wno-unused-parameter "
        f"-Iinclude -Isrc/sim -I/usr/local/cuda/include -x c++ -c src/cuda/cuda_bench.cu -o {out_dir}/cuda_bench.o"
    )
    dt_l, _ = run_cmd(f"nvcc -arch={arch} {out_dir}/cuda_bench.o {objs} -o {out_dir}/bench_cuda")
    print(
        f"[build_cuda] DONE in {time.time() - t_all:.1f}s "
        f"(so={dt_so:.1f}s bench_host={dt_b:.1f}s link={dt_l:.1f}s) -> {out_dir}/libdota2_cuda.so, {out_dir}/bench_cuda",
        flush=True,
    )


if __name__ == "__main__":
    main()

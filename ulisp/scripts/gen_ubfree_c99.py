#!/usr/bin/env python3
"""Deterministic UB-free random C99 program generator for differential testing (Issue #1051).

Generates strictly UB-free C99 programs avoiding:
- division/modulo by zero (always guarded with `((d) ? (d) : 1)`),
- invalid shift counts (always masked `(s & 31)` or `(s & 15)`),
- signed integer overflow (arithmetic uses uint32_t/uint64_t wrap semantics),
- out-of-bounds array indexing (indices masked within bounds).

Also optionally generates C-level EMI twin variants where dead `if (cond_false)`
branches contain mutated dead computations, testing C-level EMI equivalence too.
"""

from __future__ import annotations

import argparse
import pathlib
import random

HEADER = """#include <stdio.h>
#include <stdint.h>

static uint64_t mix64(uint64_t h, uint64_t v) {
    h ^= v + 0x9e3779b97f4a7c15ULL + (h << 6) + (h >> 2);
    return h;
}
"""


def gen_expr(rng: random.Random, var_names: list[str], depth: int = 0) -> str:
    if depth >= 3 or rng.random() < 0.35:
        if var_names and rng.random() < 0.7:
            return rng.choice(var_names)
        return f"{rng.randint(1, 0xFFFF)}U"
    kind = rng.choice(["add", "sub", "mul", "xor", "and", "or", "shl", "shr", "div", "mod", "tern"])
    lhs = gen_expr(rng, var_names, depth + 1)
    rhs = gen_expr(rng, var_names, depth + 1)
    if kind == "add":
        return f"((uint32_t)({lhs}) + (uint32_t)({rhs}))"
    if kind == "sub":
        return f"((uint32_t)({lhs}) - (uint32_t)({rhs}))"
    if kind == "mul":
        return f"((uint32_t)({lhs}) * (uint32_t)({rhs}))"
    if kind == "xor":
        return f"((uint32_t)({lhs}) ^ (uint32_t)({rhs}))"
    if kind == "and":
        return f"((uint32_t)({lhs}) & (uint32_t)({rhs}))"
    if kind == "or":
        return f"((uint32_t)({lhs}) | (uint32_t)({rhs}))"
    if kind == "shl":
        return f"((uint32_t)({lhs}) << ((uint32_t)({rhs}) & 15U))"
    if kind == "shr":
        return f"((uint32_t)({lhs}) >> ((uint32_t)({rhs}) & 15U))"
    if kind == "div":
        return f"((uint32_t)({lhs}) / (((uint32_t)({rhs}) & 0xFFU) + 1U))"
    if kind == "mod":
        return f"((uint32_t)({lhs}) % (((uint32_t)({rhs}) & 0xFFU) + 1U))"
    cond = gen_expr(rng, var_names, depth + 1)
    return f"((((uint32_t)({cond}) & 3U) != 0U) ? (uint32_t)({lhs}) : (uint32_t)({rhs}))"


def generate_program(seed: int, index: int, dead_emi_variant: int = 0) -> str:
    rng = random.Random(seed * 1009 + index)
    a0 = rng.randint(100, 99999)
    b0 = rng.randint(100, 99999)
    c0 = rng.randint(100, 99999)
    d0 = rng.randint(100, 99999)
    arr_init = ", ".join(f"{rng.randint(1, 5000)}U" for _ in range(8))

    vars_pool = ["x", "y", "z", "w", "arr[idx & 7U]"]
    lines = [
        HEADER,
        f"struct State_{index} {{ uint32_t a; uint32_t b; uint64_t hash; }};",
        "",
        f"static uint32_t helper_{index}(uint32_t x, uint32_t y) {{",
        "    uint32_t arr[8] = { " + arr_init + " };",
        "    uint32_t z = x ^ (y + 13U);",
        "    uint32_t w = (x * 3U) + 7U;",
        "    uint32_t idx = (x ^ y) & 7U;",
    ]

    steps = rng.randint(4, 7)
    for s in range(steps):
        target = rng.choice(["x", "y", "z", "w"])
        expr = gen_expr(rng, vars_pool)
        lines.append(f"    {target} = {expr};")
        if s % 2 == 1:
            e1 = gen_expr(rng, ["x", "y", "z"])
            e2 = gen_expr(rng, ["x", "y", "w"])
            lines.append(f"    if (({target} & 1U) == 0U) {{")
            lines.append(f"        arr[({target} >> 1) & 7U] ^= {e1};")
            lines.append("    } else {")
            lines.append(f"        arr[({target} >> 2) & 7U] += {e2};")
            lines.append("    }")

    # Inject a deterministic false condition with controllable dead code for EMI verification
    lines.append("    if ((x & 0U) != 0U) {")
    if dead_emi_variant == 0:
        lines.append("        z ^= 0x12345678U;")
        lines.append("        w += arr[0] * 3U;")
    elif dead_emi_variant == 1:
        # Completely stripped dead branch
        lines.append("        (void)z;")
    else:
        # Heavily mutated dead branch (use independent PRNG so live code stays bit-identical)
        dead_rng = random.Random(seed * 997 + index)
        dead_expr = gen_expr(dead_rng, ["x", "y", "z", "w"])
        lines.append(f"        w = {dead_expr} ^ 0xdeadbeefU;")
        lines.append(f"        arr[1] = {dead_expr};")
    lines.append("    }")

    # Switch statement + bounded loop
    sw = rng.randint(0, 3)
    lines.append("    switch ((x ^ y) & 3U) {")
    for k in range(4):
        op = "+" if k % 2 == 0 else "^"
        lines.append(f"        case {k}U: z {op}= (uint32_t)({(k + 1) * 31}U + (y & 63U)); break;")
    lines.append(f"        default: z += {sw + 1}U; break;")
    lines.append("    }")
    lines.append("    return z ^ w ^ arr[idx & 7U];")
    lines.append("}")
    lines.append("")
    lines.append("int main(void) {")
    lines.append(f"    struct State_{index} st = {{ {a0}U, {b0}U, {c0}ULL }};")
    lines.append(f"    uint32_t acc = {d0}U;")
    loop_n = rng.randint(5, 10)
    lines.append(f"    for (int i = 0; i < {loop_n}; i++) {{")
    lines.append(f"        uint32_t r = helper_{index}(st.a + (uint32_t)i, st.b ^ acc);")
    lines.append("        st.a = (st.a * 1664525U) + 1013904223U + r;")
    lines.append("        st.b = (st.b ^ r) + (uint32_t)i;")
    lines.append("        st.hash = mix64(st.hash, ((uint64_t)r << 32) | st.a);")
    lines.append("        acc ^= r + (uint32_t)(st.hash & 0xFFFFU);")
    lines.append("    }")
    lines.append('    printf("checksum=%llu\\n", (unsigned long long)st.hash);')
    lines.append("    return (int)(st.hash & 127ULL);")
    lines.append("}")
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate deterministic UB-free C99 programs")
    parser.add_argument("--seed", type=int, default=1051)
    parser.add_argument("--count", type=int, default=32)
    parser.add_argument("--out-dir", type=pathlib.Path, required=True)
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    for i in range(args.count):
        src = generate_program(args.seed, i, dead_emi_variant=0)
        (args.out_dir / f"fuzz_{i:03d}.c").write_text(src)
        # Emit an EMI twin for the first 8 cases to double-check C-level EMI parity
        if i < 8:
            twin = generate_program(args.seed, i, dead_emi_variant=(i % 2) + 1)
            (args.out_dir / f"fuzz_{i:03d}_emi.c").write_text(twin)


if __name__ == "__main__":
    main()

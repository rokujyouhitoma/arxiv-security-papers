#!/usr/bin/env python3
"""Deterministic SysV AMD64 ABI random layout & bidirectional cross-link generator (Issue #1050).

Generates C99 test pairs (`abi_shared.h`, `abi_ulisp.c`, `abi_host.c`) exercising:
  - Small <=8B INTEGER & SSE structs
  - 9..16B (INTEGER, INTEGER), (SSE, SSE), (INTEGER, SSE), (SSE, INTEGER) aggregates
  - Nested structs/unions and fixed arrays inside structs
  - Signed/unsigned bitfields with zero-width `:0` and unnamed padding bitfields
  - >16B MEMORY structs passed by value and returned via hidden sret pointer
  - High-arity GPR (>6) / XMM (>8) stack spilling & all-or-nothing 16B boundary
  - Variadic (`va_list`) functions with mixed scalars, <=16B structs, and >16B structs
  - sizeof / _Alignof / __builtin_offsetof parity oracle between Host (GCC/Clang) & ulisp-cc
"""

from __future__ import annotations

import argparse
import dataclasses
import pathlib
import random
from typing import Callable


@dataclasses.dataclass
class FieldSpec:
    name: str
    ctype: str
    kind: str  # 'int', 'uint', 'float', 'double', 'array', 'struct', 'union', 'bf_u', 'bf_s', 'pad_bf'
    bits: int = 0
    arr_len: int = 0
    elem_ctype: str = ""
    elem_kind: str = ""
    sub_fields: list[FieldSpec] = dataclasses.field(default_factory=list)
    active_union_idx: int = 0
    check_offset: bool = True


@dataclasses.dataclass
class StructSpec:
    tag: str  # e.g. 'struct S0' or 'union U3'
    is_union: bool
    category: str
    fields: list[FieldSpec]
    helpers: list[str] = dataclasses.field(default_factory=list)


SHARED_PREAMBLE = """#ifndef ABI_SHARED_H
#define ABI_SHARED_H

#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>

static uint64_t abi_mix64(uint64_t h, uint64_t v) {
    h ^= v + 0x9e3779b97f4a7c15ULL + (h << 6) + (h >> 2);
    return h;
}

static uint64_t abi_dval(double d) {
    return (uint64_t)((int64_t)(d * 8.0));
}

static uint64_t abi_fval(float f) {
    return (uint64_t)((int64_t)(f * 8.0));
}
"""


def _rand_dyadic(rng: random.Random, is_float: bool) -> str:
    n = rng.randint(-200, 200)
    if n == 0:
        n = 3
    val = n * 0.125
    suffix = "f" if is_float else ""
    return f"({val:.3f}{suffix})"


def _rand_int_lit(rng: random.Random, ctype: str, bits: int = 0) -> str:
    if bits > 0:
        if ctype.startswith("unsigned") or ctype == "uint64_t":
            cap = min((1 << bits) - 1, 0xFFFFF)
            return f"{rng.randint(1, max(1, cap))}U"
        cap = min((1 << max(bits - 1, 1)) - 1, 0xFFF)
        v = rng.randint(-cap, cap)
        return f"({v})"
    if ctype in ("char", "signed char"):
        return f"({rng.randint(-100, 100)})"
    if ctype in ("unsigned char", "uint8_t"):
        return f"{rng.randint(1, 250)}U"
    if ctype == "short":
        return f"({rng.randint(-10000, 10000)})"
    if ctype in ("unsigned short", "uint16_t"):
        return f"{rng.randint(1, 60000)}U"
    if ctype in ("int", "int32_t"):
        return f"({rng.randint(-1000000, 1000000)})"
    if ctype in ("unsigned int", "unsigned", "uint32_t"):
        return f"{rng.randint(1, 2000000000)}U"
    if ctype == "float":
        return _rand_dyadic(rng, True)
    if ctype == "double":
        return _rand_dyadic(rng, False)
    if ctype in ("unsigned long", "uint64_t"):
        return f"{rng.randint(1, 0xFFFFFFFF)}ULL"
    return f"({rng.randint(-1000000000, 1000000000)}LL)"


def _emit_struct_def(spec: StructSpec) -> str:
    out: list[str] = []
    out.extend(spec.helpers)
    kw = "union" if spec.is_union else "struct"
    name = spec.tag.split()[1]
    out.append(f"{kw} {name} {{")
    for f in spec.fields:
        if f.kind == "array":
            out.append(f"    {f.elem_ctype} {f.name}[{f.arr_len}];")
        elif f.kind in ("bf_u", "bf_s"):
            out.append(f"    {f.ctype} {f.name} : {f.bits};")
        elif f.kind == "pad_bf":
            out.append(f"    {f.ctype} : {f.bits};")
        else:
            out.append(f"    {f.ctype} {f.name};")
    out.append("};")
    return "\n".join(out)


def _emit_init_and_hash_for_field(
    rng: random.Random,
    var: str,
    f: FieldSpec,
    inits: list[str],
    hashes: list[str],
    offset_exprs: list[tuple[str, str]],
    parent_type: str,
    prefix: str = "",
) -> None:
    acc = f"{var}.{f.name}" if not prefix else f"{prefix}.{f.name}"
    if f.kind == "pad_bf":
        return
    if f.kind in ("int", "uint", "bf_u", "bf_s"):
        lit = _rand_int_lit(rng, f.ctype, f.bits)
        inits.append(f"    {acc} = {lit};")
        hashes.append(f"    h = abi_mix64(h, (uint64_t)(int64_t){acc});")
        if f.check_offset and f.kind in ("int", "uint"):
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
    elif f.kind == "float":
        lit = _rand_dyadic(rng, True)
        inits.append(f"    {acc} = {lit};")
        hashes.append(f"    h = abi_mix64(h, abi_fval({acc}));")
        if f.check_offset:
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
    elif f.kind == "double":
        lit = _rand_dyadic(rng, False)
        inits.append(f"    {acc} = {lit};")
        hashes.append(f"    h = abi_mix64(h, abi_dval({acc}));")
        if f.check_offset:
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
    elif f.kind == "array":
        for idx in range(f.arr_len):
            lit = _rand_int_lit(rng, f.elem_ctype)
            inits.append(f"    {acc}[{idx}] = {lit};")
            if f.elem_kind == "float":
                hashes.append(f"    h = abi_mix64(h, abi_fval({acc}[{idx}]));")
            elif f.elem_kind == "double":
                hashes.append(f"    h = abi_mix64(h, abi_dval({acc}[{idx}]));")
            else:
                hashes.append(f"    h = abi_mix64(h, (uint64_t)(int64_t){acc}[{idx}]);")
        if f.check_offset:
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
    elif f.kind == "struct":
        if f.check_offset:
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
        sub_prefix = acc
        for sf in f.sub_fields:
            _emit_init_and_hash_for_field(
                rng, var, sf, inits, hashes, offset_exprs, parent_type, sub_prefix
            )
    elif f.kind == "union":
        if f.check_offset:
            path = f.name if not prefix else f"{prefix.split('.', 1)[1]}.{f.name}"
            offset_exprs.append((parent_type, path))
        active_f = f.sub_fields[f.active_union_idx]
        sub_prefix = acc
        _emit_init_and_hash_for_field(
            rng, var, active_f, inits, hashes, offset_exprs, parent_type, sub_prefix
        )


def _build_random_struct(rng: random.Random, idx: int, category: str) -> StructSpec:
    tag = f"struct S_{idx}"
    helpers: list[str] = []
    if category == "int_le8":
        choices: list[list[FieldSpec]] = [
            [FieldSpec("a", "char", "int"), FieldSpec("b", "short", "int"), FieldSpec("c", "int", "int")],
            [FieldSpec("a", "unsigned char", "uint"), FieldSpec("b", "uint8_t", "uint"), FieldSpec("c", "uint16_t", "uint")],
            [FieldSpec("k", "unsigned int", "uint"), FieldSpec("arr", "", "array", arr_len=3, elem_ctype="uint8_t", elem_kind="uint")],
        ]
        fields = list(rng.choice(choices))
        rng.shuffle(fields)
        return StructSpec(tag, False, category, fields)

    if category == "sse_le8":
        variants = [
            [FieldSpec("f0", "float", "float")],
            [FieldSpec("f0", "float", "float"), FieldSpec("f1", "float", "float")],
            [FieldSpec("d0", "double", "double")],
        ]
        return StructSpec(tag, False, category, variants[idx % len(variants)])

    if category == "int_int_16":
        choices = [
            [FieldSpec("x", "long", "int"), FieldSpec("y", "int", "int"), FieldSpec("z", "char", "int")],
            [FieldSpec("lo", "uint64_t", "uint"), FieldSpec("hi", "uint64_t", "uint")],
            [FieldSpec("tag", "int", "int"), FieldSpec("arr", "", "array", arr_len=3, elem_ctype="int", elem_kind="int")],
        ]
        return StructSpec(tag, False, category, choices[idx % len(choices)])

    if category == "sse_sse_16":
        choices = [
            [FieldSpec("a", "double", "double"), FieldSpec("b", "double", "double")],
            [FieldSpec("fv", "", "array", arr_len=3, elem_ctype="float", elem_kind="float")],
            [FieldSpec("x", "float", "float"), FieldSpec("y", "float", "float"), FieldSpec("z", "double", "double")],
        ]
        return StructSpec(tag, False, category, choices[idx % len(choices)])

    if category == "int_sse_16":
        choices = [
            [FieldSpec("i0", "long", "int"), FieldSpec("d0", "double", "double")],
            [FieldSpec("c0", "char", "int"), FieldSpec("i1", "int", "int"), FieldSpec("d0", "double", "double")],
            [FieldSpec("u0", "uint32_t", "uint"), FieldSpec("u1", "uint16_t", "uint"), FieldSpec("f0", "float", "float"), FieldSpec("f1", "float", "float")],
        ]
        return StructSpec(tag, False, category, choices[idx % len(choices)])

    if category == "sse_int_16":
        choices = [
            [FieldSpec("d0", "double", "double"), FieldSpec("i0", "long", "int")],
            [FieldSpec("f0", "float", "float"), FieldSpec("f1", "float", "float"), FieldSpec("c0", "char", "int"), FieldSpec("s0", "short", "int")],
            [FieldSpec("d0", "double", "double"), FieldSpec("arr", "", "array", arr_len=3, elem_ctype="uint16_t", elem_kind="uint")],
        ]
        return StructSpec(tag, False, category, choices[idx % len(choices)])

    if category == "bitfield":
        variants = [
            [
                FieldSpec("a", "unsigned int", "bf_u", bits=rng.randint(3, 7)),
                FieldSpec("", "int", "pad_bf", bits=0, check_offset=False),
                FieldSpec("b", "int", "bf_s", bits=rng.randint(4, 9)),
                FieldSpec("c", "unsigned int", "bf_u", bits=11),
                FieldSpec("tail", "short", "int"),
            ],
            [
                FieldSpec("x", "unsigned long", "bf_u", bits=35),
                FieldSpec("y", "unsigned long", "bf_u", bits=29),
                FieldSpec("z", "long", "bf_s", bits=19),
                FieldSpec("chk", "int", "int"),
            ],
            [
                FieldSpec("b0", "unsigned char", "bf_u", bits=3),
                FieldSpec("", "unsigned int", "pad_bf", bits=4, check_offset=False),
                FieldSpec("b1", "int", "bf_s", bits=6),
                FieldSpec("b2", "unsigned short", "bf_u", bits=9),
                FieldSpec("f", "double", "double"),
            ],
        ]
        return StructSpec(tag, False, category, variants[idx % len(variants)])

    if category == "nested_union":
        sub_name = f"Sub_{idx}"
        uni_name = f"Uni_{idx}"
        sub_fields = [
            FieldSpec("sa", rng.choice(["int", "short", "char"]), "int"),
            FieldSpec("sb", rng.choice(["float", "double"]), "float" if rng.random() < 0.5 else "double"),
        ]
        # Switch float/double field kind cleanly
        for sf in sub_fields:
            if sf.ctype in ("float", "double"):
                sf.kind = sf.ctype
        helpers.append(
            f"struct {sub_name} {{\n"
            + "\n".join(f"    {sf.ctype} {sf.name};" for sf in sub_fields)
            + "\n};"
        )
        u_fields = [
            FieldSpec("as_i", "long", "int", check_offset=False),
            FieldSpec("as_d", "double", "double", check_offset=False),
            FieldSpec("as_sub", f"struct {sub_name}", "struct", sub_fields=sub_fields, check_offset=False),
        ]
        helpers.append(
            f"union {uni_name} {{\n"
            + "\n".join(f"    {uf.ctype} {uf.name};" for uf in u_fields)
            + "\n};"
        )
        active = rng.randint(0, len(u_fields) - 1)
        fields = [
            FieldSpec("hdr", "int", "int"),
            FieldSpec("in", f"struct {sub_name}", "struct", sub_fields=sub_fields),
            FieldSpec("uni", f"union {uni_name}", "union", sub_fields=u_fields, active_union_idx=active),
            FieldSpec("end", "uint64_t", "uint"),
        ]
        return StructSpec(tag, False, category, fields, helpers=helpers)

    # category == "memory_gt16"
    extra_cnt = rng.randint(3, 6)
    fields = []
    scalar_pool = [
        ("char", "int"),
        ("short", "int"),
        ("int", "int"),
        ("long", "int"),
        ("uint64_t", "uint"),
        ("float", "float"),
        ("double", "double"),
    ]
    for j in range(extra_cnt):
        ct, kd = rng.choice(scalar_pool)
        fields.append(FieldSpec(f"m{j}", ct, kd))
    # Guarantee total size > 16B with at least three 8-byte fields
    fields.append(FieldSpec("pad_l0", "long", "int"))
    fields.append(FieldSpec("pad_d0", "double", "double"))
    fields.append(FieldSpec("pad_l1", "uint64_t", "uint"))
    return StructSpec(tag, False, category, fields)


def generate_suite(seed: int, count: int) -> tuple[str, str, str]:
    rng = random.Random(seed)
    categories = [
        "int_le8",
        "sse_le8",
        "int_int_16",
        "sse_sse_16",
        "int_sse_16",
        "sse_int_16",
        "bitfield",
        "nested_union",
        "memory_gt16",
    ]
    call_modes = [
        "ret_hash_byval",
        "ret_struct_byval",
        "spill_gpr",
        "spill_sse",
        "all_or_nothing_gpr",
        "all_or_nothing_sse",
        "varargs_mix",
    ]

    specs: list[StructSpec] = []
    all_offsets: list[tuple[str, str]] = []
    header_defs: list[str] = [SHARED_PREAMBLE]
    decls: list[str] = []
    ulisp_defs: list[str] = ['#include "abi_shared.h"', ""]
    host_defs: list[str] = ['#include "abi_shared.h"', "#include <stdio.h>", ""]

    # Always-available helper structs for varargs & all-or-nothing spill tests
    helper_structs = """struct AbiHelpII { long a; long b; };
struct AbiHelpFF { double x; double y; };
struct AbiHelpIF { long i; double d; };
struct AbiHelpFI { double d; long i; };
struct AbiHelpMem { long a; long b; double c; long d; };
"""
    header_defs.append(helper_structs)

    host_call_ulisp_checks: list[str] = []
    ulisp_call_host_checks: list[str] = []

    for i in range(count):
        cat = categories[i % len(categories)]
        mode = call_modes[i % len(call_modes)]
        spec = _build_random_struct(rng, i, cat)
        specs.append(spec)
        header_defs.append(_emit_struct_def(spec))
        header_defs.append("")

        inits: list[str] = []
        hashes: list[str] = []
        local_offs: list[tuple[str, str]] = []
        for f in spec.fields:
            _emit_init_and_hash_for_field(rng, "s", f, inits, hashes, local_offs, spec.tag)
        all_offsets.extend(local_offs)

        # Build compute_hash static helper in shared header
        hash_fn = f"abi_hash_S_{i}"
        header_defs.append(f"static uint64_t {hash_fn}({spec.tag} s) {{")
        header_defs.append("    uint64_t h = 0x123456789abcdef0ULL;")
        header_defs.extend(hashes)
        header_defs.append("    return h;")
        header_defs.append("}")
        header_defs.append("")

        # Build signature & verifier per mode
        init_body = "\n".join(inits)
        scalar_i = rng.randint(10, 999)
        scalar_d = _rand_dyadic(rng, False)

        if mode == "ret_struct_byval":
            # Takes struct S_i + extra scalar/double, mutates one deterministic scalar if present, returns struct S_i
            sig_u = f"{spec.tag} ulisp_fn_{i}({spec.tag} s, long delta, double ddelta)"
            sig_h = f"{spec.tag} host_fn_{i}({spec.tag} s, long delta, double ddelta)"
            decls.append(f"{sig_u};")
            decls.append(f"{sig_h};")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            # Add salt field mutation for scalar end field if int/uint, else pass through mutated copy
            mutate_line = ""
            for f in spec.fields:
                if f.kind in ("int", "uint"):
                    mutate_line = f"    s.{f.name} = ({f.ctype})(s.{f.name} + 3);"
                    break
                if f.kind == "double":
                    mutate_line = f"    s.{f.name} = s.{f.name} + 0.5;"
                    break
                if f.kind == "float":
                    mutate_line = f"    s.{f.name} = s.{f.name} + 0.5f;"
                    break

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"{spec.tag} {fname}({spec.tag} s, long delta, double ddelta) {{")
                if mutate_line:
                    fn_list.append(mutate_line)
                fn_list.append("    (void)delta; (void)ddelta;")
                fn_list.append("    return s;")
                fn_list.append("}")
                fn_list.append("")

            # Caller verification (Direction A in host_defs, Direction B in ulisp_defs)
            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    {spec.tag} exp = s;")
                if mutate_line:
                    fn_list.append(mutate_line.replace("    s.", "    exp."))
                fn_list.append(f"    {spec.tag} got = {callee}(s, {scalar_i}LL, {scalar_d});")
                fn_list.append(f"    if ({hash_fn}(got) != {hash_fn}(exp)) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        elif mode == "spill_gpr":
            gvals = [rng.randint(-50000, 50000) for _ in range(9)]
            sig_args = (
                "long g0, int g1, long g2, unsigned int g3, long g4, int g5, "
                f"{spec.tag} s, long g6, long g7, int g8"
            )
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append(f"    uint64_t h = {hash_fn}(s);")
                for gk in ("g0", "g1", "g2", "g3", "g4", "g5", "g6", "g7", "g8"):
                    fn_list.append(f"    h = abi_mix64(h, (uint64_t)(int64_t){gk});")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    uint64_t exp = {hash_fn}(s);")
                for gv, (gk, pty) in zip(
                    gvals,
                    (
                        ("g0", "long"),
                        ("g1", "int"),
                        ("g2", "long"),
                        ("g3", "unsigned int"),
                        ("g4", "long"),
                        ("g5", "int"),
                        ("g6", "long"),
                        ("g7", "long"),
                        ("g8", "int"),
                    ),
                ):
                    fn_list.append(f"    exp = abi_mix64(exp, (uint64_t)(int64_t)(({pty})({gv})));")
                call_args = ", ".join(str(v) for v in gvals[:6]) + ", s, " + ", ".join(str(v) for v in gvals[6:])
                fn_list.append(f"    uint64_t got = {callee}({call_args});")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        elif mode == "spill_sse":
            dvals = [_rand_dyadic(rng, False) for _ in range(10)]
            sig_args = (
                "double x0, float x1, double x2, double x3, float x4, double x5, "
                "double x6, float x7, "
                f"{spec.tag} s, double x8, float x9"
            )
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append(f"    uint64_t h = {hash_fn}(s);")
                for xk, is_f in (("x0", False), ("x1", True), ("x2", False), ("x3", False),
                                ("x4", True), ("x5", False), ("x6", False), ("x7", True),
                                ("x8", False), ("x9", True)):
                    hf = "abi_fval" if is_f else "abi_dval"
                    fn_list.append(f"    h = abi_mix64(h, {hf}({xk}));")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            call_list = (
                f"{dvals[0]}, (float){dvals[1]}, {dvals[2]}, {dvals[3]}, (float){dvals[4]}, "
                f"{dvals[5]}, {dvals[6]}, (float){dvals[7]}, s, {dvals[8]}, (float){dvals[9]}"
            )
            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    uint64_t exp = {hash_fn}(s);")
                for k_idx, dv in enumerate(dvals):
                    if k_idx in (1, 4, 7, 9):
                        fn_list.append(f"    exp = abi_mix64(exp, abi_fval((float){dv}));")
                    else:
                        fn_list.append(f"    exp = abi_mix64(exp, abi_dval({dv}));")
                fn_list.append(f"    uint64_t got = {callee}({call_list});")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        elif mode == "all_or_nothing_gpr":
            # 5 GPRs used, then 16B PairII MUST spill completely to stack, then 6th GPR (r9) MUST be used!
            vals = [rng.randint(-10000, 10000) for _ in range(8)]
            sig_args = f"long a, long b, long c, long d, long e, struct AbiHelpII p16, long tail_r9, {spec.tag} s"
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append(f"    uint64_t h = {hash_fn}(s);")
                for nm in ("a", "b", "c", "d", "e", "p16.a", "p16.b", "tail_r9"):
                    fn_list.append(f"    h = abi_mix64(h, (uint64_t)(int64_t){nm});")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    struct AbiHelpII p16 = {{ {vals[5]}LL, {vals[6]}LL }};")
                fn_list.append(f"    uint64_t exp = {hash_fn}(s);")
                for v in vals:
                    fn_list.append(f"    exp = abi_mix64(exp, (uint64_t)(int64_t)({v}LL));")
                fn_list.append(f"    uint64_t got = {callee}({vals[0]}LL, {vals[1]}LL, {vals[2]}LL, {vals[3]}LL, {vals[4]}LL, p16, {vals[7]}LL, s);")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        elif mode == "all_or_nothing_sse":
            # 7 XMMs used, then 16B PairFF MUST spill completely to stack, then 8th XMM (xmm7) gets tail!
            dv = [_rand_dyadic(rng, False) for _ in range(10)]
            sig_args = (
                "double d0, double d1, double d2, double d3, double d4, double d5, double d6, "
                f"struct AbiHelpFF p16, double tail_xmm7, {spec.tag} s"
            )
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append(f"    uint64_t h = {hash_fn}(s);")
                for nm in ("d0", "d1", "d2", "d3", "d4", "d5", "d6", "p16.x", "p16.y", "tail_xmm7"):
                    fn_list.append(f"    h = abi_mix64(h, abi_dval({nm}));")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    struct AbiHelpFF p16 = {{ {dv[7]}, {dv[8]} }};")
                fn_list.append(f"    uint64_t exp = {hash_fn}(s);")
                for d in dv:
                    fn_list.append(f"    exp = abi_mix64(exp, abi_dval({d}));")
                fn_list.append(f"    uint64_t got = {callee}({dv[0]}, {dv[1]}, {dv[2]}, {dv[3]}, {dv[4]}, {dv[5]}, {dv[6]}, p16, {dv[9]}, s);")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        elif mode == "varargs_mix":
            va_k = rng.randint(10, 999)
            va_d = _rand_dyadic(rng, False)
            va_l1 = rng.randint(-99999, 99999)
            va_l2 = rng.randint(-99999, 99999)
            sig_args = f"int tag, {spec.tag} s, ..."
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append("    va_list ap;")
                fn_list.append("    va_start(ap, s);")
                fn_list.append("    int a0 = va_arg(ap, int);")
                fn_list.append("    double a1 = va_arg(ap, double);")
                fn_list.append("    struct AbiHelpII a2 = va_arg(ap, struct AbiHelpII);")
                fn_list.append("    struct AbiHelpIF a3 = va_arg(ap, struct AbiHelpIF);")
                fn_list.append("    struct AbiHelpMem a4 = va_arg(ap, struct AbiHelpMem);")
                fn_list.append("    va_end(ap);")
                fn_list.append(f"    uint64_t h = abi_mix64({hash_fn}(s), (uint64_t)(int64_t)tag);")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a0);")
                fn_list.append("    h = abi_mix64(h, abi_dval(a1));")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a2.a);")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a2.b);")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a3.i);")
                fn_list.append("    h = abi_mix64(h, abi_dval(a3.d));")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a4.a);")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a4.b);")
                fn_list.append("    h = abi_mix64(h, abi_dval(a4.c));")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)a4.d);")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    struct AbiHelpII a2 = {{ {va_l1}LL, {va_l2}LL }};")
                fn_list.append(f"    struct AbiHelpIF a3 = {{ {va_k}LL, {va_d} }};")
                fn_list.append(f"    struct AbiHelpMem a4 = {{ {va_l2}LL, {va_k}LL, {va_d}, {va_l1}LL }};")
                fn_list.append(f"    uint64_t exp = abi_mix64({hash_fn}(s), (uint64_t)(int64_t){i});")
                fn_list.append(f"    exp = abi_mix64(exp, (uint64_t)(int64_t){va_k});")
                fn_list.append(f"    exp = abi_mix64(exp, abi_dval({va_d}));")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a2.a);")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a2.b);")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a3.i);")
                fn_list.append("    exp = abi_mix64(exp, abi_dval(a3.d));")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a4.a);")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a4.b);")
                fn_list.append("    exp = abi_mix64(exp, abi_dval(a4.c));")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)a4.d);")
                fn_list.append(f"    uint64_t got = {callee}({i}, s, {va_k}, {va_d}, a2, a3, a4);")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        else:  # ret_hash_byval: multiple structs including S_i and mixed scalars
            dval = _rand_dyadic(rng, False)
            fval = _rand_dyadic(rng, True)
            sig_args = f"int tag, {spec.tag} s, struct AbiHelpFI fi, double dv, float fv"
            decls.append(f"uint64_t ulisp_fn_{i}({sig_args});")
            decls.append(f"uint64_t host_fn_{i}({sig_args});")
            decls.append(f"int ulisp_verify_host_{i}(void);")

            for fn_list, fname in ((ulisp_defs, f"ulisp_fn_{i}"), (host_defs, f"host_fn_{i}")):
                fn_list.append(f"uint64_t {fname}({sig_args}) {{")
                fn_list.append(f"    uint64_t h = abi_mix64({hash_fn}(s), (uint64_t)(int64_t)tag);")
                fn_list.append("    h = abi_mix64(h, abi_dval(fi.d));")
                fn_list.append("    h = abi_mix64(h, (uint64_t)(int64_t)fi.i);")
                fn_list.append("    h = abi_mix64(h, abi_dval(dv));")
                fn_list.append("    h = abi_mix64(h, abi_fval(fv));")
                fn_list.append("    return h;")
                fn_list.append("}")
                fn_list.append("")

            for fn_list, vname, callee in (
                (host_defs, f"host_verify_ulisp_{i}", f"ulisp_fn_{i}"),
                (ulisp_defs, f"ulisp_verify_host_{i}", f"host_fn_{i}"),
            ):
                fn_list.append(f"int {vname}(void) {{")
                fn_list.append(f"    {spec.tag} s;")
                fn_list.append(init_body)
                fn_list.append(f"    struct AbiHelpFI fi = {{ {dval}, {scalar_i}LL }};")
                fn_list.append(f"    uint64_t exp = abi_mix64({hash_fn}(s), (uint64_t)(int64_t){i});")
                fn_list.append("    exp = abi_mix64(exp, abi_dval(fi.d));")
                fn_list.append("    exp = abi_mix64(exp, (uint64_t)(int64_t)fi.i);")
                fn_list.append(f"    exp = abi_mix64(exp, abi_dval({dval}));")
                fn_list.append(f"    exp = abi_mix64(exp, abi_fval({fval}));")
                fn_list.append(f"    uint64_t got = {callee}({i}, s, fi, {dval}, {fval});")
                fn_list.append(f"    if (got != exp) return {1000 + i};")
                fn_list.append("    return 0;")
                fn_list.append("}")
                fn_list.append("")

        host_call_ulisp_checks.append(f"    if ((rc = host_verify_ulisp_{i}()) != 0) {{ printf(\"FAIL host->ulisp case {i} (%s/%s) rc=%d\\n\", \"{cat}\", \"{mode}\", rc); return rc; }}")
        ulisp_call_host_checks.append(f"    if ((rc = ulisp_verify_host_{i}()) != 0) {{ printf(\"FAIL ulisp->host case {i} (%s/%s) rc=%d\\n\", \"{cat}\", \"{mode}\", rc); return rc; }}")

    n_types = len(specs)
    n_offs = len(all_offsets)
    decls.append(f"#define ABI_FUZZ_COUNT {count}")
    decls.append(f"#define ABI_LAYOUT_TYPE_COUNT {n_types}")
    decls.append(f"#define ABI_LAYOUT_OFF_COUNT {n_offs}")
    decls.append("void ulisp_collect_layout(uint64_t *sizes, uint64_t *aligns, uint64_t *offs);")
    decls.append("void host_collect_layout(uint64_t *sizes, uint64_t *aligns, uint64_t *offs);")

    header_defs.extend(decls)
    header_defs.append("")
    header_defs.append("#endif")

    for target_defs, fn_name in ((ulisp_defs, "ulisp_collect_layout"), (host_defs, "host_collect_layout")):
        target_defs.append(f"void {fn_name}(uint64_t *sizes, uint64_t *aligns, uint64_t *offs) {{")
        for idx, sp in enumerate(specs):
            target_defs.append(f"    sizes[{idx}] = (uint64_t)sizeof({sp.tag});")
            target_defs.append(f"    aligns[{idx}] = (uint64_t)_Alignof({sp.tag});")
        for oidx, (parent_ty, mpath) in enumerate(all_offsets):
            target_defs.append(f"    offs[{oidx}] = (uint64_t)__builtin_offsetof({parent_ty}, {mpath});")
        target_defs.append("}")
        target_defs.append("")

    # Build host main() running layout oracle + bidirectional cross-links
    main_lines = [
        "int main(void) {",
        f"    uint64_t u_sz[{n_types}], h_sz[{n_types}];",
        f"    uint64_t u_al[{n_types}], h_al[{n_types}];",
        f"    uint64_t u_off[{max(1, n_offs)}], h_off[{max(1, n_offs)}];",
        "    ulisp_collect_layout(u_sz, u_al, u_off);",
        "    host_collect_layout(h_sz, h_al, h_off);",
        f"    for (int i = 0; i < {n_types}; i++) {{",
        "        if (u_sz[i] != h_sz[i] || u_al[i] != h_al[i]) {",
        '            printf("FAIL layout type=%d ulisp=(%llu,%llu) host=(%llu,%llu)\\n", i, (unsigned long long)u_sz[i], (unsigned long long)u_al[i], (unsigned long long)h_sz[i], (unsigned long long)h_al[i]);',
        "            return 2;",
        "        }",
        "    }",
        f"    for (int i = 0; i < {n_offs}; i++) {{",
        "        if (u_off[i] != h_off[i]) {",
        '            printf("FAIL offset idx=%d ulisp=%llu host=%llu\\n", i, (unsigned long long)u_off[i], (unsigned long long)h_off[i]);',
        "            return 3;",
        "        }",
        "    }",
        "    int rc = 0;",
    ]
    main_lines.extend(host_call_ulisp_checks)
    main_lines.extend(ulisp_call_host_checks)
    main_lines.append(f'    printf("SYSV_ABI_FUZZ_PASS:%d\\n", {count});')
    main_lines.append("    return 0;")
    main_lines.append("}")
    host_defs.extend(main_lines)

    return "\n".join(header_defs) + "\n", "\n".join(ulisp_defs) + "\n", "\n".join(host_defs) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Deterministic SysV AMD64 ABI random cross-link test generator.")
    parser.add_argument("--seed", type=int, default=1050, help="Deterministic PRNG seed (default: 1050)")
    parser.add_argument("--count", type=int, default=48, help="Number of random ABI cases to generate (default: 48)")
    parser.add_argument("--out-dir", type=pathlib.Path, required=True, help="Output directory")
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    hdr, ulisp_src, host_src = generate_suite(args.seed, args.count)
    (args.out_dir / "abi_shared.h").write_text(hdr, encoding="utf-8")
    (args.out_dir / "abi_ulisp.c").write_text(ulisp_src, encoding="utf-8")
    (args.out_dir / "abi_host.c").write_text(host_src, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

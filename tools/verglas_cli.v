// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 buntatoes
//
// Cross-platform Verglas CLI written in V and linked directly against the
// freestanding H object (build/verglas.o) via include/verglas.h.
//
// Subcommands:
//   verglas-cli info                  Print live H ABI, upscaling & Fast-RT presets
//   verglas-cli build-shaders [out]   Emit verified Corbel IR (.cbir) compute shaders
//   verglas-cli inspect-cbir [dir]    Inspect compiled Corbel IR (.cbir) headers

module main

import os

#flag -I@DIR/../include
#flag @DIR/../build/verglas.o
#include "verglas.h"

@[typedef]
struct C.VerglasExtent {
	width  u32
	height u32
}

@[typedef]
struct C.VerglasPtQualityParams {
	mode            u32
	spp             u32
	max_bounces     u32
	full_res        u8
	checkerboard    u8
	pad0            u8
	pad1            u8
	atrous_iters    u32
	max_hist_frames f32
	sun_ang_rad     f32
}

fn C.verglas_abi_version() u32
fn C.verglas_quality_scale_factor(quality u32) f32
fn C.verglas_scaled_extent(out_w u32, out_h u32, quality u32) C.VerglasExtent
fn C.verglas_pt_probe_count() u32
fn C.verglas_pt_probe_c0_spacing() f32
fn C.verglas_pt_probe_c1_spacing() f32
fn C.verglas_pt_quality_params(pt_mode u32) C.VerglasPtQualityParams

struct CbirHeader {
	version     u16
	stage       u16
	insn_count  u32
	const_count u32
	loop_fuel   u32
	max_regs    u8
	wg_x        u16
	wg_y        u16
	wg_z        u16
}

fn read_u16_le(b []u8, off int) u16 {
	return u16(b[off]) | (u16(b[off + 1]) << 8)
}

fn read_u32_le(b []u8, off int) u32 {
	return u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
}

fn parse_cbir_header(data []u8) !CbirHeader {
	if data.len < 64 {
		return error('file smaller than 64-byte CBIR header+seal (${data.len} bytes)')
	}
	magic := read_u32_le(data, 0)
	if magic != 0x52494243 {
		return error('invalid CBIR magic 0x${magic:08x}')
	}
	ver := read_u16_le(data, 4)
	stage := read_u16_le(data, 6)
	if ver != 1 || stage < 1 || stage > 3 {
		return error('unsupported CBIR version=${ver} stage=${stage}')
	}
	insns := read_u32_le(data, 8)
	consts := read_u32_le(data, 12)
	fuel := read_u32_le(data, 16)
	max_regs := data[22]
	if max_regs == 0 || max_regs > 64 || fuel == 0 || fuel > 65536 {
		return error('invalid CBIR bounds regs=${max_regs} fuel=${fuel}')
	}
	wg_x := read_u16_le(data, 24)
	wg_y := read_u16_le(data, 26)
	wg_z := read_u16_le(data, 28)
	if stage == 3 && (wg_x == 0 || wg_y == 0 || wg_z == 0) {
		return error('compute CBIR module has zero workgroup dimension')
	}
	expected := u64(32) + u64(insns) * 8 + u64(consts) * 4 + u64(32)
	if expected != u64(data.len) {
		return error('CBIR length mismatch: expected ${expected} bytes, got ${data.len}')
	}
	return CbirHeader{
		version:     ver
		stage:       stage
		insn_count:  insns
		const_count: consts
		loop_fuel:   fuel
		max_regs:    max_regs
		wg_x:        wg_x
		wg_y:        wg_y
		wg_z:        wg_z
	}
}

fn cmd_info() {
	println('Verglas freestanding H ABI v${C.verglas_abi_version()}')
	println('')
	println('Upscaling Presets (for 1920x1080 / 2560x1440 / 3840x2160):')
	names := ['NativeAA', 'UltraQuality', 'Quality', 'Balanced', 'Performance', 'UltraPerformance']
	for i, name in names {
		sf := C.verglas_quality_scale_factor(u32(i))
		e1080 := C.verglas_scaled_extent(1920, 1080, u32(i))
		e1440 := C.verglas_scaled_extent(2560, 1440, u32(i))
		e4k := C.verglas_scaled_extent(3840, 2160, u32(i))
		println('  ${name:-16} (${sf:4.2f}x): ${e1080.width}x${e1080.height} | ${e1440.width}x${e1440.height} | ${e4k.width}x${e4k.height}')
	}
	println('')
	println('Fast-RT Presets (Cascaded L1 SH probes: ${C.verglas_pt_probe_count()} total, C0=${C.verglas_pt_probe_c0_spacing():.2f}m, C1=${C.verglas_pt_probe_c1_spacing():.2f}m):')
	rt_names := ['Low', 'Medium', 'High', 'Ultra']
	for i, name in rt_names {
		p := C.verglas_pt_quality_params(u32(i + 1))
		res_str := if p.full_res != 0 { 'full-res' } else { 'half-res' }
		cb_str := if p.checkerboard != 0 { 'checkerboard' } else { 'full-trace  ' }
		println('  ${name:-8}: spp=${p.spp} bounces=${p.max_bounces} ${res_str} ${cb_str} atrous=${p.atrous_iters} hist=${p.max_hist_frames:.0f}f')
	}
}

fn cmd_build_shaders(out_dir string) int {
	script := 'scripts/build_shaders.sh'
	if !os.exists(script) {
		eprintln('error: ${script} not found')
		return 1
	}
	mut proc := os.new_process('/bin/sh')
	proc.set_args([script, out_dir])
	proc.set_redirect_stdio()
	proc.run()
	proc.wait()
	print(proc.stdout_slurp())
	err_s := proc.stderr_slurp()
	if err_s.len > 0 {
		eprint(err_s)
	}
	return proc.code
}

fn cmd_inspect_cbir(dir string) int {
	entries := os.ls(dir) or {
		eprintln('error: cannot list ${dir}: ${err}')
		return 1
	}
	mut mods := entries.filter(it.ends_with('.cbir'))
	mods.sort()
	if mods.len == 0 {
		eprintln('error: no .cbir files found in ${dir}')
		return 1
	}
	println('${'Shader':-32} ${'Stage':-8} ${'Bytes':7} ${'Insns':6} ${'Const':6} ${'Regs':5} ${'Fuel':6} ${'Workgroup'}')
	mut failed := 0
	for name in mods {
		path := os.join_path(dir, name)
		data := os.read_bytes(path) or {
			eprintln('FAIL ${name}: ${err}')
			failed++
			continue
		}
		hdr := parse_cbir_header(data) or {
			eprintln('FAIL ${name}: ${err}')
			failed++
			continue
		}
		st_name := match hdr.stage {
			1 { 'vert' }
			2 { 'frag' }
			3 { 'comp' }
			else { '?' }
		}
		wg := '${hdr.wg_x}x${hdr.wg_y}x${hdr.wg_z}'
		println('${name:-32} ${st_name:-8} ${data.len:7} ${hdr.insn_count:6} ${hdr.const_count:6} ${hdr.max_regs:5} ${hdr.loop_fuel:6} ${wg}')
	}
	if failed > 0 {
		eprintln('FAILED: ${failed} shader(s) failed header verification')
		return 1
	}
	println('OK   verified ${mods.len} Corbel IR module(s)')
	return 0
}

fn print_usage() {
	println('verglas-cli — Verglas ABI inspection and Corbel IR shader utility')
	println('')
	println('Usage:')
	println('  verglas-cli info                  Print live libverglas ABI and presets')
	println('  verglas-cli build-shaders [out]   Emit Corbel IR (.cbir) shaders (default: build/shaders)')
	println('  verglas-cli inspect-cbir [dir]    Verify and list Corbel IR headers (default: build/shaders)')
}

fn main() {
	if os.args.len < 2 {
		print_usage()
		exit(0)
	}
	match os.args[1] {
		'info' {
			cmd_info()
		}
		'build-shaders' {
			out := if os.args.len >= 3 { os.args[2] } else { 'build/shaders' }
			exit(cmd_build_shaders(out))
		}
		'inspect-cbir' {
			dir := if os.args.len >= 3 { os.args[2] } else { 'build/shaders' }
			exit(cmd_inspect_cbir(dir))
		}
		'-h', '--help', 'help' {
			print_usage()
		}
		else {
			eprintln('unknown command: ${os.args[1]}')
			print_usage()
			exit(2)
		}
	}
}

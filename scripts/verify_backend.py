#!/usr/bin/env python3
"""Comprehensive end-to-end test suite for mars-backend.jar (MarsBridge + MARS 4.5)."""
import json, os, subprocess, sys, tempfile

JAR = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "MarsApp/Resources/mars-backend.jar"
)

proc = subprocess.Popen(
    ["java", "-Dapple.awt.UIElement=true", "-jar", JAR],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True
)
req_counter = 0

def read_msg():
    line = proc.stdout.readline()
    if not line:
        raise RuntimeError(f"Backend exited early! stderr={proc.stderr.read()}")
    return json.loads(line)

def call(method, params=None):
    global req_counter
    req_counter += 1
    rid = req_counter
    proc.stdin.write(json.dumps({"id": rid, "method": method, "params": params or {}}) + "\n")
    proc.stdin.flush()
    events = []
    while True:
        m = read_msg()
        if "id" in m and m["id"] == rid:
            assert m["ok"], f"{method} failed: {m}"
            return m["result"], events
        events.append(m)

def write_asm(code):
    tf = tempfile.NamedTemporaryFile("w", suffix=".asm", delete=False)
    tf.write(code)
    tf.close()
    return tf.name

try:
    ready = read_msg()
    assert ready.get("event") == "ready", f"Unexpected ready: {ready}"
    print("[PASS] Backend ready, MARS version:", ready["version"])

    # 1. Init metadata
    init_res, _ = call("init")
    assert len(init_res["basicInstructions"]) > 100
    assert len(init_res["extendedInstructions"]) > 300
    assert len(init_res["directives"]) >= 18
    assert len(init_res["memoryConfigurations"]) == 3
    assert len(init_res["dumpFormats"]) >= 5
    assert len(init_res["classicTools"]) >= 10
    print("[PASS] Init metadata complete")

    # 2. Syntax error diagnostic with exact line number
    bad_path = write_asm(".text\nmain:\n    invalid_opcode $t0, $t1\n")
    bad_res, _ = call("assemble", {"filePath": bad_path})
    assert bad_res["success"] is False
    assert any(e["line"] == 3 for e in bad_res["errors"]), f"Expected line 3 error: {bad_res}"
    os.unlink(bad_path)
    print("[PASS] Assembler error reporting with exact line numbers")

    # 3. Breakpoints, Step, Backstep, Register Edit, Memory Edit, Cache/Stats Telemetry
    prog_path = write_asm("""
.data
arr: .word 10, 20, 30
.text
.globl main
main:
    la   $s0, arr
    lw   $t0, 0($s0)
    lw   $t1, 4($s0)
    add  $t2, $t0, $t1
    sw   $t2, 8($s0)
    li   $v0, 10
    syscall
""")
    call("configure_tools", {"cacheEnabled": True, "cacheNumBlocks": 8, "cacheBlockSizeWords": 4, "memVisEnabled": True})
    asm_res, _ = call("assemble", {"filePath": prog_path})
    assert asm_res["success"] is True
    bp_addr = asm_res["textSegment"][4]["address"]

    # Run until breakpoint
    call("run", {"breakpoints": [bp_addr], "speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            assert ev["reason"] == "BREAKPOINT", f"Expected BREAKPOINT, got {ev['reason']}"
            assert ev["state"]["pc"] == bp_addr
            break
    print("[PASS] Breakpoint stop at", hex(bp_addr))

    # Step forward & backstep
    s1, _ = call("step", {"count": 1})
    pc_after_step = s1["state"]["pc"]
    assert pc_after_step == bp_addr + 4
    bs, _ = call("backstep")
    assert bs["performed"] is True
    assert bs["state"]["pc"] == bp_addr
    print("[PASS] Step & Backstep")

    # Finish run & verify memory write + cache + instruction stats
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            assert ev["reason"] == "NORMAL_TERMINATION"
            tel = ev["state"]["telemetry"]
            assert tel["totalInstructions"] >= 7
            assert tel["cacheAccesses"] >= 3
            break

    mem, _ = call("get_memory", {"startAddress": 0x10010000, "wordCount": 4})
    assert mem["words"][2]["value"] == 30, f"Expected arr[2]==30, got {mem['words'][2]}"
    print("[PASS] Data memory write + Cache & Instruction Stats telemetry")

    # 4. Dump Memory
    dump_out = tempfile.NamedTemporaryFile(suffix=".hex", delete=False).name
    dump_info, _ = call("get_dump_info")
    text_seg = [s for s in dump_info["segments"] if s["name"] == ".text"][0]
    call("dump_memory", {
        "firstAddress": text_seg["baseAddress"],
        "lastAddress": text_seg["highAddress"],
        "formatDescriptor": "HexText",
        "outputPath": dump_out
    })
    assert os.path.getsize(dump_out) > 0
    os.unlink(dump_out)
    os.unlink(prog_path)
    print("[PASS] Dump Memory (.text -> HexText)")

    # 5. Interactive Input Syscall (syscall 5) + Dialog Syscall (syscall 51 + 56)
    io_path = write_asm("""
.data
p: .asciiz "Enter N:"
m: .asciiz "Doubled: "
.text
main:
    li $v0, 5
    syscall
    add $t0, $v0, $v0
    li $v0, 1
    move $a0, $t0
    syscall
    li $v0, 51
    la $a0, p
    syscall
    add $a1, $a0, $a0
    li $v0, 56
    la $a0, m
    syscall
    li $v0, 10
    syscall
""")
    asm_io, _ = call("assemble", {"filePath": io_path})
    assert asm_io["success"] is True
    call("run", {"speed": 40.0})
    io_out = ""
    dialog_seen = []
    while True:
        ev = read_msg()
        kind = ev.get("event")
        if kind == "run_io":
            io_out += ev["text"]
        elif kind == "input_request":
            proc.stdin.write(json.dumps({
                "id": 9991, "method": "input_response",
                "params": {"requestId": ev["requestId"], "value": "21", "cancelled": False}
            }) + "\n")
            proc.stdin.flush()
        elif kind == "dialog_request":
            dialog_seen.append((ev["kind"], ev["message"]))
            val = "15" if ev["kind"] == "input" else None
            proc.stdin.write(json.dumps({
                "id": 9992 + len(dialog_seen), "method": "input_response",
                "params": {"requestId": ev["requestId"], "value": val, "cancelled": False, "buttonIndex": 0}
            }) + "\n")
            proc.stdin.flush()
        elif kind == "run_finished":
            assert ev["reason"] == "NORMAL_TERMINATION", f"Unexpected: {ev}"
            break
    assert io_out.strip() == "42", f"Expected '42', got {io_out!r}"
    assert ("message", "Doubled: 30") in dialog_seen, f"Missing dialog: {dialog_seen}"
    os.unlink(io_path)
    print("[PASS] Interactive stdin syscall 5 + native dialogs syscalls 51 & 56")

    # 6. Bitmap Display + Digital Lab Sim + Keyboard/Display MMIO
    hw_path = write_asm("""
.text
main:
    li $t0, 0x10008000
    li $t1, 0x00FF4422
    sw $t1, 0($t0)
    li $t2, 0xFFFF0010
    li $t3, 0x3F
    sb $t3, 0($t2)
    li $t4, 0xFFFF000C
    li $t5, 65
    sw $t5, 0($t4)
    li $v0, 10
    syscall
""")
    call("configure_tools", {"bitmapEnabled": True, "bitmapBase": 0x10008000, "bitmapWords": 16, "digitalLabEnabled": True, "mmioDisplayEnabled": True})
    asm_hw, _ = call("assemble", {"filePath": hw_path})
    assert asm_hw["success"] is True
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            break
    snap, _ = call("get_tool_snapshot", {"includeBitmap": True, "bitmapBase": 0x10008000, "bitmapWords": 16})
    assert snap["bitmapPixels"][0] == 0x00FF4422
    assert snap["sevenSegRight"] == 0x3F
    assert snap["mmioDisplayText"] == "A"
    os.unlink(hw_path)
    print("[PASS] Bitmap Display + Digital Lab Sim + Keyboard/Display MMIO")

    # 7. Help HTML loading
    help_res, _ = call("get_help_html", {"filename": "SyscallHelp.html"})
    assert "Syscall" in help_res["content"] or "syscall" in help_res["content"]
    print("[PASS] Official MARS Help HTML resources")

    # 8. MMIO read via get_memory + polled keyboard ready-bit clearing
    call("mmio_key_press", {"charCode": 65})
    mmio_mem, _ = call("get_memory", {"startAddress": 0xFFFF0000 - 0x100000000, "wordCount": 4})
    assert (mmio_mem["words"][0]["value"] & 1) == 1, f"Expected rxCtrl ready bit set, got {mmio_mem['words'][0]}"
    assert mmio_mem["words"][1]["value"] == 65, f"Expected rxData==65, got {mmio_mem['words'][1]}"

    poll_path = write_asm("""
.text
main:
    li $t0, 0xFFFF0000
    lw $t1, 0($t0)
    lw $t2, 4($t0)
    lw $t3, 0($t0)
    li $v0, 10
    syscall
""")
    asm_poll, _ = call("assemble", {"filePath": poll_path})
    assert asm_poll["success"] is True
    call("mmio_key_press", {"charCode": 66})
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            gprs = {r["name"]: r["value"] for r in ev["state"]["gpr"]}
            assert (gprs["$t1"] & 1) == 1, f"Expected ready before read, got {gprs['$t1']}"
            assert gprs["$t2"] == 66, f"Expected 'B' (66), got {gprs['$t2']}"
            assert (gprs["$t3"] & 1) == 0, f"Expected ready cleared after rxData read, got {gprs['$t3']}"
            break
    os.unlink(poll_path)
    print("[PASS] MMIO get_memory read + keyboard ready-bit auto-clear")

    # 9. Single-apply Program Arguments (not doubled across assemble/step/reset)
    args_path = write_asm("""
.text
main:
    nop
    nop
    li $v0, 10
    syscall
""")
    call("update_settings", {"programArguments": True})
    asm_args, _ = call("assemble", {"filePath": args_path, "programArgs": "alpha beta"})
    assert asm_args["success"] is True
    gprs0 = {r["name"]: r["value"] for r in asm_args["state"]["gpr"]}
    assert gprs0["$a0"] == 0, f"Expected $a0==0 before execution starts, got {gprs0['$a0']}"
    step1, _ = call("step", {"count": 1, "programArgs": "alpha beta"})
    gprs1 = {r["name"]: r["value"] for r in step1["state"]["gpr"]}
    assert gprs1["$a0"] == 2, f"Expected $a0==2 on first step, got {gprs1['$a0']}"
    sp_after_1 = gprs1["$sp"]
    step2, _ = call("step", {"count": 1, "programArgs": "alpha beta"})
    gprs2 = {r["name"]: r["value"] for r in step2["state"]["gpr"]}
    assert gprs2["$sp"] == sp_after_1, f"$sp changed on second step ({hex(sp_after_1)} -> {hex(gprs2['$sp'])})!"
    rst, _ = call("reset", {"programArgs": "alpha beta"})
    gprs_rst = {r["name"]: r["value"] for r in rst["state"]["gpr"]}
    assert gprs_rst["$a0"] == 0, f"Expected $a0==0 after reset before next run, got {gprs_rst['$a0']}"
    call("update_settings", {"programArguments": False})
    os.unlink(args_path)
    print("[PASS] Program Arguments single-apply semantics")

    # 10. Live Hex/Dec Basic column refresh + get_text_segment RPC
    fmt_path = write_asm("""
.text
main:
    addi $t0, $zero, 42
    li $v0, 10
    syscall
""")
    call("update_settings", {"displayValuesInHex": False})
    asm_fmt, _ = call("assemble", {"filePath": fmt_path})
    assert asm_fmt["success"] is True
    assert "42" in asm_fmt["textSegment"][0]["basic"], f"Expected decimal 42: {asm_fmt['textSegment'][0]}"
    upd_hex, _ = call("update_settings", {"displayValuesInHex": True})
    assert "0x0000002a" in upd_hex["textSegment"][0]["basic"].lower(), f"Expected hex 0x0000002a: {upd_hex['textSegment'][0]}"
    ts_rpc, _ = call("get_text_segment")
    assert ts_rpc["textSegment"][0]["basic"] == upd_hex["textSegment"][0]["basic"]
    os.unlink(fmt_path)
    print("[PASS] Live Hex/Dec Basic column refresh + get_text_segment RPC")

    call("shutdown")
    proc.wait(timeout=5)
    print("\nALL 10 MARS BACKEND TEST SUITES PASSED!")
except Exception:
    proc.terminate()
    raise

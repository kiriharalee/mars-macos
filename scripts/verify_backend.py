#!/usr/bin/env python3
"""Comprehensive end-to-end test suite for mars-backend.jar (MarsBridge + MARS 4.5)."""
import argparse, json, os, shutil, subprocess, sys, tempfile, time

DEFAULT_JAR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "MarsApp/Resources/mars-backend.jar"
)

parser = argparse.ArgumentParser(description="End-to-end test suite for mars-backend.jar")
parser.add_argument("jar", nargs="?", default=DEFAULT_JAR, help="Path to mars-backend.jar")
parser.add_argument(
    "--java",
    dest="java_bin",
    default=os.environ.get("MARS_JAVA_BIN") or "java",
    help="Path to java executable (defaults to $MARS_JAVA_BIN or 'java')"
)
args = parser.parse_args()
JAR = args.jar
JAVA_BIN = args.java_bin

env = os.environ.copy()
if os.path.isabs(JAVA_BIN):
    maybe_runtime_root = os.path.dirname(os.path.dirname(os.path.abspath(JAVA_BIN)))
    if os.path.isdir(os.path.join(maybe_runtime_root, "lib")):
        env["JAVA_HOME"] = maybe_runtime_root

print(f"Testing MARS backend with java={JAVA_BIN} jar={JAR}")

proc = subprocess.Popen(
    [JAVA_BIN, "-Dfile.encoding=UTF-8", "-Dapple.awt.UIElement=true", "-jar", JAR],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env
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

    # 2. Syntax error diagnostic with exact line number + failed assemble state
    bad_path = write_asm(".text\nmain:\n    invalid_opcode $t0, $t1\n")
    bad_res, _ = call("assemble", {"filePath": bad_path})
    assert bad_res["success"] is False
    assert bad_res["state"]["assembled"] is False, f"Expected state.assembled==False: {bad_res['state']}"
    assert any(e["line"] == 3 for e in bad_res["errors"]), f"Expected line 3 error: {bad_res}"
    os.unlink(bad_path)
    print("[PASS] Assembler error reporting with exact line numbers & state.assembled==False")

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

    # 11. Pause, Resume, and Stop during infinite 1-instruction loop without NPE + runId + 1-inst counting
    loop_path = write_asm("""
.text
main:
    addi $t0, $t0, 1
loop:
    j loop
""")
    asm_loop, _ = call("assemble", {"filePath": loop_path})
    assert asm_loop["success"] is True
    run_res1, _ = call("run", {"speed": 40.0})
    assert run_res1["started"] is True
    assert "runId" in run_res1
    time.sleep(0.05)
    _, pause_events = call("pause")
    finished_ev = next((e for e in pause_events if e.get("event") == "run_finished"), None)
    while finished_ev is None:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            finished_ev = ev
    assert finished_ev["reason"] == "PAUSED", f"Expected PAUSED, got {finished_ev}"
    assert finished_ev["done"] is False
    assert finished_ev["errorMessage"] is None, f"Unexpected NPE/error on pause: {finished_ev}"
    assert finished_ev["state"]["running"] is False
    assert finished_ev["runId"] == run_res1["runId"]
    inst_after_pause = finished_ev["state"]["telemetry"]["totalInstructions"]
    assert inst_after_pause > 10, f"Expected 1-instruction loop to count >10 executions, got {inst_after_pause}"

    # Resume after Pause, then Stop cleanly without NPE
    run_res2, _ = call("run", {"speed": 40.0})
    assert run_res2["started"] is True
    assert run_res2["runId"] > run_res1["runId"]
    time.sleep(0.05)
    _, stop_events = call("stop")
    finished_ev2 = next((e for e in stop_events if e.get("event") == "run_finished"), None)
    while finished_ev2 is None:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            finished_ev2 = ev
    assert finished_ev2["reason"] == "STOPPED", f"Expected STOPPED, got {finished_ev2}"
    assert finished_ev2["done"] is False
    assert finished_ev2["errorMessage"] is None, f"Unexpected NPE/error on stop: {finished_ev2}"
    assert finished_ev2["state"]["telemetry"]["totalInstructions"] > inst_after_pause
    os.unlink(loop_path)
    print("[PASS] Pause, Resume & Stop during infinite loop (no NPE, 1-inst loop counting, runId)")

    # 12. Stepping onto blocking read_int syscall (5) without deadlock + Stop during blocking step
    step_io_path = write_asm("""
.text
main:
    li $v0, 5
    syscall
    addi $t0, $v0, 1
    li $v0, 5
    syscall
    li $v0, 10
    syscall
""")
    asm_sio, _ = call("assemble", {"filePath": step_io_path})
    assert asm_sio["success"] is True
    call("step", {"count": 1})  # li $v0, 5

    # Send step for blocking syscall 5 asynchronously without blocking for its reply first
    req_counter += 1
    step_rid = req_counter
    proc.stdin.write(json.dumps({"id": step_rid, "method": "step", "params": {"count": 1}}) + "\n")
    proc.stdin.flush()

    # Wait for input_request, then reply via input_response
    step_resp = None
    while step_resp is None:
        msg = read_msg()
        if msg.get("event") == "input_request":
            req_counter += 1
            proc.stdin.write(json.dumps({
                "id": req_counter,
                "method": "input_response",
                "params": {"requestId": msg["requestId"], "value": "99", "cancelled": False}
            }) + "\n")
            proc.stdin.flush()
        elif msg.get("id") == step_rid:
            assert msg["ok"], f"Blocking step failed: {msg}"
            step_resp = msg["result"]
    gprs_sio = {r["name"]: r["value"] for r in step_resp["state"]["gpr"]}
    assert gprs_sio["$v0"] == 99, f"Expected $v0==99 after stepped read_int, got {gprs_sio['$v0']}"
    assert step_resp["reason"] == "MAX_STEPS"

    # Step to the second syscall 5, then Stop cleanly (BridgeIO.StoppedException, no exception)
    call("step", {"count": 1})  # addi $t0, $v0, 1
    call("step", {"count": 1})  # li $v0, 5
    req_counter += 1
    step_rid2 = req_counter
    proc.stdin.write(json.dumps({"id": step_rid2, "method": "step", "params": {"count": 1}}) + "\n")
    proc.stdin.flush()

    step_resp2 = None
    while step_resp2 is None:
        msg = read_msg()
        if msg.get("event") == "input_request":
            req_counter += 1
            proc.stdin.write(json.dumps({"id": req_counter, "method": "stop", "params": {}}) + "\n")
            proc.stdin.flush()
        elif msg.get("id") == step_rid2:
            assert msg["ok"], f"Stopped step failed: {msg}"
            step_resp2 = msg["result"]
    assert step_resp2["reason"] == "STOPPED", f"Expected STOPPED on stopped step, got {step_resp2}"
    assert step_resp2["done"] is False
    assert step_resp2["errorMessage"] is None
    gprs_sio2 = {r["name"]: r["value"] for r in step_resp2["state"]["gpr"]}
    assert gprs_sio2["$v0"] == 5, f"Expected $v0 unchanged (5), got {gprs_sio2['$v0']}"
    os.unlink(step_io_path)
    print("[PASS] Async step onto blocking read_int (no deadlock) + clean Stop without MIPS exception")

    # 13. Relative File I/O syscalls (13/14/15/16) in assembled file's directory + failed open FD cleanup
    file_dir = tempfile.mkdtemp(prefix="mars_relio_")
    try:
        rel_asm = os.path.join(file_dir, "relio.asm")
        with open(rel_asm, "w") as f:
            f.write("""
.data
missing: .asciiz "does_not_exist_12345.txt"
fname:   .asciiz "rel_out.txt"
msg:     .asciiz "HelloRelativeIO"
buf:     .space 32
.text
main:
    # 1. Open missing file twice to confirm no FD leak / no ghost 'already open'
    li $v0, 13
    la $a0, missing
    li $a1, 0
    li $a2, 0
    syscall
    move $s0, $v0

    li $v0, 13
    la $a0, missing
    li $a1, 0
    li $a2, 0
    syscall
    move $s1, $v0

    # 2. Open relative file for write
    li $v0, 13
    la $a0, fname
    li $a1, 1
    li $a2, 0
    syscall
    move $s2, $v0

    # 3. Write 15 bytes
    li $v0, 15
    move $a0, $s2
    la $a1, msg
    li $a2, 15
    syscall

    # 4. Close write fd
    li $v0, 16
    move $a0, $s2
    syscall

    # 5. Re-open relative file for read
    li $v0, 13
    la $a0, fname
    li $a1, 0
    li $a2, 0
    syscall
    move $s3, $v0

    # 6. Read 15 bytes into buf
    li $v0, 14
    move $a0, $s3
    la $a1, buf
    li $a2, 15
    syscall
    move $s4, $v0

    # 7. Close read fd
    li $v0, 16
    move $a0, $s3
    syscall

    # 8. Print buf via syscall 4
    li $v0, 4
    la $a0, buf
    syscall

    li $v0, 10
    syscall
""")
        asm_rel, _ = call("assemble", {"filePath": rel_asm})
        assert asm_rel["success"] is True
        call("run", {"speed": 40.0})
        rel_io_out = ""
        while True:
            ev = read_msg()
            if ev.get("event") == "run_io":
                rel_io_out += ev["text"]
            elif ev.get("event") == "run_finished":
                assert ev["reason"] == "NORMAL_TERMINATION", f"Unexpected: {ev}"
                gprs_rel = {r["name"]: r["value"] for r in ev["state"]["gpr"]}
                assert gprs_rel["$s0"] == -1
                assert gprs_rel["$s1"] == -1
                assert gprs_rel["$s2"] >= 3
                assert gprs_rel["$s3"] >= 3
                assert gprs_rel["$s4"] == 15
                break
        assert rel_io_out == "HelloRelativeIO", f"Expected 'HelloRelativeIO', got {rel_io_out!r}"
        assert os.path.isfile(os.path.join(file_dir, "rel_out.txt"))
        with open(os.path.join(file_dir, "rel_out.txt"), "r") as rf:
            assert rf.read() == "HelloRelativeIO"
    finally:
        shutil.rmtree(file_dir, ignore_errors=True)
    print("[PASS] Relative File I/O syscalls (13-16) in assembled file dir + failed open cleanup")

    # 14. configure_tools / disconnect preserving Cache & MemVis stats + scoped reset_tools + clear_mmio_display
    tool_path = write_asm("""
.data
vals: .word 1, 2, 3, 4
.text
main:
    la $s0, vals
    lw $t0, 0($s0)
    lw $t1, 4($s0)
    li $t4, 0xFFFF000C
    li $t5, 90
    sw $t5, 0($t4)
    li $v0, 10
    syscall
""")
    call("configure_tools", {
        "cacheEnabled": True,
        "cachePlacement": 0,
        "cacheReplacement": 0,
        "cacheSetSize": 1,
        "cacheNumBlocks": 8,
        "cacheBlockSizeWords": 4,
        "memVisEnabled": True,
        "memVisBase": 0x10010000,
        "memVisWords": 64,
        "mmioDisplayEnabled": True,
    })
    asm_t, _ = call("assemble", {"filePath": tool_path})
    assert asm_t["success"] is True
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            tel_compact = ev["state"]["telemetry"]
            assert "mmioDisplayText" not in tel_compact, "mmioDisplayText should be omitted from compact stats"
            assert "mmioRxCtrl" in tel_compact and "mmioTxCtrl" in tel_compact
            break

    snap1, _ = call("get_tool_snapshot", {"includeMemVis": True})
    assert snap1["cacheAccesses"] >= 2
    assert snap1["totalInstructions"] >= 7
    assert snap1["mmioDisplayText"] == "Z"
    assert sum(snap1["memVisCounts"]) >= 2

    # Disconnecting cache / re-sending identical cache & memVis params must NOT wipe stats
    call("configure_tools", {
        "cacheEnabled": False,
        "cacheNumBlocks": 8,
        "cacheBlockSizeWords": 4,
        "memVisEnabled": False,
        "memVisBase": 0x10010000,
        "memVisWords": 64,
    })
    snap2, _ = call("get_tool_snapshot", {"includeMemVis": True})
    assert snap2["cacheAccesses"] == snap1["cacheAccesses"], f"Cache stats wiped on disconnect: {snap2}"
    assert sum(snap2["memVisCounts"]) == sum(snap1["memVisCounts"]), f"MemVis stats wiped on disconnect: {snap2}"

    # Scoped reset_tools("cache") resets cache only while preserving stats & mmio
    call("reset_tools", {"scope": "cache"})
    snap3, _ = call("get_tool_snapshot", {"includeMemVis": True})
    assert snap3["cacheAccesses"] == 0
    assert snap3["totalInstructions"] == snap1["totalInstructions"], "Scoped cache reset wiped instruction stats!"
    assert snap3["mmioDisplayText"] == "Z", "Scoped cache reset wiped MMIO display!"
    assert sum(snap3["memVisCounts"]) == sum(snap1["memVisCounts"]), "Scoped cache reset wiped MemVis!"

    # clear_mmio_display clears backend MMIO buffer without wiping stats
    call("clear_mmio_display")
    snap4, _ = call("get_tool_snapshot")
    assert snap4["mmioDisplayText"] == "", f"Expected cleared MMIO display, got {snap4['mmioDisplayText']!r}"
    assert snap4["totalInstructions"] == snap1["totalInstructions"]
    os.unlink(tool_path)
    print("[PASS] configure_tools stat preservation, scoped reset_tools, mmioRxCtrl/TxCtrl & clear_mmio_display")

    # 15. SyscallPrintString batching + Syscall 60 (clear_run_io) + CLIFF_TERMINATION + exitCode (syscall 17)
    batch_path = write_asm("""
.data
hello: .asciiz "BatchedHelloWorld!"
.text
main:
    li $v0, 4
    la $a0, hello
    syscall
    li $v0, 60
    syscall
    li $v0, 17
    li $a0, 7
    syscall
""")
    asm_b, _ = call("assemble", {"filePath": batch_path})
    assert asm_b["success"] is True
    call("run", {"speed": 40.0})
    run_io_chunks = []
    saw_clear_run_io = False
    while True:
        ev = read_msg()
        if ev.get("event") == "run_io":
            run_io_chunks.append(ev["text"])
        elif ev.get("event") == "clear_run_io":
            saw_clear_run_io = True
        elif ev.get("event") == "run_finished":
            assert ev["reason"] == "NORMAL_TERMINATION"
            assert ev["exitCode"] == 7, f"Expected exitCode 7, got {ev}"
            break
    assert run_io_chunks == ["BatchedHelloWorld!"], f"Expected single batched run_io event, got {run_io_chunks}"
    assert saw_clear_run_io is True, "Expected clear_run_io event from syscall 60"
    os.unlink(batch_path)

    cliff_path = write_asm("""
.text
main:
    addi $t0, $zero, 123
""")
    asm_c, _ = call("assemble", {"filePath": cliff_path})
    assert asm_c["success"] is True
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            assert ev["reason"] == "CLIFF_TERMINATION", f"Expected CLIFF_TERMINATION, got {ev}"
            assert ev["exitCode"] == 0
            break
    os.unlink(cliff_path)

    # Confirm failed assemble after a valid assemble clears state.assembled to False
    bad_after_path = write_asm(".text\n    bogus_op $t0\n")
    bad_after, _ = call("assemble", {"filePath": bad_after_path})
    assert bad_after["success"] is False
    assert bad_after["state"]["assembled"] is False
    os.unlink(bad_after_path)
    print("[PASS] SyscallPrintString batching, syscall 60 clear_run_io, exitCode & CLIFF_TERMINATION")

    # 16. Infinite print loop Stop responsiveness & run_io coalescing, idle stop/pause state reconciliation,
    #     SyscallSleep step Stop, Pause->Stop while awaiting stdin, and MMIO display flood Stop
    flood_path = write_asm("""
.data
msg1: .asciiz "Number: "
.text
main:
    addi $t0, $zero, 10
fact1:
    li $v0, 4
    la $a0, msg1
    syscall
    li $v0, 1
    move $a0, $t0
    syscall
    li $t1, 1
    sub $t0, $t0, $t1
    j fact1
""")
    asm_flood, _ = call("assemble", {"filePath": flood_path})
    assert asm_flood["success"] is True
    call("run", {"speed": 40.0})
    time.sleep(0.55)
    t_stop = time.time()
    stop_res, stop_evs = call("stop")
    assert stop_res["stopped"] is True
    assert stop_res["wasRunning"] is True
    fin_flood = next((e for e in stop_evs if e.get("event") == "run_finished"), None)
    run_io_ev_count = sum(1 for e in stop_evs if e.get("event") == "run_io")
    progress_ev_count = sum(1 for e in stop_evs if e.get("event") == "run_progress")
    while fin_flood is None:
        ev = read_msg()
        if ev.get("event") == "run_io":
            run_io_ev_count += 1
        elif ev.get("event") == "run_progress":
            progress_ev_count += 1
        elif ev.get("event") == "run_finished":
            fin_flood = ev
    stop_dt = time.time() - t_stop
    assert stop_dt < 1.5, f"Stop during infinite print loop took too long: {stop_dt:.3f}s"
    assert fin_flood["reason"] == "STOPPED", f"Expected STOPPED, got {fin_flood}"
    assert fin_flood["done"] is False
    assert fin_flood["errorMessage"] is None
    assert fin_flood["state"]["running"] is False
    assert fin_flood["state"]["telemetry"]["totalInstructions"] > 1000
    assert run_io_ev_count < 1000, f"Expected coalesced run_io events (<1000), got {run_io_ev_count}"
    assert progress_ev_count >= 1, f"Expected at least 1 run_progress tick during 0.55s max-speed run"
    os.unlink(flood_path)

    # Idle stop & pause return wasRunning=False + reconciled state
    idle_stop, _ = call("stop")
    assert idle_stop["wasRunning"] is False and idle_stop["state"]["running"] is False
    idle_pause, _ = call("pause")
    assert idle_pause["wasRunning"] is False and idle_pause["state"]["running"] is False

    # Step onto blocking SyscallSleep (30s) then Stop immediately
    sleep_path = write_asm("""
.text
main:
    li $v0, 32
    li $a0, 30000
    syscall
    li $v0, 10
    syscall
""")
    asm_slp, _ = call("assemble", {"filePath": sleep_path})
    assert asm_slp["success"] is True
    call("step", {"count": 1})  # li $v0, 32
    call("step", {"count": 1})  # li $a0, 30000
    req_counter += 1
    slp_rid = req_counter
    proc.stdin.write(json.dumps({"id": slp_rid, "method": "step", "params": {"count": 1}}) + "\n")
    proc.stdin.flush()
    time.sleep(0.08)
    t_slp_stop = time.time()
    req_counter += 1
    proc.stdin.write(json.dumps({"id": req_counter, "method": "stop", "params": {}}) + "\n")
    proc.stdin.flush()
    slp_resp = None
    while slp_resp is None:
        m = read_msg()
        if m.get("id") == slp_rid:
            assert m["ok"], f"Sleep step failed: {m}"
            slp_resp = m["result"]
    assert time.time() - t_slp_stop < 1.5, "Stop during stepped SyscallSleep timed out!"
    assert slp_resp["reason"] == "STOPPED"
    assert slp_resp["done"] is False
    os.unlink(sleep_path)

    # Pause followed by Stop while blocked on SyscallReadInt (5)
    pstop_path = write_asm("""
.text
main:
    li $v0, 5
    syscall
    li $v0, 10
    syscall
""")
    asm_ps, _ = call("assemble", {"filePath": pstop_path})
    assert asm_ps["success"] is True
    call("run", {"speed": 40.0})
    while True:
        ev = read_msg()
        if ev.get("event") == "input_request":
            break
    # Pause first (must not crash or corrupt input wait), then Stop (must abort cleanly)
    call("pause")
    time.sleep(0.03)
    _, ps_evs = call("stop")
    fin_ps = next((e for e in ps_evs if e.get("event") == "run_finished"), None)
    while fin_ps is None:
        ev = read_msg()
        if ev.get("event") == "run_finished":
            fin_ps = ev
    assert fin_ps["reason"] == "STOPPED", f"Expected STOPPED after Pause->Stop on stdin, got {fin_ps}"
    assert fin_ps["errorMessage"] is None
    os.unlink(pstop_path)

    # MMIO Display flood Stop responsiveness
    mmio_flood_path = write_asm("""
.text
main:
    li $t0, 0xFFFF000C
    li $t1, 65
loop:
    sw $t1, 0($t0)
    j loop
""")
    call("configure_tools", {"mmioDisplayEnabled": True})
    asm_mf, _ = call("assemble", {"filePath": mmio_flood_path})
    assert asm_mf["success"] is True
    call("run", {"speed": 40.0})
    time.sleep(0.2)
    t_mf = time.time()
    _, mf_evs = call("stop")
    fin_mf = next((e for e in mf_evs if e.get("event") == "run_finished"), None)
    mmio_ev_count = sum(1 for e in mf_evs if e.get("event") == "mmio_display")
    while fin_mf is None:
        ev = read_msg()
        if ev.get("event") == "mmio_display":
            mmio_ev_count += 1
        elif ev.get("event") == "run_finished":
            fin_mf = ev
    assert time.time() - t_mf < 1.5
    assert fin_mf["reason"] == "STOPPED"
    assert mmio_ev_count < 500, f"Expected coalesced mmio_display events (<500), got {mmio_ev_count}"
    call("configure_tools", {"mmioDisplayEnabled": False})
    os.unlink(mmio_flood_path)
    print("[PASS] Infinite print loop Stop, run_progress, idle reconciliation, SyscallSleep step Stop, Pause->Stop stdin & MMIO flood Stop")

    call("shutdown")
    proc.wait(timeout=5)
    stderr_out = proc.stderr.read().strip()
    assert stderr_out == "", f"Unexpected stderr output from Java backend:\n{stderr_out}"
    print("[PASS] Zero stderr warnings/errors from JVM")
    print("\nALL 16 MARS BACKEND TEST SUITES PASSED!")
except Exception:
    proc.terminate()
    raise

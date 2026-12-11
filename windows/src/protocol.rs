use super::*;
impl Workspace {
    pub(super) fn memory(&self) {
        if self.s.assembled {
            self.engine.call(
                "get_memory",
                json!({"startAddress":self.s.base,"wordCount":128}),
            )
        }
    }
    pub(super) fn set(&mut self, key: &str, value: Value) {
        self.s.settings[key] = value.clone();
        self.engine.call("update_settings", json!({(key):value}));
    }
    pub(super) fn assemble(&mut self, after: usize) {
        if !self.s.ready || self.s.running || self.s.busy {
            return;
        }
        let i = self.s.tab;
        let path = if let Some(p) = self.s.docs[i].path.clone() {
            if self.s.settings["assembleAll"] == true {
                for j in 0..self.s.docs.len() {
                    if i != j
                        && self.s.docs[j].dirty()
                        && self.s.docs[j]
                            .path
                            .as_ref()
                            .is_some_and(|q| q.parent() == p.parent())
                        && !self.save(j, false)
                    {
                        return;
                    }
                }
            }
            if self.s.docs[i].dirty() && !self.save(i, false) {
                return;
            }
            p
        } else {
            let p = self
                .scratch
                .join(format!("MARS_Scratch_{}", self.s.docs[i].edit.0 as usize))
                .join(&self.s.docs[i].name);
            if let Err(e) = fs::create_dir_all(p.parent().unwrap())
                .and_then(|_| fs::write(&p, self.ed().value()))
            {
                self.error(&e.to_string());
                return;
            }
            p
        };
        self.invalidate();
        self.s.source_path = path.clone();
        self.s.after = after;
        self.s.busy = true;
        self.ed().send(SCI_SETREADONLY, 1, 0);
        self.s.status = "Assembling".into();
        self.s.console = true;
        self.s.io = false;
        for ed in self.logs {
            ed.load("");
            ed.send(SCI_SETREADONLY, 1, 0);
        }
        self.engine.call(
            "assemble",
            json!({"filePath":path,"programArgs":self.s.args}),
        );
    }
    pub(super) fn breaks(&self) -> BTreeSet<i32> {
        let mut result = self.s.addr_bp.clone();
        let mut line = self.ed().send(SCI_MARKERNEXT, 0, 1);
        while line != usize::MAX {
            if let Some(row) = self
                .s
                .instructions
                .iter()
                .find(|v| num(&v["sourceLine"]) == line as i32 + 1 && self.own(v))
            {
                result.insert(num(&row["address"]));
            }
            line = self.ed().send(SCI_MARKERNEXT, line + 1, 1);
        }
        result
    }
    pub(super) fn own(&self, v: &Value) -> bool {
        strv(&v["sourceFile"]).is_empty() || Path::new(strv(&v["sourceFile"])) == self.s.source_path
    }
    pub(super) fn execute(&mut self, id: usize) {
        if self.s.busy || self.s.running {
            return;
        }
        if !self.s.assembled {
            self.assemble(id);
            return;
        }
        if self.s.done && matches!(id, RUN | STEP) {
            self.s.after = id;
            self.execute(RESET);
            return;
        }
        if self.s.page != Page::Hardware {
            self.s.page = Page::Execute;
        }
        let method = match id {
            STEP => "step",
            BACK => "backstep",
            RESET => "reset",
            _ => "run",
        };
        if matches!(id, STEP | RUN) {
            self.s.running = true;
            self.s.status = if id == STEP { "Stepping" } else { "Running" }.into();
            self.s.io = true;
            self.s.console = true;
            self.ed().send(SCI_SETREADONLY, 1, 0);
        } else {
            self.s.busy = true;
        }
        let bp = if self.s.muted {
            BTreeSet::new()
        } else {
            self.breaks()
        };
        self.engine.call(method,json!({"count":1,"speed":SPEEDS[self.s.speed],"breakpoints":bp,"programArgs":self.s.args}));
    }
    pub(super) fn jump(&mut self, addr: i32) {
        if let Some(i) = self
            .s
            .instructions
            .iter()
            .position(|r| num(&r["address"]) == addr)
        {
            self.s.top = i.saturating_sub(2);
        } else {
            self.s.base = addr & !3;
            self.memory();
        }
    }
    fn sync_regs(&mut self, v: &Value) {
        self.s.regs = v.clone();
        let pc = num(&v["pc"]);
        if let Some(idx) = self
            .s
            .instructions
            .iter()
            .position(|r| num(&r["address"]) == pc)
        {
            self.s.pc = idx;
            if idx < self.s.top || idx >= self.s.top + self.s.rows {
                self.s.top = idx.saturating_sub(2);
            }
            let line = num(&self.s.instructions[idx]["sourceLine"]);
            self.ed().send(SCI_MARKERDELETEALL, 1, 0);
            if line > 0 && self.own(&self.s.instructions[idx]) {
                self.ed().send(SCI_MARKERADD, line as usize - 1, 1);
            }
        }
        if v["lastWrittenDataAddress"].is_number()
            && self.s.settings["dataSegmentHighlighting"] != false
        {
            let addr = num(&v["lastWrittenDataAddress"]);
            if addr.wrapping_sub(self.s.base) as u32 >= 512 {
                self.s.base = addr & !31;
            }
        }
        self.memory();
    }
    fn input_request(&mut self, v: &Value) {
        let msg = strv(&v["message"]);
        let kind = strv(&v["kind"]);
        if v["event"] == "dialog_request" && kind != "input" {
            let confirm = kind == "confirm";
            let result = alert(
                self.host,
                msg,
                if confirm {
                    MB_YESNOCANCEL | MB_ICONQUESTION
                } else {
                    MB_OK | MB_ICONINFORMATION
                },
            );
            self.engine.call("input_response",json!({"requestId":v["requestId"],"buttonIndex":match result{IDNO=>1,IDCANCEL=>2,_=>0},"cancelled":result==IDCANCEL}));
        } else if v["event"] == "dialog_request" || v["popup"] == true {
            let mut reply = DialogValue {
                prompt: wide(if msg.is_empty() {
                    strv(&v["prompt"])
                } else {
                    msg
                }),
                value: None,
            };
            unsafe {
                DialogBoxParamW(
                    GetModuleHandleW(null()),
                    100 as _,
                    self.host,
                    Some(input_dialog),
                    &mut reply as *mut _ as _,
                );
            }
            self.engine.call("input_response",json!({"requestId":v["requestId"],"value":reply.value,"cancelled":reply.value.is_none()}));
        } else {
            self.s.request = Some(v.clone());
            self.s.io = true;
            self.engine.call("get_state", json!({}));
            self.s.status = "Waiting for input".into();
            let prompt = if !msg.is_empty() {
                msg.to_owned()
            } else {
                strv(&v["prompt"]).to_owned()
            };
            self.logs[1].output(msg);
            self.ask(INPUT, &prompt, "");
        }
    }
    pub(super) fn receive(&mut self, mut msg: Value) -> bool {
        let method = strv(&msg["id"]).to_string();
        let name = if method.is_empty() {
            strv(&msg["event"]).to_string()
        } else {
            method.clone()
        };
        let mut v = if method.is_empty() {
            msg
        } else {
            msg["result"].take()
        };
        if v.is_null() && !method.is_empty() {
            self.s.busy = false;
            self.s.running = false;
            self.s.after = 0;
            self.ed().send(SCI_SETREADONLY, 0, 0);
            self.error(&format!("{name} failed."));
            return true;
        }
        if v["textSegment"].is_array() {
            self.s.instructions =
                serde_json::from_value(v["textSegment"].take()).unwrap_or_default();
        }
        if v["labels"].is_array() {
            self.s.labels = list(&v["labels"]).to_vec();
            self.s.labels.sort_by_key(|r| num(&r["address"]));
            self.s.label_sort = false;
        }
        if v["settings"].is_object() {
            self.s.settings = v["settings"].clone();
        }
        match name.as_str() {
            "ready" => self.engine.call("init", json!({})),
            "init" => {
                for key in ["basicInstructions", "extendedInstructions", "directives"] {
                    for row in list(&v[key]) {
                        self.s.ops.insert(strv(&row["name"]).to_owned());
                    }
                }
                for i in 0..32 {
                    self.s.ops.insert(format!("$f{i}"));
                }
                self.s.info = v;
                self.s.ready = true;
                self.s.status = "Ready".into();
                self.log("MARS 4.5 engine ready.\n");
                self.engine.call("configure_tools",json!({"cacheEnabled":true,"cachePlacement":self.s.cache,"cacheSetSize":4,"cacheNumBlocks":self.s.options["blocks"].as_u64().unwrap_or(16),"cacheBlockSizeWords":self.s.options["words"].as_u64().unwrap_or(4),"cacheReplacement":num(&self.s.options["replacement"]),"memVisEnabled":true,"memVisBase":self.s.options["mapBase"].as_i64().unwrap_or(0x10010000)}));
                self.engine.call("get_state", json!({}));
                if self.s.settings["assembleOnOpen"] == true
                    && self.s.docs[self.s.tab].path.is_some()
                {
                    self.assemble(0);
                }
                return true;
            }
            "get_state" | "set_register" => {
                for r in list(&v["gpr"]) {
                    self.s.ops.insert(strv(&r["name"]).to_owned());
                }
                self.sync_regs(&v);
                self.analyze(false);
                return true;
            }
            "disconnected" => {
                self.s.ready = false;
                self.s.running = false;
                self.s.busy = false;
                self.ed().send(SCI_SETREADONLY, 0, 0);
                self.error("The engine exited. Save your work and restart MARS.");
            }
            "get_tool_snapshot" => {
                self.s.snapshot = v;
                return true;
            }
            "configure_tools" => {
                self.s.snapshot = v;
                return true;
            }
            "get_memory" => {
                if num(&v["startAddress"]) == self.s.base {
                    self.s.mem = list(&v["words"]).to_vec();
                }
            }
            "set_memory_word" => self.memory(),
            "get_dump_info" => self.dump(&v),
            "dump_memory" => {
                self.s.io = false;
                self.log(&format!("Memory saved to {}\n", strv(&v["path"])));
            }
            "run_io" => {
                self.logs[1].output(strv(&v["text"]));
                return false;
            }
            "clear_run_io" => {
                self.logs[1].load("");
                self.logs[1].send(SCI_SETREADONLY, 1, 0);
                return false;
            }
            "mars_message" => {
                self.log(strv(&v["text"]));
                return false;
            }
            "run_progress" => {
                if self.s.running && self.s.request.is_none() {
                    self.s.status =
                        format!("Running   ·   {} instructions", v["totalInstructions"]);
                }
            }
            "dialog_request" | "input_request" => self.input_request(&v),
            "assemble" => {
                self.s.busy = false;
                self.s.assembled = v["success"] == true;
                self.ed().send(SCI_SETREADONLY, 0, 0);
                self.log(&strv(&v["messages"]).replace(
                    &format!(
                        "{}\\",
                        if self.s.source_path.starts_with(&self.scratch) {
                            self.s.source_path.parent().unwrap().display()
                        } else {
                            self.scratch.display()
                        }
                    ),
                    "",
                ));
                self.s.top = 0;
                self.s.label_top = 0;
                self.s.base = num(&v["state"]["currentMemoryConfig"]["dataBase"]);
                if self.s.assembled {
                    if self.s.page != Page::Hardware {
                        self.s.page = Page::Execute;
                    }
                    self.s.status = "Assembled".into();
                    if self.s.flag("tips") {
                        self.log("F5 runs the program. Click a circle beside an instruction to pause there.\n");
                    }
                } else {
                    self.s.io = false;
                    self.s.console = true;
                    self.s.page = Page::Edit;
                    self.s.status = "Assembly failed".into();
                    self.s.after = 0;
                    if self.s.flag("tips") {
                        self.log(
                            "Check the first reported line, fix it, then press F3 to reassemble.\n",
                        );
                    }
                    if let Some(error) = list(&v["errors"]).iter().find(|v| v["isWarning"] != true)
                    {
                        self.ed()
                            .send(SCI_GOTOLINE, (num(&error["line"]) - 1).max(0) as _, 0);
                    }
                }
            }
            "reset" | "backstep" => {
                self.s.busy = false;
                self.s.done = false;
                self.s.status = if name == "reset" {
                    "Reset"
                } else {
                    "Backstepped"
                }
                .into();
                if name == "reset" {
                    self.logs[1].load("");
                    self.logs[1].send(SCI_SETREADONLY, 1, 0);
                }
            }
            "run_finished" | "step" => {
                self.s.running = false;
                self.s.done = v["done"] == true;
                self.ed().send(SCI_SETREADONLY, 0, 0);
                if self.s.request.take().is_some() {
                    self.s.task = 0
                }
                self.s.status = match strv(&v["reason"]) {
                    "NORMAL_TERMINATION" | "CLIFF_TERMINATION" => {
                        format!("Finished   ·   exit {}", v["exitCode"])
                    }
                    "EXCEPTION" => "Exception".into(),
                    "BREAKPOINT" => "Breakpoint".into(),
                    "STOPPED" => "Stopped".into(),
                    "PAUSED" => "Paused".into(),
                    _ => "Stepped".into(),
                };
                if let Some(err) = v["errorMessage"].as_str() {
                    self.error(err);
                }
                if self.s.done {
                    self.log(&format!("\n{}\n", self.s.status));
                    if self.s.flag("tips") && v["reason"] == "CLIFF_TERMINATION" {
                        self.log("Execution reached the end of the text segment. For an explicit exit, load 10 into $v0 and use syscall.\n");
                    }
                }
            }
            "update_settings" if v["state"].is_object() => {
                self.s.base = num(&v["currentMemoryConfig"]["dataBase"]);
                if v["state"]["assembled"] == false {
                    self.invalidate();
                    self.s.page = Page::Edit;
                }
            }
            _ => {}
        }
        if v["state"].is_object() {
            self.sync_regs(&v["state"]);
        }
        if self.s.page == Page::Hardware
            && matches!(
                name.as_str(),
                "step" | "run_finished" | "state_tick" | "reset" | "run_progress"
            )
        {
            self.snapshot();
        }
        if self.s.after != 0 && matches!(name.as_str(), "assemble" | "reset") {
            let id = std::mem::take(&mut self.s.after);
            self.execute(id);
        }
        true
    }
}

struct DialogValue {
    prompt: Vec<u16>,
    value: Option<String>,
}
unsafe extern "system" fn input_dialog(hwnd: HWND, msg: u32, w: usize, l: isize) -> isize {
    match msg {
        WM_INITDIALOG => {
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, l);
            SetDlgItemTextW(hwnd, 101, (*(l as *const DialogValue)).prompt.as_ptr());
            SetFocus(GetDlgItem(hwnd, 102));
            0
        }
        WM_COMMAND if matches!((w & 65535) as i32, IDOK | IDCANCEL) => {
            if (w & 65535) as i32 == IDOK {
                let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut DialogValue;
                let mut buf = vec![0; 32768];
                let n = GetDlgItemTextW(hwnd, 102, buf.as_mut_ptr(), 32768);
                (*ptr).value = Some(String::from_utf16_lossy(&buf[..n as usize]));
            }
            EndDialog(hwnd, 1);
            1
        }
        _ => 0,
    }
}

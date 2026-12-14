use super::*;
pub(super) const ASSEMBLE: usize = 30;
pub(super) const RUN: usize = 31;
pub(super) const STEP: usize = 32;
pub(super) const BACK: usize = 33;
pub(super) const RESET: usize = 36;
pub(super) const INPUT: usize = 90;
pub(super) const REFRESH_FILES: usize = 98;
pub(super) const FILTER_FILES: usize = 99;
pub(super) const CLEAR_FILES: usize = 118;
// Direct window actions have a wider ID than native menu commands.
pub(super) const PROJECT_FILE: usize = 100_000_000;
pub(super) const JUMP_LABEL: usize = 200_000_000;
pub(super) const SELECT_TAB: usize = 300_000_000;
pub(super) const SETTINGS: [(&str, &str); 14] = [
    ("extendedAssembler", "Extended instructions"),
    ("assembleOnOpen", "Assemble on open"),
    ("assembleAll", "Assemble folder"),
    ("warningsAreErrors", "Treat warnings as errors"),
    ("startAtMain", "Start at main"),
    ("programArguments", "Program arguments"),
    ("delayedBranching", "Delayed branching"),
    ("selfModifyingCode", "Self-modifying code"),
    ("exceptionHandlerEnabled", "Use exception handler"),
    ("displayAddressesInHex", "Hexadecimal addresses"),
    ("displayValuesInHex", "Hexadecimal values"),
    ("registersHighlighting", "Highlight changed registers"),
    ("dataSegmentHighlighting", "Follow memory writes"),
    ("labelWindowVisibility", "Show labels"),
];
pub(super) const MAPS: [&str; 3] = ["Default", "CompactDataAtZero", "CompactTextAtZero"];
const GUIDES: [&str; 10] = [
    "SyscallHelp",
    "MacrosHelp",
    "ExceptionsHelp",
    "MarsHelpIntro",
    "MarsHelpIDE",
    "MarsHelpDebugging",
    "MarsHelpSettings",
    "MarsHelpTools",
    "MarsHelpLimits",
    "MarsHelpHistory",
];
fn popup(host: HWND, choices: Vec<(usize, String, bool)>) -> usize {
    unsafe {
        let menu = CreatePopupMenu();
        for (id, label, check) in choices {
            AppendMenuW(
                menu,
                if id == 0 {
                    MF_SEPARATOR
                } else if check {
                    MF_CHECKED
                } else {
                    MF_STRING
                },
                id,
                wide(&label.replace('&', "&&")).as_ptr(),
            );
        }
        let mut p = POINT::default();
        GetCursorPos(&mut p);
        let result = TrackPopupMenu(
            menu,
            TPM_RETURNCMD | TPM_NONOTIFY,
            p.x,
            p.y,
            0,
            host,
            null(),
        );
        DestroyMenu(menu);
        result as _
    }
}
fn item(id: usize, label: &str) -> (usize, String, bool) {
    (id, label.into(), false)
}
impl Workspace {
    pub(super) fn dump(&self, v: &Value) {
        let mut opts = vec![];
        let mut pairs = vec![];
        for segment in list(&v["segments"]) {
            for fmt in list(&v["formats"]) {
                pairs.push((segment, fmt));
                opts.push(item(
                    pairs.len(),
                    &format!(
                        "{}    {}",
                        strv(&segment["name"]),
                        strv(&fmt["commandDescriptor"])
                    ),
                ));
            }
        }
        if opts.is_empty() {
            alert(
                self.host,
                "Assemble a program with a text or data segment first.",
                MB_ICONINFORMATION,
            );
            return;
        }
        let i = popup(self.host, opts);
        if i == 0 {
            return;
        }
        let (seg, fmt) = pairs[i - 1];
        if let Some(path) = self.pick(
            true,
            &format!("memory.{}", strv(&fmt["fileExtension"])),
            true,
        ) {
            self.engine.call("dump_memory",json!({"firstAddress":seg["baseAddress"],"lastAddress":seg["highAddress"],"formatDescriptor":fmt["commandDescriptor"],"outputPath":path}));
        }
    }
    fn menu(&mut self, id: usize) {
        let s = &self.s;
        let mut items = match id {
            1 => vec![
                item(10, "New\tCtrl+N"),
                item(80, "New from template…\tCtrl+Shift+N"),
                item(81, "Recent files"),
                item(11, "Open…\tCtrl+O"),
                item(12, "Open folder…\tCtrl+Shift+O"),
                item(0, ""),
                item(13, "Save\tCtrl+S"),
                item(14, "Save as…\tCtrl+Shift+S"),
                item(15, "Save all"),
                (16, "Auto-save".into(), s.autosave),
                item(17, "Close tab\tCtrl+W"),
                item(0, ""),
                item(248, "Revert to saved"),
                item(19, "Print…\tCtrl+P"),
                item(18, "Dump memory…\tCtrl+D"),
                item(0, ""),
                item(100, "Hello world"),
                item(101, "Fibonacci"),
                item(102, "Double a number"),
                item(103, "Bitmap gradient"),
                item(0, ""),
                item(EXIT, "Exit"),
            ],
            2 => vec![
                item(110, "Undo\tCtrl+Z"),
                item(111, "Redo\tCtrl+Y"),
                item(112, "Cut\tCtrl+X"),
                item(113, "Copy\tCtrl+C"),
                item(114, "Paste\tCtrl+V"),
                item(115, "Select all\tCtrl+A"),
                item(0, ""),
                item(71, "Problems and quick fixes\tCtrl+."),
                item(20, "Find…\tCtrl+F"),
                item(21, "Find next\tCtrl+G"),
                item(28, "Find previous\tCtrl+Shift+G"),
                item(22, "Replace all…\tCtrl+H"),
                item(23, "Go to line…\tCtrl+L"),
                item(24, "Format code\tCtrl+Shift+F"),
                item(116, "Outdent\tCtrl+["),
                item(117, "Indent\tCtrl+]"),
                item(25, "Toggle comment\tCtrl+/"),
                (26, "Smart suggestions".into(), s.smart),
            ],
            3 => vec![
                item(40, "Edit\tCtrl+1"),
                item(41, "Execute\tCtrl+2"),
                (42, "Registers\tCtrl+I".into(), s.regs_visible),
                (43, "Console\tCtrl+J".into(), s.console),
                (44, "Explorer".into(), s.sidebar),
                item(45, "Appearance\tCtrl+,"),
                item(46, "Zoom in\tCtrl++"),
                item(47, "Zoom out\tCtrl+-"),
                item(48, "Reset zoom\tCtrl+0"),
            ],
            4 => vec![
                item(30, "Assemble\tF3"),
                item(31, "Run\tF5"),
                item(32, "Step\tF7"),
                item(33, "Backstep\tF8"),
                item(34, "Pause\tF9"),
                item(35, "Stop\tF11"),
                item(36, "Reset\tF12"),
                item(0, ""),
                item(37, "Toggle breakpoint\tF6"),
                item(38, "Clear breakpoints\tCtrl+K"),
                (39, "Mute breakpoints".into(), s.muted),
                item(50, "Program arguments…"),
            ],
            5 => vec![
                item(51, "Execution statistics"),
                item(800, "Hardware lab — Bitmap"),
                item(801, "Memory references"),
                item(802, "Digital lab and MMIO"),
                item(803, "IEEE 754 inspector"),
                item(0, ""),
            ],
            6 => SETTINGS
                .iter()
                .enumerate()
                .map(|(i, (key, label))| (200 + i, label.to_string(), s.settings[key] == true))
                .collect(),
            7 => vec![
                item(52, "Instruction reference\tF1"),
                item(53, "Quick tour"),
                item(54, "About MARS"),
                item(0, ""),
            ],
            8 => SPEEDS
                .iter()
                .enumerate()
                .map(|(i, v)| {
                    (
                        300 + i,
                        if i == 9 {
                            "Unlimited".into()
                        } else {
                            format!("{v} instructions / sec")
                        },
                        s.speed == i,
                    )
                })
                .collect(),
            9 => BASES
                .iter()
                .enumerate()
                .map(|(i, (label, k))| {
                    item(
                        320 + i,
                        &format!(
                            "{label}   {}",
                            word(num(&s.regs["currentMemoryConfig"][k]), true)
                        ),
                    )
                })
                .collect(),
            80 => EXAMPLES
                .iter()
                .enumerate()
                .map(|(i, (name, _))| item(100 + i, name))
                .collect(),
            81 => s
                .recent
                .iter()
                .enumerate()
                .map(|(i, p)| item(350 + i, &p.to_string_lossy()))
                .chain([item(247, "Clear recent files")])
                .collect(),
            82 => FLAGS
                .iter()
                .take(6)
                .enumerate()
                .map(|(i, (k, l))| (230 + i, l.to_string(), s.flag(k)))
                .chain([
                    item(0, ""),
                    item(240, "Tab width: 2"),
                    item(241, "Tab width: 4"),
                    item(242, "Tab width: 8"),
                    item(0, ""),
                    item(243, "Suggest after one character"),
                    item(244, "Suggest after two characters"),
                    item(245, "Suggest after three characters"),
                    item(246, "Choose font…"),
                ])
                .collect(),
            83 => vec![
                item(260, "Classic"),
                item(261, "Smooth"),
                item(262, "Vivid"),
                item(0, ""),
                item(250, "Bar"),
                item(251, "Pill"),
                item(252, "Block"),
                item(253, "Frame"),
                item(254, "Underline"),
                item(0, ""),
                item(255, "Blink"),
                item(256, "Solid"),
                item(257, "Breathe"),
                item(0, ""),
                item(85, "Customize effects…"),
            ],
            84 => s
                .palettes
                .iter()
                .enumerate()
                .map(|(i, t)| (900 + i, strv(&t["name"]).to_owned(), i == s.theme))
                .collect(),
            85 => FLAGS
                .iter()
                .enumerate()
                .skip(6)
                .map(|(i, (k, l))| (230 + i, l.to_string(), s.flag(k)))
                .chain([
                    item(0, ""),
                    item(265, "Embers"),
                    item(266, "Ripple"),
                    item(267, "Prism"),
                    item(268, "Bits"),
                    item(0, ""),
                    item(270, "Comet"),
                    item(271, "Elastic"),
                    item(272, "Echoes"),
                    item(273, "Beam"),
                    item(0, ""),
                    item(275, "Glow off"),
                    item(276, "Subtle glow"),
                    item(277, "Balanced glow"),
                    item(278, "Vivid glow"),
                ])
                .collect(),
            97 => vec![
                item(886, "Reset cache"),
                item(0, ""),
                item(887, "8 blocks"),
                item(888, "16 blocks"),
                item(889, "32 blocks"),
                item(890, "64 blocks"),
                item(0, ""),
                item(891, "1 word per block"),
                item(892, "2 words per block"),
                item(893, "4 words per block"),
                item(894, "8 words per block"),
                item(0, ""),
                item(895, "Least recently used"),
                item(896, "Random replacement"),
            ],
            70 => s
                .docs
                .iter()
                .enumerate()
                .map(|(i, d)| {
                    let mut title = d.name.clone();
                    if d.dirty() {
                        title.push_str(" •");
                    }
                    if s.docs
                        .iter()
                        .any(|other| other.name == d.name && other.edit != d.edit)
                    {
                        if let Some(parent) = d.path.as_ref().and_then(|p| p.parent()) {
                            title.push_str(&format!("    {}", parent.display()));
                        }
                    }
                    (SELECT_TAB + i, title, s.tab == i)
                })
                .collect(),
            71 => {
                let text = self.ed().value();
                let a = source::scan(&text, &s.ops);
                let mut entries = vec![];
                for (i, (line, p, n, msg)) in a.warnings.iter().enumerate().take(150) {
                    entries.push(item(
                        1_000_000 + line,
                        &format!("Line {}   ·   {msg}", line + 1),
                    ));
                    if let Some(fix) = source::fix(&text[*p..p + n], msg, &a, &s.ops) {
                        entries.push(item(950_000 + i, &format!("    Quick fix   →   {fix}")));
                    }
                }
                entries
            }
            _ => vec![],
        };
        if id == 5 {
            for (i, t) in list(&s.info["classicTools"]).iter().enumerate() {
                items.push(item(400 + i, strv(&t["name"])));
            }
        }
        if id == 6 {
            items.push(item(214, "Choose exception handler…"));
            items.push((
                249,
                "Popup syscall input".into(),
                s.settings["popupSyscallInput"] == true,
            ));
            items.push(item(82, "Editor settings…"));
            items.push(item(83, "Cursor and typing effects…"));
            items.push(item(0, ""));
            for (i, m) in MAPS.iter().enumerate() {
                items.push((
                    220 + i,
                    m.to_string(),
                    s.settings["memoryConfiguration"] == *m,
                ));
            }
        }
        if id == 7 {
            for (i, name) in GUIDES.iter().enumerate() {
                items.push(item(500 + i, name.trim_start_matches("MarsHelp")));
            }
        }
        if !items.is_empty() {
            let choice = popup(self.host, items);
            if choice != 0 {
                self.command(choice);
            }
        }
    }
    fn finish_prompt(&mut self, accept: bool) {
        let id = std::mem::take(&mut self.s.task);
        let text = self.input.value();
        if id == INPUT {
            if let Some(v) = self.s.request.take() {
                self.engine.call(
                    "input_response",
                    json!({"requestId":v["requestId"],"value":text,"cancelled":!accept}),
                );
                self.logs[1].output(&format!("{text}\n"));
                self.s.status = "Running".into();
            }
            return;
        }
        if !accept {
            return;
        }
        let ed = self.ed();
        match id {
            20 | 22 => {
                self.s.query = text;
                if id == 22 && !self.s.query.is_empty() {
                    self.ask(27, "Replace all with", "")
                } else {
                    self.command(21)
                }
            }
            27 => {
                let src = ed.value();
                ed.replace(0, src.len(), &src.replace(&self.s.query, &text));
            }
            23 => {
                if let Ok(n) = text.parse::<usize>() {
                    ed.send(SCI_GOTOLINE, n.saturating_sub(1), 0);
                }
            }
            50 => {
                self.s.args = text;
                self.set("programArguments", json!(true));
            }
            94 => {
                self.s.label_filter = text.to_lowercase();
                self.s.label_top = 0;
            }
            61 => {
                self.s.reg_filter = text.to_lowercase();
                self.s.reg_top = 0;
            }
            62 => {
                self.s.help_filter = text.to_lowercase();
                self.s.help_top = 0;
            }
            65 | 66 => {
                if let Some(n) = source::number(&text) {
                    if id == 65 {
                        self.s.base = n & !3;
                        self.memory();
                    } else {
                        self.engine
                            .call("set_memory_word", json!({"address":self.s.param,"value":n}));
                    }
                } else {
                    self.error("Enter a 32-bit decimal, 0x hexadecimal, or 0b binary value.");
                }
            }
            280 | 281 | 285 if !text.trim().is_empty() => {
                if id == 280 {
                    let mut theme = self.s.palettes[self.s.theme].clone();
                    theme["isCustom"] = json!(true);
                    theme["id"] = json!(format!(
                        "windows-{}",
                        std::time::SystemTime::now()
                            .duration_since(std::time::UNIX_EPOCH)
                            .unwrap_or_default()
                            .as_nanos()
                    ));
                    self.s.theme = self.s.palettes.len();
                    self.s.palettes.push(theme);
                }
                self.s.palettes[self.s.theme][if id == 285 { "tagline" } else { "name" }] =
                    json!(text);
                self.prefs();
                self.apply_style();
            }
            884 => {
                if let Some(n) = source::number(&text) {
                    self.s.options["mapBase"] = json!(n & !3);
                    self.engine
                        .call("configure_tools", json!({"memVisBase":n&!3}));
                    self.snapshot();
                }
            }
            805 => {
                if let Some(n) = source::number(&text) {
                    self.s.bitmap = n & !3;
                    self.snapshot();
                }
            }
            806 => {
                if let Some(c) = text.chars().next() {
                    self.engine
                        .call("mmio_key_press", json!({"charCode":c as u32}));
                    self.snapshot();
                }
            }
            808 => {
                if let Some(v) = text
                    .parse::<f32>()
                    .ok()
                    .map(f32::to_bits)
                    .or_else(|| source::number(&text).map(|v| v as u32))
                {
                    self.s.float = v
                } else {
                    self.error("Enter a float or a 32-bit hex word.")
                }
            }
            67 => {
                self.s.param["value"] = if matches!(strv(&self.s.param["bank"]), "gpr" | "cp0") {
                    json!(source::number(&text).map(|n| n.to_string()).unwrap_or(text))
                } else {
                    json!(text)
                };
                self.engine.call("set_register", self.s.param.clone());
            }
            _ => {}
        }
    }
    pub(super) fn command(&mut self, id: usize) {
        if self.s.task != 0 && !matches!(id, 91 | 92 | 35 | EXIT) {
            return;
        }
        if self.s.page == Page::Tour && matches!(id, 30..=33 | 40 | 41 | 93) {
            let n = self.s.tour;
            self.s.first = false;
            self.s.page = Page::Edit;
            if id != 40 {
                self.new_doc(None,"Print.asm".into(),&format!("# My first MIPS program\n.text\n.globl main\nmain:\n    addi  $a0, $zero, {n}\n    addi  $v0, $zero, 1\n    syscall\n    addi  $v0, $zero, 10\n    syscall\n"));
            }
            self.prefs();
        }
        let ed = self.ed();
        let i = self.s.tab;
        let locked = self.s.running || self.s.busy;
        if locked
            && matches!(id,10..=15|17..=18|22|24..=25|30..=33|36|50|100..=115|200..=222|5000..=9999)
        {
            return;
        }
        match id {
            1..=9 | 70 | 71 | 80..=85 | 97 => self.menu(id),
            10 => self.new_doc(None, format!("Untitled {}.asm", self.s.next + 1), ""),
            11 => {
                if let Some(p) = self.pick(false, "", false) {
                    self.open(p);
                }
            }
            12 => unsafe {
                let bi = BROWSEINFOW {
                    hwndOwner: self.host,
                    lpszTitle: w!("Choose a folder of MIPS source files"),
                    ulFlags: BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE,
                    ..Default::default()
                };
                let p = SHBrowseForFolderW(&bi);
                if !p.is_null() {
                    let mut buf = [0; 260];
                    if SHGetPathFromIDListW(p, buf.as_mut_ptr()) != 0 {
                        self.folder(Path::new(&String::from_utf16_lossy(
                            &buf[..buf.iter().position(|n| *n == 0).unwrap()],
                        )));
                    }
                    windows_sys::Win32::System::Com::CoTaskMemFree(p as _);
                }
            },
            13 | 14 => {
                self.save(i, id == 14);
            }
            15 => {
                for n in 0..self.s.docs.len() {
                    if self.s.docs[n].dirty() && !self.save(n, false) {
                        break;
                    }
                }
            }
            16 => {
                self.s.autosave = !self.s.autosave;
                self.prefs();
            }
            17 => self.close(),
            18 => {
                if self.s.assembled {
                    self.engine.call("get_dump_info", json!({}))
                } else {
                    self.error("Assemble before dumping memory.")
                }
            }
            19 => ed.print(self.host, &self.s.docs[i].name),
            20 | 22 | 23 => {
                self.s.page = Page::Edit;
                let query = self.s.query.clone();
                self.ask(
                    id,
                    if id == 23 { "Go to line" } else { "Find" },
                    if id == 23 { "" } else { &query },
                );
            }
            21 | 28 => {
                self.s.page = Page::Edit;
                let src = ed.value();
                let start = ed.get(SCI_GETSELECTIONEND);
                let q = &self.s.query;
                if q.is_empty() {
                    self.command(20);
                } else if let Some(pos) = if id == 28 {
                    src.get(..ed.get(SCI_GETSELECTIONSTART))
                        .and_then(|s| s.rfind(q))
                        .or_else(|| src.rfind(q))
                } else {
                    src.get(start..)
                        .and_then(|s| s.find(q))
                        .map(|i| i + start)
                        .or_else(|| src.find(q))
                } {
                    ed.send(SCI_SETSEL, pos, pos + q.len());
                    ed.get(SCI_SCROLLCARET);
                } else {
                    self.error("No matches.");
                }
            }
            116 | 117 => {
                ed.get(if id == 116 { SCI_BACKTAB } else { SCI_TAB });
            }
            24 => {
                let src = ed.value();
                ed.replace(0, src.len(), &source::format_code(&src, &self.s.ops));
            }
            25 => {
                let line = |p| ed.send(SCI_LINEFROMPOSITION, p, 0);
                let a = ed.get(SCI_GETSELECTIONSTART);
                let b = ed.get(SCI_GETSELECTIONEND);
                ed.get(SCI_BEGINUNDOACTION);
                for row in (line(a)..=line(b.saturating_sub(usize::from(b > a)))).rev() {
                    let p = ed.send(SCI_GETLINEINDENTPOSITION, row, 0);
                    if ed.send(SCI_GETCHARAT, p, 0) == 35 {
                        ed.replace(p, p + 1, "")
                    } else {
                        ed.replace(p, p, "#")
                    }
                }
                ed.get(SCI_ENDUNDOACTION);
            }
            26 => {
                self.s.smart = !self.s.smart;
                self.analyze(false);
                self.prefs();
            }
            ASSEMBLE => self.assemble(0),
            RUN | STEP | BACK | RESET => {
                if self.s.assembled || matches!(id, RUN | STEP) {
                    self.execute(id)
                }
            }
            34 | 35 => {
                if self.s.running {
                    self.engine
                        .call(if id == 34 { "pause" } else { "stop" }, json!({}));
                }
            }
            37 => ed.toggle(ed.line()),
            38 => {
                ed.send(SCI_MARKERDELETEALL, 0, 0);
                self.s.addr_bp.clear();
            }
            39 => self.s.muted = !self.s.muted,
            40 => self.s.page = Page::Edit,
            41 => {
                if self.s.assembled {
                    self.s.page = Page::Execute
                } else {
                    self.assemble(0)
                }
            }
            42 => self.s.regs_visible = !self.s.regs_visible,
            43 => self.s.console = !self.s.console,
            44 => {
                self.s.sidebar = !self.s.sidebar;
                self.s.filtering = false;
                if self.s.sidebar {
                    self.s.page = Page::Edit;
                    if self.s.folder.is_none() {
                        if let Some(path) = self.s.docs[i].path.clone() {
                            if let Some(parent) = path.parent() {
                                self.folder(parent);
                            }
                        }
                    } else {
                        self.refresh_project();
                    }
                }
            }
            45 => self.s.page = Page::Appearance,
            46..=48 => {
                self.s.zoom = match id {
                    46 => (self.s.zoom + 1).min(10),
                    47 => (self.s.zoom - 1).max(-3),
                    _ => 0,
                };
                self.apply_style();
                self.prefs();
            }
            50 => self.ask(id, "Program arguments", &self.s.args.clone()),
            51 => self.s.page = Page::Analysis,
            52 => self.s.page = Page::Reference,
            53 => {
                self.s.page = Page::Tour;
                self.s.tour = 42;
            }
            87 => {
                self.example(2);
                self.s.console = true;
                self.s.io = false;
                self.log("\nQuick tour   ·   Double a number\n1. Press F3 to assemble. Press F5 to run.\n2. Type 21 and press Enter. Look for 42 in Run I/O.\n3. Press F12 to reset. Try F7 and F8 to watch the registers change.\n");
            }
            54 => {
                alert(
                    self.host,
                    concat!(
                        "MARS for Windows  ", env!("CARGO_PKG_VERSION"),
                        "\nMIPS Assembler and Runtime Simulator\n\n",
                        "Based on MARS 4.5 by Pete Sanderson and Kenneth Vollmar.\n",
                        "Built with Rust, Native Shell and Scintilla. See LICENSE and the licenses folder.\n\n",
                        "I made this unofficial side project for fun. It comes as is, without warranty. ",
                        "Use it at your own risk. To the extent permitted by law, I am not responsible ",
                        "for incorrect results, lost work or other damage caused by using it."
                    ),
                    MB_ICONINFORMATION,
                );
            }
            55 | 56 => {
                self.s.io = id == 56;
                self.s.console = true;
            }
            57 => {
                let c = self.logs[self.s.io as usize];
                c.load("");
                c.send(SCI_SETREADONLY, 1, 0);
            }
            58 => {
                let c = self.logs[self.s.io as usize];
                c.get(SCI_SELECTALL);
                c.get(SCI_COPY);
                c.send(SCI_GOTOPOS, c.get(SCI_GETLENGTH), 0);
            }
            59 => self.set(
                "displayValuesInHex",
                json!(self.s.settings["displayValuesInHex"] != true),
            ),
            60 => {
                self.s.reg_mode = (self.s.reg_mode + 1) % 3;
                self.s.reg_top = 0;
            }
            61 => self.ask(id, "Filter registers", &self.s.reg_filter.clone()),
            62 => self.ask(id, "Search reference", &self.s.help_filter.clone()),
            63 | 64 => {
                self.s.base = self.s.base.wrapping_add(if id == 63 { -512 } else { 512 });
                self.memory();
            }
            65 => self.ask(id, "Memory address", &word(self.s.base, true)),
            68 => self.s.mem_mode = (self.s.mem_mode + 1) % 3,
            290..=292 => self.s.mem_mode = id - 290,
            69 => self.jump(num(&self.s.regs["pc"])),
            72 => self.set(
                "labelWindowVisibility",
                json!(self.s.settings["labelWindowVisibility"] != true),
            ),
            73 => {
                self.s.dis_mode = (self.s.dis_mode + 1) % 2;
                self.s.reg_top = 0;
            }
            74 => self.s.top = self.s.top.saturating_sub(self.s.rows),
            75 => {
                self.s.top =
                    (self.s.top + self.s.rows).min(self.s.instructions.len().saturating_sub(1))
            }
            76 => self.s.reg_top = self.s.reg_top.saturating_sub(12),
            77 => self.s.reg_top += 12,
            78 => self.s.help_top = self.s.help_top.saturating_sub(8),
            79 => self.s.help_top += 8,
            94 => self.ask(94, "Filter labels", &self.s.label_filter.clone()),
            95 => {
                self.s.label_sort = !self.s.label_sort;
                if self.s.label_sort {
                    self.s.labels.sort_by_key(|r| strv(&r["name"]).to_owned());
                } else {
                    self.s.labels.sort_by_key(|r| num(&r["address"]));
                }
            }
            96 => {
                alert(self.host,"Operand key\n\n$zero – $ra     integer registers\n$f0 – $f31        floating-point registers\nimm                 immediate constant\noffset(base)    displacement plus base register\nlabel                symbolic address\n\nUse even-numbered register pairs for doubles.",MB_ICONINFORMATION);
            }
            91 | 92 => self.finish_prompt(id == 91),
            100..=106 => self.example(id - 100),
            110..=115 => {
                ed.get(
                    [
                        SCI_UNDO,
                        SCI_REDO,
                        SCI_CUT,
                        SCI_COPY,
                        SCI_PASTE,
                        SCI_SELECTALL,
                    ][id - 110],
                );
            }
            120..=122 => {
                self.s.bank = id - 120;
                self.s.reg_top = 0;
                self.s.reg_filter.clear();
                self.s.reg_mode = 0;
            }
            123..=125 => {
                self.s.label_group = id - 123;
                self.s.label_top = 0;
            }
            130..=132 => {
                self.s.help_group = id - 130;
                self.s.help_top = 0;
            }
            140..=146 => {
                self.s.theme = id - 140;
                self.apply_style();
                self.prefs();
            }
            150..=152 => {
                self.s.options["typeface"] = Value::Null;
                self.s.font = id - 150;
                self.apply_style();
                self.prefs();
            }
            200..=213 => {
                let key = SETTINGS[id - 200].0;
                self.set(key, json!(self.s.settings[key] != true));
            }
            214 => {
                if let Some(p) = self.pick(false, "", false) {
                    self.set("exceptionHandlerPath", json!(p));
                    self.set("exceptionHandlerEnabled", json!(true));
                }
            }
            220..=222 => self.set("memoryConfiguration", json!(MAPS[id - 220])),
            86 => self.s.page = Page::Studio,
            88 => self.s.tour = (self.s.tour - 1).max(0),
            89 => self.s.tour = (self.s.tour + 1).min(999),
            230..=285 | 330..=399 | 900..=998 => self.preferences(id),
            300..=309 => {
                self.s.speed = id - 300;
                self.engine
                    .call("set_speed", json!({"speed":SPEEDS[id-300]}));
            }
            320..=327 => {
                self.s.base = num(&self.s.regs["currentMemoryConfig"][BASES[id - 320].1]);
                self.memory();
            }
            400..=499 => {
                if let Some(t) = list(&self.s.info["classicTools"]).get(id - 400) {
                    self.engine
                        .call("launch_classic_tool", json!({"className":t["className"]}));
                }
            }
            500..=509 => unsafe {
                let p = self.home.join(format!("help/{}.html", GUIDES[id - 500]));
                ShellExecuteW(
                    self.host,
                    w!("open"),
                    wide(&p.to_string_lossy()).as_ptr(),
                    null(),
                    null(),
                    SW_SHOW,
                );
            },
            800..=896 => self.tools(id),
            EXIT => {
                if (0..self.s.docs.len()).all(|i| self.confirm(i)) {
                    self.prefs();
                    unsafe {
                        DestroyWindow(self.host);
                    }
                }
            }

            REFRESH_FILES => self.refresh_project(),
            FILTER_FILES
                if self.s.sidebar && self.s.page == Page::Edit && !self.s.project.is_empty() =>
            {
                self.s.filtering = true;
                self.file_search.load(&self.s.project_filter);
                self.file_search.get(SCI_SELECTALL);
            }
            CLEAR_FILES => {
                self.s.filtering = false;
                self.s.filter_files(String::new());
            }
            SELECT_TAB.. => self.switch(id - SELECT_TAB),
            JUMP_LABEL.. => {
                if let Some(r) = self.s.labels.get(id - JUMP_LABEL) {
                    self.jump(num(&r["address"]));
                }
            }
            PROJECT_FILE.. => {
                if !locked {
                    if let Some(p) = self.s.project.get(id - PROJECT_FILE) {
                        self.open(p.clone());
                    }
                }
            }
            5000..=5127 => {
                if let Some(r) = self.s.mem.get(id - 5000) {
                    self.s.param = r["address"].clone();
                    self.ask(66, "Memory word", &word(num(&r["value"]), true));
                }
            }
            6000..=6034 => {
                let n = id - 6000;
                let bank = if self.s.bank == 1 {
                    if self.s.dis_mode == 1 {
                        "cp1_double"
                    } else {
                        "cp1_float"
                    }
                } else {
                    BANKS[self.s.bank]
                };
                if let Some(r) = list(&self.s.regs[BANKS[self.s.bank]])
                    .iter()
                    .find(|r| num(&r["number"]) == n as i32)
                {
                    let val = if self.s.bank == 1 {
                        strv(
                            &r[if self.s.dis_mode == 1 {
                                "doubleValue"
                            } else {
                                "floatValue"
                            }],
                        )
                        .to_owned()
                    } else {
                        word(num(&r["value"]), true)
                    };
                    self.s.param = json!({"bank":bank,"id":n});
                    self.ask(67, &format!("Edit {}", strv(&r["name"])), &val);
                }
            }
            6100..=6107 => {
                let n = id - 6100;
                self.engine.call(
                    "set_register",
                    json!({"bank":"cp1_flag","id":n,"value":self.s.regs["cp1Flags"][n]!=true}),
                );
            }
            10000..=299999 => {
                if let Some(r) = self.s.instructions.get(id - 10000) {
                    let addr = num(&r["address"]);
                    let line = num(&r["sourceLine"]);
                    if !self.s.addr_bp.remove(&addr) {
                        if line > 0
                            && self.own(r)
                            && self
                                .s
                                .instructions
                                .iter()
                                .position(|a| a["sourceLine"] == r["sourceLine"] && self.own(a))
                                == Some(id - 10000)
                        {
                            ed.toggle(line as usize - 1);
                        } else {
                            self.s.addr_bp.insert(addr);
                        }
                    }
                }
            }
            900000..=949999 => {
                let key =
                    ["basicInstructions", "extendedInstructions", "directives"][self.s.help_group];
                if let Some(r) = list(&self.s.info[key]).get(id - 900000) {
                    alert(
                        self.host,
                        &format!(
                            "{}    {}\n\n{}",
                            strv(&r["name"]),
                            strv(&r["example"]),
                            strv(&r["description"])
                        ),
                        MB_ICONINFORMATION,
                    );
                }
            }
            300000..=599999 if !locked => {
                if let Some(r) = self.s.instructions.get(id - 300000) {
                    self.s.param = r["address"].clone();
                    self.ask(66, "Instruction word", &word(num(&r["code"]), true));
                }
            }
            600000..=899999 => {
                if let Some(r) = self.s.instructions.get(id - 600000) {
                    let n = num(&r["sourceLine"]);
                    if n > 0 && self.own(r) {
                        self.s.page = Page::Edit;
                        ed.send(SCI_GOTOLINE, n as usize - 1, 0);
                    }
                }
            }
            950_000..=950_149 if !locked => {
                let text = ed.value();
                let a = source::scan(&text, &self.s.ops);
                if let Some(&(_, p, n, msg)) = a.warnings.get(id - 950_000) {
                    if let Some(fix) = source::fix(&text[p..p + n], msg, &a, &self.s.ops) {
                        ed.replace(p, p + n, &fix);
                        ed.send(SCI_GOTOPOS, p + fix.len(), 0);
                    }
                }
            }
            1_000_000.. => {
                self.s.page = Page::Edit;
                ed.send(SCI_GOTOLINE, id - 1_000_000, 0);
            }
            _ => {}
        }
    }
}

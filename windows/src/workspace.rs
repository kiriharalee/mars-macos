use super::*;
use std::{env, fs, io::Write};
use windows_sys::Win32::UI::Controls::Dialogs::*;
#[path = "commands.rs"]
mod commands;
#[path = "hardware.rs"]
mod hardware;
#[path = "layout.rs"]
mod layout;
#[path = "protocol.rs"]
mod protocol;
use commands::*;
#[path = "effects.rs"]
mod effects;
#[path = "preferences.rs"]
mod preferences;
use preferences::*;

const EXAMPLES: [(&str, &str); 7] = [
    ("Hello.asm", include_str!("../examples/Hello.asm")),
    ("Fibonacci.asm", include_str!("../examples/Fibonacci.asm")),
    ("Double.asm", include_str!("../examples/Double.asm")),
    ("Display.asm", include_str!("../examples/Display.asm")),
    ("Sum.asm", include_str!("../examples/Sum.asm")),
    ("Sunset.asm", include_str!("../examples/Sunset.asm")),
    ("Blank.asm", include_str!("../examples/Blank.asm")),
];
const SPEEDS: [f64; 10] = [0.05, 0.25, 0.5, 1., 2., 5., 10., 20., 30., 40.];
const FONTS: [&str; 3] = ["Consolas", "Cascadia Mono", "Courier New"];
const BANKS: [&str; 3] = ["gpr", "cp1", "cp0"];
const BASES: [(&str, &str); 8] = [
    (".data", "dataBase"),
    ("$gp", "globalPointer"),
    ("$sp", "stackPointer"),
    ("Heap", "heapBase"),
    (".extern", "externBase"),
    (".kdata", "kernelDataBase"),
    ("MMIO", "mmioBase"),
    (".text", "textBase"),
];
fn strv(v: &Value) -> &str {
    v.as_str().unwrap_or("")
}
fn num(v: &Value) -> i32 {
    v.as_i64().unwrap_or(0) as i32
}
fn list(v: &Value) -> &[Value] {
    v.as_array().map(Vec::as_slice).unwrap_or_default()
}
fn word(n: i32, hex: bool) -> String {
    if hex {
        format!("0x{n:08X}")
    } else {
        n.to_string()
    }
}
fn file_name(p: &Path) -> String {
    p.file_name()
        .unwrap_or_default()
        .to_string_lossy()
        .into_owned()
}
fn prefs() -> PathBuf {
    env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(env::temp_dir)
        .join("MARS-Windows/settings.json")
}

struct Document {
    noticed: String,
    path: Option<PathBuf>,
    name: String,
    edit: Editor,
    saved: String,
    bom: bool,
    warnings: Vec<(usize, String)>,
}
impl Document {
    fn dirty(&self) -> bool {
        self.edit.get(SCI_GETMODIFY) != 0
    }
}
#[derive(Clone, Copy, PartialEq, Default)]
enum Page {
    #[default]
    Edit,
    Execute,
    Reference,
    Analysis,
    Appearance,
    Hardware,
    Tour,
    Studio,
}
#[derive(Default)]
struct State {
    caret: Option<(usize, usize)>,
    label_filter: String,
    label_group: usize,
    label_sort: bool,
    first: bool,
    tour: i32,
    palettes: Vec<Value>,
    recent: Vec<PathBuf>,
    folder: Option<PathBuf>,
    options: Value,
    grid: usize,
    tool: usize,
    cache: usize,
    connected: bool,
    bitmap: i32,
    float: u32,
    snapshot: Value,
    page: Page,
    docs: Vec<Document>,
    tab: usize,
    next: usize,
    settings: Value,
    info: Value,
    regs: Value,
    instructions: Vec<Value>,
    labels: Vec<Value>,
    mem: Vec<Value>,
    base: i32,
    pc: usize,
    top: usize,
    bank: usize,
    reg_top: usize,
    reg_filter: String,
    reg_mode: usize,
    dis_mode: usize,
    mem_mode: usize,
    help_top: usize,
    help_group: usize,
    help_filter: String,
    label_top: usize,
    project: Vec<PathBuf>,
    project_top: usize,
    project_rows: Vec<usize>,
    project_filter: String,
    filtering: bool,
    reveal_file: bool,
    active_project_index: Option<usize>,
    sidebar: bool,
    ops: BTreeSet<String>,
    args: String,
    speed: usize,
    zoom: i32,
    theme: usize,
    font: usize,
    smart: bool,
    autosave: bool,
    regs_visible: bool,
    console: bool,
    io: bool,
    ready: bool,
    assembled: bool,
    running: bool,
    busy: bool,
    done: bool,
    after: usize,
    muted: bool,
    status: String,
    query: String,
    request: Option<Value>,
    prompt: String,
    task: usize,
    param: Value,
    addr_bp: BTreeSet<i32>,
    source_path: PathBuf,
    rows: usize,
    cols: usize,
    reg_x: i32,
    split: i32,
    body_left: i32,
    scale: f32,
}
impl State {
    fn label_width(&self) -> i32 {
        if self.settings["labelWindowVisibility"] == true && self.reg_x >= 880 {
            (self.reg_x / 4).clamp(222, 274)
        } else {
            0
        }
    }

    // Keep full folder indices for clicks, even while the list is filtered or scrolled.
    fn filter_files(&mut self, query: String) {
        let needle = query.trim().to_lowercase();
        self.project_rows = self
            .project
            .iter()
            .enumerate()
            .filter(|(_, p)| needle.is_empty() || file_name(p).to_lowercase().contains(&needle))
            .map(|(i, _)| i)
            .collect();
        self.project_filter = query;
        self.project_top = 0;
        self.reveal_file = needle.is_empty();
    }

    fn position_files(&mut self, count: usize, active: Option<&Path>) {
        if self.reveal_file {
            self.reveal_file = false;
            self.active_project_index = active.and_then(|path| {
                self.project.iter().position(|p| p == path).or_else(|| {
                    let name = file_name(path).to_lowercase();
                    self.project
                        .iter()
                        .position(|p| file_name(p).to_lowercase() == name && same_file(p, path))
                })
            });
            if let Some(row) = self
                .project_rows
                .iter()
                .position(|&i| Some(i) == self.active_project_index)
            {
                if row < self.project_top || row >= self.project_top + count {
                    self.project_top = row.saturating_sub(count / 2);
                }
            }
        }
        self.project_top = self
            .project_top
            .min(self.project_rows.len().saturating_sub(count));
    }
}

// A Windows file picker can return different capitalization from read_dir.
// Resolve aliases when paths change and keep the selected row cached between paints.
fn same_file(a: &Path, b: &Path) -> bool {
    a == b || matches!((fs::canonicalize(a), fs::canonicalize(b)), (Ok(a), Ok(b)) if a == b)
}

pub struct Workspace {
    host: HWND,
    home: PathBuf,
    scratch: PathBuf,
    engine: engine::Engine,
    tx: shell::Output,
    logs: [Editor; 2],
    input: Editor,
    file_search: Editor,
    s: State,
}
impl Workspace {
    pub fn new(host: HWND, home: PathBuf, engine: engine::Engine, tx: shell::Output) -> Self {
        let scratch = env::temp_dir().join(format!(
            "MARS_Scratch_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap_or_default()
                .as_nanos()
        ));
        let cfg: Value = fs::read(prefs())
            .ok()
            .and_then(|v| serde_json::from_slice(&v).ok())
            .unwrap_or_default();
        let s = State {
            grid: 16,
            bitmap: 0x10008000,
            float: 42.0f32.to_bits(),
            status: "Starting engine".into(),
            theme: num(&cfg["theme"]).clamp(0, 6) as _,
            zoom: num(&cfg["zoom"]).clamp(-3, 10),
            smart: cfg["smart"] != false,
            autosave: cfg["auto"] == true,
            font: num(&cfg["font"]).clamp(0, 2) as _,
            console: true,
            regs_visible: true,
            speed: 9,
            base: 0x10010000,
            ..Default::default()
        };
        let mut app = Self {
            host,
            home,
            scratch,
            engine,
            tx,
            s,
            logs: [Editor::new(host, 10), Editor::new(host, 11)],
            input: Editor::new(host, 1000),
            file_search: Editor::new(host, 1001),
        };
        app.s.init_settings(&cfg);
        app.restore(&cfg);
        for path in env::args_os().skip(1) {
            app.open(path.into())
        }
        if app.s.docs.is_empty() {
            app.example(0);
            if app.s.first {
                app.s.page = Page::Tour;
                app.s.tour = 42;
            }
        }
        app.apply_style();
        if app.s.flag("tips") {
            app.log("F3 Assemble    F5 Run    F7 Step    F8 Backstep    F1 Reference\n");
        }
        app
    }
    fn apply_style(&mut self) {
        let s = &self.s;
        // Windows 11 can extend the menu surface into the system caption.
        // Older DWM versions keep the native dark title bar.
        let caption = s.color("surface").swap_bytes() >> 8;
        unsafe {
            DwmSetWindowAttribute(
                self.host,
                DWMWA_CAPTION_COLOR as u32,
                &caption as *const _ as _,
                4,
            );
        }
        let font = s.options["typeface"].as_str().unwrap_or(FONTS[s.font]);
        let color = |key: &str| s.color(key);
        for doc in &s.docs {
            let e = doc.edit;
            e.style((12 + s.zoom) as _, true, font, color);
            e.line_numbers(s.flag("numbers"));
            e.send(SCI_SETCARETLINEVISIBLE, s.flag("current") as _, 0);
            e.send(SCI_SETTABWIDTH, s.tabsize(), 0);
            e.send(
                SCI_SETCARETSTYLE,
                if num(&s.options["cursor"]) == 2 { 2 } else { 1 },
                0,
            );
            e.send(
                SCI_SETCARETWIDTH,
                if num(&s.options["cursor"]) == 1 { 3 } else { 2 },
                0,
            );
            e.send(
                SCI_SETCARETPERIOD,
                if num(&s.options["blink"]) == 0 {
                    530
                } else {
                    0
                },
                0,
            );
            effects::configure(e, s);
        }
        for ed in self.logs.into_iter().chain([self.input]) {
            ed.style((11 + s.zoom) as _, false, font, color);
        }
        self.file_search.style(10, false, "Segoe UI", color);
        self.file_search.send(SCI_SETMARGINLEFT, 0, 0);
        self.file_search.send(SCI_SETMARGINRIGHT, 0, 0);
        self.file_search.send(SCI_SETWRAPMODE, 0, 0);
        self.analyze(false);
    }
    fn ed(&self) -> Editor {
        self.s.docs[self.s.tab].edit
    }
    fn log(&self, msg: &str) {
        self.logs[0].output(msg)
    }
    fn error(&mut self, msg: &str) {
        self.s.status = "Check messages".into();
        self.s.console = true;
        self.s.io = false;
        self.log(&format!("{msg}\n"));
    }
    fn mark_symbols(&mut self) {
        let ed = self.ed();
        let len = ed.get(SCI_GETLENGTH);
        let pos = ed.get(SCI_GETCURRENTPOS);
        let key = Some((ed.0 as usize, pos));
        if self.s.caret == key {
            return;
        }
        self.s.caret = key;
        ed.send(SCI_SETINDICATORCURRENT, 9, 0);
        ed.send(SCI_INDICATORCLEARRANGE, 0, len);
        if self.s.flag("symbols") && len < 300_000 {
            let text = ed.value();
            let a = source::scan(&text, &self.s.ops);
            for (p, n) in source::matches_at(&text, pos, &a.styles) {
                ed.send(SCI_INDICATORFILLRANGE, p, n);
            }
        }
    }
    fn analyze(&mut self, complete: bool) {
        self.s.caret = None;
        if !complete {
            self.ed().line_numbers(self.s.flag("numbers"));
        }
        if complete && self.ed().get(SCI_GETLENGTH) > 300_000 {
            return;
        }
        self.s.docs[self.s.tab].warnings = self.ed().analyze(
            &self.s.ops,
            self.s.smart,
            complete && self.s.flag("complete"),
            num(&self.s.options["prefix"]).max(1) as usize,
        );
    }
    fn invalidate(&mut self) {
        self.s.assembled = false;
        self.s.done = false;
        self.s.after = 0;
        self.s.addr_bp.clear();
        self.s.instructions.clear();
        self.s.labels.clear();
        self.s.mem.clear();
        self.ed().send(SCI_MARKERDELETEALL, 1, 0);
        if self.s.ready {
            self.s.status = "Ready".into();
        }
    }
    fn switch(&mut self, index: usize) {
        if index >= self.s.docs.len() || self.s.running || self.s.busy {
            return;
        }
        self.s.page = Page::Edit;
        self.s.reveal_file = true;
        self.s.filtering = false;
        if self.s.tab != index {
            self.s.tab = index;
            self.invalidate();
            self.analyze(false);
        }
        unsafe {
            SetFocus(self.ed().0);
        }
    }
    fn new_doc(&mut self, path: Option<PathBuf>, name: String, body: &str) {
        if self.s.running || self.s.busy {
            return;
        }
        self.s.next += 1;
        let ed = Editor::new(self.host, 1001 + self.s.next);
        let bom = body.starts_with('\u{feff}');
        let src = body.strip_prefix('\u{feff}').unwrap_or(body);
        ed.load(src);
        self.s.docs.push(Document {
            noticed: String::new(),
            path,
            name,
            edit: ed,
            saved: src.into(),
            bom,
            warnings: vec![],
        });
        self.switch(self.s.docs.len() - 1);
        self.apply_style();
    }
    fn example(&mut self, n: usize) {
        if n == 5 {
            self.s.grid = 64;
        } else if n == 3 {
            self.s.grid = 16;
        }
        let (name, src) = EXAMPLES[n];
        self.new_doc(None, name.into(), src);
    }
    fn document_index(&self, path: &Path) -> Option<usize> {
        self.s
            .docs
            .iter()
            .position(|d| d.path.as_ref().is_some_and(|p| same_file(p, path)))
    }
    fn open(&mut self, path: PathBuf) {
        let path = std::path::absolute(&path).unwrap_or(path);
        if let Some(n) = self.document_index(&path) {
            self.switch(n);
            return;
        }
        if path.is_dir() {
            self.folder(&path);
            return;
        }
        match fs::read_to_string(&path) {
            Ok(s) if !s.contains('\0') => {
                self.record(&path);
                let name = file_name(&path);
                self.new_doc(Some(path), name, &s);
                if self.s.settings["assembleOnOpen"] == true {
                    self.command(ASSEMBLE);
                }
            }
            _ => {
                alert(
                    self.host,
                    &format!("Could not read {} as UTF-8 source.", path.display()),
                    MB_ICONERROR,
                );
            }
        }
    }
    fn folder(&mut self, p: &Path) {
        self.s.folder = Some(p.to_owned());
        self.s.project_filter.clear();
        self.s.filtering = false;
        self.refresh_project();
        self.s.sidebar = true;
        self.s.page = Page::Edit;
    }
    fn refresh_project(&mut self) {
        let Some(folder) = &self.s.folder else { return };
        let entries = match fs::read_dir(folder) {
            Ok(entries) => entries,
            Err(err) => {
                self.error(&format!("Cannot read {}. {err}", folder.display()));
                self.s.project.clear();
                self.s.filter_files(String::new());
                return;
            }
        };
        self.s.project = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| {
                p.is_file()
                    && matches!(
                        p.extension()
                            .unwrap_or_default()
                            .to_string_lossy()
                            .to_lowercase()
                            .as_str(),
                        "asm" | "s" | "mips" | "inc"
                    )
            })
            .collect();
        self.s
            .project
            .sort_by_cached_key(|p| file_name(p).to_lowercase());
        self.s.filter_files(self.s.project_filter.clone());
        self.s.reveal_file = true;
    }
    fn pick(&self, save: bool, name: &str, dump: bool) -> Option<PathBuf> {
        let mut buf = vec![0u16; 32768];
        let n = wide(name);
        buf[..n.len()].copy_from_slice(&n);
        let filter = wide(if dump {
            "All files\0*.*\0"
        } else {
            "MIPS source\0*.asm;*.s;*.mips;*.inc\0All files\0*.*\0"
        });
        let mut ofn = OPENFILENAMEW {
            lStructSize: std::mem::size_of::<OPENFILENAMEW>() as _,
            hwndOwner: self.host,
            lpstrFile: buf.as_mut_ptr(),
            nMaxFile: buf.len() as _,
            lpstrFilter: filter.as_ptr(),
            lpstrDefExt: if dump { null() } else { w!("asm") },
            Flags: OFN_EXPLORER
                | OFN_NOCHANGEDIR
                | OFN_PATHMUSTEXIST
                | if save {
                    OFN_OVERWRITEPROMPT
                } else {
                    OFN_FILEMUSTEXIST
                },
            ..Default::default()
        };
        let ok = unsafe {
            if save {
                GetSaveFileNameW(&mut ofn)
            } else {
                GetOpenFileNameW(&mut ofn)
            }
        };
        (ok != 0).then(|| {
            PathBuf::from(String::from_utf16_lossy(
                &buf[..buf.iter().position(|v| *v == 0).unwrap()],
            ))
        })
    }
    fn save(&mut self, i: usize, as_new: bool) -> bool {
        let d = &self.s.docs[i];
        let path = if as_new || d.path.is_none() {
            let Some(p) = self.pick(true, &d.name, false) else {
                return false;
            };
            p
        } else {
            d.path.clone().unwrap()
        };
        if self
            .s
            .docs
            .iter()
            .enumerate()
            .any(|(idx, d)| idx != i && d.path.as_ref().is_some_and(|p| same_file(p, &path)))
        {
            alert(
                self.host,
                "That file is already open in another tab.",
                MB_ICONWARNING,
            );
            return false;
        }
        if d.path.as_ref().is_some_and(|p| same_file(p, &path))
            && fs::read_to_string(&path)
                .ok()
                .as_deref()
                .map(|s| s.strip_prefix('\u{feff}').unwrap_or(s))
                != Some(&d.saved)
            && alert(
                self.host,
                "The file changed on disk. Overwrite it with this tab?",
                MB_YESNO | MB_DEFBUTTON2 | MB_ICONWARNING,
            ) != IDYES
        {
            return false;
        }
        let text = d.edit.value();
        let tmp = path.with_file_name(format!(".mars-{}-{}.tmp", std::process::id(), i));
        let result = (|| -> std::io::Result<()> {
            let mut f = fs::OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&tmp)?;
            if d.bom {
                f.write_all(b"\xef\xbb\xbf")?;
            }
            f.write_all(text.as_bytes())?;
            f.sync_all()?;
            drop(f);
            fs::rename(&tmp, &path)
        })();
        if let Err(e) = result {
            alert(
                self.host,
                &format!("Could not save {}.\n{e}", path.display()),
                MB_ICONERROR,
            );
            return false;
        }
        let renamed = d.path.as_ref() != Some(&path);
        let d = &mut self.s.docs[i];
        d.saved = text;
        d.name = file_name(&path);
        d.path = Some(path.clone());
        d.edit.get(SCI_SETSAVEPOINT);
        self.record(&path);
        if let (Some(folder), Some(parent)) = (&self.s.folder, path.parent()) {
            if !self.s.project.contains(&path) && same_file(folder, parent) {
                self.refresh_project();
            }
        }
        if i == self.s.tab && renamed {
            self.s.reveal_file = true;
        }
        self.prefs();
        true
    }
    fn confirm(&mut self, i: usize) -> bool {
        let d = &self.s.docs[i];
        if !d.dirty() {
            return true;
        }
        match alert(
            self.host,
            &format!("Save changes to {}?", d.name),
            MB_YESNOCANCEL | MB_ICONQUESTION,
        ) {
            IDYES => self.save(i, false),
            IDNO => true,
            _ => false,
        }
    }
    fn close(&mut self) {
        if self.s.running || self.s.busy || !self.confirm(self.s.tab) {
            return;
        }
        let d = self.s.docs.remove(self.s.tab);
        unsafe {
            DestroyWindow(d.edit.0);
        }
        let next = self.s.tab.min(self.s.docs.len().saturating_sub(1));
        self.s.tab = next;
        if self.s.docs.is_empty() {
            self.new_doc(None, "Untitled.asm".into(), "");
        }
        self.invalidate();
        self.switch(next);
        self.analyze(false);
    }
    fn ask(&mut self, task: usize, label: &str, default: &str) {
        self.s.filtering = false;
        self.s.task = task;
        self.s.prompt = label.into();
        self.input.load(default);
        self.input.get(SCI_SELECTALL);
        self.s.console = true;
    }
    fn resize(&self, ed: Editor, rect: [i32; 4], show: bool) {
        unsafe {
            if !show {
                if IsWindowVisible(ed.0) != 0 {
                    ShowWindow(ed.0, SW_HIDE);
                }
                return;
            }
            let [x, y, w, h] = rect.map(|v| (v as f32 * self.s.scale).round() as i32);
            let mut cur = RECT::default();
            GetWindowRect(ed.0, &mut cur);
            let mut p = POINT {
                x: cur.left,
                y: cur.top,
            };
            ScreenToClient(self.host, &mut p);
            if IsWindowVisible(ed.0) == 0
                || (p.x, p.y, cur.right - cur.left, cur.bottom - cur.top) != (x, y, w, h)
            {
                SetWindowPos(ed.0, HWND_TOP, x, y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
            }
        }
    }
}
impl Drop for Workspace {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.scratch);
    }
}
impl Workspace {
    pub fn event(&mut self, msg: u32, w: usize, l: isize) -> bool {
        let ed = self.ed();
        match msg {
            ACTION => {
                self.command(w);
                if w == EXIT {
                    return false;
                }
            }
            ENGINE => {
                let mut changed = false;
                for _ in 0..32 {
                    let Ok(v) = self.engine.incoming.try_recv() else {
                        break;
                    };
                    if v["ok"] == false {
                        if matches!(
                            strv(&v["id"]),
                            "assemble" | "run" | "reset" | "step" | "backstep"
                        ) {
                            self.s.running = false;
                            self.s.busy = false;
                            self.s.after = 0;
                            ed.send(SCI_SETREADONLY, 0, 0);
                        }
                        self.error(strv(&v["error"]));
                        changed = true;
                    } else {
                        changed |= self.receive(v);
                    }
                }
                if !changed {
                    return false;
                }
            }
            EDITED if w == self.file_search.0 as usize => {
                if !self.s.filtering {
                    return false;
                }
                let text = self.file_search.value();
                let line = text.lines().next().unwrap_or_default();
                if line != text {
                    self.file_search.load(line);
                }
                self.s.filter_files(line.into());
            }
            EDITED if w == self.input.0 as usize => return self.s.task != 0,
            EDITED if w == ed.0 as usize => {
                if ed.get(SCI_GETMODIFY) != 0 && !self.s.busy && !self.s.running {
                    self.invalidate();
                }
                unsafe {
                    SetTimer(self.host, 1, 70, None);
                    if self.s.autosave {
                        SetTimer(self.host, 2, 850, None);
                    }
                }
            }
            MARGIN if w == ed.0 as usize => ed.toggle(ed.send(SCI_LINEFROMPOSITION, l as _, 0)),
            TYPED if w == ed.0 as usize => {
                if l == 10 && self.s.flag("indent") {
                    ed.indent();
                }
                if char::from_u32(l as _).is_some_and(source::token) {
                    self.analyze(true);
                }
            }
            REFRESH => {
                if w == 1 {
                    self.apply_style()
                } else if w == 2 {
                    self.reload(false)
                } else if self.s.page == Page::Edit
                    && self.s.caret != Some((ed.0 as usize, ed.get(SCI_GETCURRENTPOS)))
                {
                    unsafe {
                        SetTimer(self.host, 3, 115, None);
                    }
                }
            }
            _ => return false,
        }
        true
    }
    pub fn intercept(&mut self, m: &MSG) -> bool {
        unsafe {
            if m.hwnd == self.host && m.message == WM_TIMER && m.wParam == 3 {
                KillTimer(self.host, 3);
                self.mark_symbols();
                return false;
            }
            if m.hwnd == self.host && m.message == WM_TIMER && (1..=2).contains(&m.wParam) {
                KillTimer(self.host, m.wParam);
                if m.wParam == 1 {
                    self.analyze(false);
                } else if self.s.autosave {
                    for i in 0..self.s.docs.len() {
                        if self.s.docs[i].path.is_some() && self.s.docs[i].dirty() {
                            self.save(i, false);
                        }
                    }
                }
                return true;
            }
            if m.hwnd == self.host && m.message == WM_DROPFILES {
                let drop = m.wParam as HDROP;
                for i in 0..DragQueryFileW(drop, u32::MAX, null_mut(), 0) {
                    let mut buf = vec![0; 32768];
                    let n = DragQueryFileW(drop, i, buf.as_mut_ptr(), 32768);
                    self.open(String::from_utf16_lossy(&buf[..n as usize]).into());
                }
                DragFinish(drop);
                return true;
            }
            if self.s.filtering
                && m.hwnd != self.file_search.0
                && matches!(m.message, WM_LBUTTONDOWN | WM_RBUTTONDOWN)
            {
                self.s.filtering = false;
                PostMessageW(self.host, REFRESH, 0, 0);
            }
            if m.message == WM_MOUSEWHEEL {
                let mut p = m.pt;
                ScreenToClient(self.host, &mut p);
                let (x, y) = (
                    (p.x as f32 / self.s.scale) as i32,
                    (p.y as f32 / self.s.scale) as i32,
                );
                let delta = if (m.wParam >> 16) as i16 > 0 { -3 } else { 3 };
                let s = &mut self.s;
                if GetKeyState(VK_CONTROL as _) < 0 {
                    self.command(if delta < 0 { 46 } else { 47 });
                    return true;
                }
                if x >= s.reg_x {
                    s.reg_top = s.reg_top.saturating_add_signed(delta);
                } else if s.page == Page::Reference {
                    s.help_top = s.help_top.saturating_add_signed(delta);
                } else if s.page == Page::Edit && x < s.body_left {
                    s.project_top = s.project_top.saturating_add_signed(delta);
                } else if s.page == Page::Execute && y < s.split {
                    if x >= s.reg_x - s.label_width() {
                        s.label_top = s.label_top.saturating_add_signed(delta);
                    } else {
                        s.top = s.top.saturating_add_signed(delta);
                    }
                } else if s.page == Page::Execute && m.hwnd != self.logs[s.io as usize].0 {
                    s.base = s.base.wrapping_add(s.cols as i32 * 4 * delta as i32);
                    self.memory();
                } else {
                    return false;
                }
                return true;
            }
            if m.message != WM_KEYDOWN {
                return false;
            }
            let ctrl = GetKeyState(VK_CONTROL as _) < 0;
            let shift = GetKeyState(VK_SHIFT as _) < 0;
            let key = m.wParam as u16;
            if self.s.filtering {
                match key {
                    VK_ESCAPE => self.command(CLEAR_FILES),
                    VK_RETURN => {
                        if let Some(&index) = self.s.project_rows.first() {
                            self.command(PROJECT_FILE + index);
                        }
                    }
                    VK_TAB => self.s.filtering = false,
                    _ => return false,
                }
                return true;
            }
            if self.s.task != 0 {
                if key == VK_RETURN || key == VK_ESCAPE {
                    self.command(if key == VK_RETURN { 91 } else { 92 });
                    return true;
                }
                return false;
            }
            if key == VK_TAB && self.ed().get(SCI_AUTOCACTIVE) != 0 {
                self.ed().get(SCI_AUTOCCOMPLETE);
                return true;
            }
            let cmd = match key {
                VK_F1 => 52,
                VK_F3 => 30,
                VK_F5 => 31,
                VK_F6 => 37,
                VK_F7 => 32,
                VK_F8 => 33,
                VK_F9 => 34,
                VK_F11 => 35,
                VK_F12 => 36,
                VK_ESCAPE if self.s.page != Page::Edit => 40,
                _ if ctrl => match key {
                    VK_N if shift => 80,
                    VK_N => 10,
                    VK_P => 19,
                    VK_OEM_4 => 116,
                    VK_OEM_6 => 117,
                    VK_O if shift => 12,
                    VK_O => 11,
                    VK_S if shift => 14,
                    VK_S => 13,
                    VK_W => 17,
                    VK_D => 18,
                    VK_F if shift => 24,
                    VK_F => 20,
                    VK_G if shift => 28,
                    VK_G => 21,
                    VK_T => 39,
                    VK_H => 22,
                    VK_L => 23,
                    VK_OEM_2 => 25,
                    VK_B => 30,
                    VK_R if shift => 36,
                    VK_R => 31,
                    VK_K => 38,
                    VK_1 => 40,
                    VK_2 => 41,
                    VK_I => 42,
                    VK_J => 43,
                    VK_OEM_COMMA => 45,
                    VK_OEM_PLUS | VK_ADD => 46,
                    VK_OEM_MINUS | VK_SUBTRACT => 47,
                    VK_0 => 48,
                    VK_OEM_PERIOD => 71,
                    VK_TAB if shift => {
                        SELECT_TAB + (self.s.tab + self.s.docs.len() - 1) % self.s.docs.len()
                    }
                    VK_TAB => SELECT_TAB + (self.s.tab + 1) % self.s.docs.len(),
                    _ => return false,
                },
                _ => return false,
            };
            self.command(cmd);
            true
        }
    }
}

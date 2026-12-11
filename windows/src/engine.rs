use super::*;
use std::{
    io::{BufRead, BufReader, Write},
    os::windows::process::CommandExt,
    process::{Child, Command, Stdio},
    sync::mpsc,
    thread,
};

pub struct Engine {
    tx: mpsc::Sender<Value>,
    pub incoming: mpsc::Receiver<Value>,
    process: Child,
}
impl Engine {
    pub fn start(window: HWND, home: &Path) -> std::io::Result<Self> {
        let mut process = Command::new(home.join("runtime/bin/java.exe"))
            .creation_flags(0x08000000)
            .current_dir(home)
            .args(["-Dfile.encoding=UTF-8", "-jar", "mars-backend.jar"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()?;
        let mut input = process.stdin.take().unwrap();
        let output = process.stdout.take().unwrap();
        let hwnd = window as usize;
        let (tx, rx) = mpsc::channel::<Value>();
        thread::spawn(move || {
            for req in rx {
                if writeln!(input, "{req}").is_err() {
                    break;
                }
            }
        });
        let (send, incoming) = mpsc::sync_channel(128);
        thread::spawn(move || {
            for line in BufReader::new(output).lines().map_while(Result::ok) {
                let Ok(item) = serde_json::from_str::<Value>(&line) else {
                    continue;
                };
                if send.send(item).is_err() {
                    return;
                }
                unsafe {
                    PostMessageW(hwnd as HWND, ENGINE, 0, 0);
                }
            }
            let _ = send.send(json!({"event":"disconnected"}));
            unsafe {
                PostMessageW(hwnd as HWND, ENGINE, 0, 0);
            }
        });
        Ok(Self {
            tx,
            incoming,
            process,
        })
    }
    // Calls of the same type are consumed in bridge order. Run events are
    // independent of the immediate acknowledgement, including for short runs.
    pub fn call(&self, method: &str, params: Value) {
        let _ = self
            .tx
            .send(json!({"id":method,"method":method,"params":params}));
    }
}
impl Drop for Engine {
    fn drop(&mut self) {
        self.call("shutdown", json!({}));
        for _ in 0..30 {
            if let Ok(Some(_)) = self.process.try_wait() {
                return;
            }
            thread::sleep(std::time::Duration::from_millis(10));
        }
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

use super::*;
impl Workspace {
    pub(super) fn snapshot(&self) {
        self.engine.call("get_tool_snapshot",json!({"includeBitmap":self.s.tool==0,"includeMemVis":self.s.tool==1,"bitmapBase":self.s.bitmap,"bitmapWords":self.s.grid*self.s.grid}));
    }
    pub(super) fn tools(&mut self, id: usize) {
        match id {
            800..=803 => {
                self.s.page = Page::Hardware;
                self.s.tool = id - 800;
                if !self.s.connected {
                    self.tools(804);
                }
                self.snapshot();
            }
            804 => {
                self.s.connected = !self.s.connected;
                let on = self.s.connected;
                self.engine.call("configure_tools",json!({"digitalLabEnabled":on,"mmioDisplayEnabled":on,"bitmapEnabled":on,"bitmapBase":self.s.bitmap,"bitmapWords":self.s.grid*self.s.grid}));
                self.snapshot();
            }
            805 => self.ask(id, "Bitmap base", &word(self.s.bitmap, true)),
            806 => self.ask(id, "Send to MMIO", ""),
            807 => {
                self.engine.call("clear_mmio_display", json!({}));
                self.snapshot();
            }
            808 => self.ask(
                id,
                "Float or hex bits",
                &format!("{:?}", f32::from_bits(self.s.float)),
            ),
            809 => self.snapshot(),
            810..=825 => {
                self.engine
                    .call("digital_lab_key", json!({"keyIndex":id-810}));
                self.snapshot();
            }
            830..=861 => self.s.float ^= 1 << (861 - id),
            880..=883 => {
                self.s.grid = [8, 16, 32, 64][id - 880];
                self.snapshot();
            }
            884 => self.ask(
                884,
                "Map base address",
                &word(num(&self.s.snapshot["memVisBase"]), true),
            ),
            885 => {
                self.engine.call("reset_tools", json!({"scope":"memVis"}));
                self.snapshot();
            }
            886 => {
                self.engine.call("reset_tools", json!({"scope":"cache"}));
                self.snapshot();
            }
            887..=890 => {
                self.s.options["blocks"] = json!(([8, 16, 32, 64][id - 887]));
                self.engine.call(
                    "configure_tools",
                    json!({"cacheNumBlocks":([8,16,32,64][id-887])}),
                );
                self.snapshot();
            }
            891..=894 => {
                self.s.options["words"] = json!(([1, 2, 4, 8][id - 891]));
                self.engine.call(
                    "configure_tools",
                    json!({"cacheBlockSizeWords":([1,2,4,8][id-891])}),
                );
                self.snapshot();
            }
            895 | 896 => {
                self.s.options["replacement"] = json!(id - 895);
                self.engine
                    .call("configure_tools", json!({"cacheReplacement":id-895}));
                self.snapshot();
            }
            870..=872 => {
                self.s.cache = id - 870;
                self.engine.call(
                    "configure_tools",
                    json!({"cachePlacement":self.s.cache,"cacheSetSize":4}),
                );
                self.snapshot();
            }
            _ => {}
        }
    }
}

package mars.bridge;

import mars.*;
import mars.assembler.*;
import mars.mips.dump.*;
import mars.mips.hardware.*;
import mars.mips.instructions.*;
import mars.simulator.*;
import mars.tools.MarsTool;
import mars.util.*;

import javax.swing.SwingUtilities;
import java.io.*;
import java.lang.reflect.Modifier;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * JSON-Line RPC Bridge for the native macOS MARS MIPS IDE.
 * Wraps the real MARS 4.5 Java backend with 100% assembler, simulator, syscall,
 * memory configuration, dump format, and MarsTool compatibility.
 */
public class MarsBridge {

    private final BufferedReader rpcIn;
    private final PrintWriter rpcOut;
    private final Object writeLock = new Object();

    // Assembly / execution state
    private volatile ArrayList lastProgramsToAssemble = null;
    private volatile boolean lastExtendedEnabled = true;
    private volatile boolean lastWarningsAreErrors = false;
    private volatile String lastLeadFile = null;
    private volatile String lastProgramArgs = "";
    private volatile boolean assembled = false;
    private volatile boolean started = false;
    private volatile boolean resetState = true;

    // Background execution
    private final ExecutorService simExecutor = Executors.newSingleThreadExecutor(new ThreadFactory() {
        public Thread newThread(Runnable r) {
            Thread t = new Thread(r, "MarsBridge-Sim");
            t.setDaemon(true);
            return t;
        }
    });
    private final AtomicBoolean running = new AtomicBoolean(false);
    private volatile boolean stopRequested = false;
    private volatile boolean pauseRequested = false;
    private volatile double runSpeed = 40.0; // 40.0 == unlimited
    private volatile int lastExecutedPC = -1;
    private volatile Integer lastWrittenDataAddr = null;

    // Live hardware/tool telemetry
    private final ToolTelemetry telemetry = new ToolTelemetry();

    // Track register snapshots for change highlighting
    private int[] prevGpr = new int[35]; // 0..31 + pc(32) + hi(33) + lo(34)
    private int[] prevCp0 = new int[4];
    private int[] prevCp1 = new int[32];

    public MarsBridge(InputStream rawIn, OutputStream rawOut) {
        this.rpcIn = new BufferedReader(new InputStreamReader(rawIn, StandardCharsets.UTF_8));
        this.rpcOut = new PrintWriter(new BufferedWriter(new OutputStreamWriter(rawOut, StandardCharsets.UTF_8)), true);
    }

    public static void main(String[] args) throws Exception {
        // Hide Java Dock icon on macOS while keeping AWT available for optional classic MarsTools & MIDI
        System.setProperty("apple.awt.UIElement", "true");

        final InputStream rawIn = System.in;
        final PrintStream rawOut = System.out;

        // Redirect System.out so stray prints inside MARS never corrupt our JSON-line protocol
        System.setOut(new PrintStream(new OutputStream() {
            private final ByteArrayOutputStream buf = new ByteArrayOutputStream();
            public void write(int b) {
                if (b == '\n') {
                    flush();
                } else {
                    buf.write(b);
                }
            }
            public void flush() {
                if (buf.size() > 0) {
                    String s = new String(buf.toByteArray(), StandardCharsets.UTF_8);
                    buf.reset();
                    if (BridgeIO.isActive()) {
                        BridgeIO.emitMarsMessage(s + "\n");
                    }
                }
            }
        }, true, "UTF-8"));

        MarsBridge bridge = new MarsBridge(rawIn, rawOut);
        bridge.start();
    }

    private void emit(Map<String, Object> obj) {
        String line = JsonCodec.stringify(obj);
        synchronized (writeLock) {
            rpcOut.println(line);
            rpcOut.flush();
        }
    }

    private void sendResponse(Object id, boolean ok, Object result, String error) {
        Map<String, Object> resp = new LinkedHashMap<String, Object>();
        resp.put("id", id);
        resp.put("ok", ok);
        if (ok) {
            resp.put("result", result);
        } else {
            resp.put("error", error != null ? error : "Unknown error");
        }
        emit(resp);
    }

    public void start() throws Exception {
        BridgeIO.activate(new BridgeIO.EventSink() {
            public void emit(Map<String, Object> event) {
                MarsBridge.this.emit(event);
            }
        });

        Globals.initialize(true);
        MemoryConfigurations.buildConfigurationCollection();
        snapshotRegistersBaseline();
        telemetry.attachMemoryObserver();

        Map<String, Object> ready = new LinkedHashMap<String, Object>();
        ready.put("event", "ready");
        ready.put("version", Globals.version);
        emit(ready);

        String line;
        while ((line = rpcIn.readLine()) != null) {
            line = line.trim();
            if (line.isEmpty()) continue;
            Object id = null;
            try {
                Map<String, Object> req = JsonCodec.parseObject(line);
                id = req.get("id");
                String method = str(req.get("method"), "");
                @SuppressWarnings("unchecked")
                Map<String, Object> params = req.get("params") instanceof Map
                    ? (Map<String, Object>) req.get("params")
                    : Collections.<String, Object>emptyMap();

                Object result = dispatch(method, params);
                sendResponse(id, true, result, null);
            } catch (Throwable t) {
                sendResponse(id, false, null, t.getMessage() != null ? t.getMessage() : t.toString());
            }
        }
        System.exit(0);
    }

    private Object dispatch(String method, Map<String, Object> params) throws Exception {
        if ("init".equals(method)) {
            return handleInit();
        } else if ("get_settings".equals(method)) {
            return buildSettingsMap();
        } else if ("update_settings".equals(method)) {
            return handleUpdateSettings(params);
        } else if ("assemble".equals(method)) {
            return handleAssemble(params);
        } else if ("step".equals(method)) {
            return handleStep(params);
        } else if ("backstep".equals(method)) {
            return handleBackstep();
        } else if ("run".equals(method)) {
            return handleRun(params);
        } else if ("pause".equals(method)) {
            return handlePause();
        } else if ("stop".equals(method)) {
            return handleStop();
        } else if ("reset".equals(method)) {
            return handleReset(params);
        } else if ("set_speed".equals(method)) {
            runSpeed = numDouble(params.get("speed"), 40.0);
            return mapOf("speed", runSpeed);
        } else if ("get_state".equals(method)) {
            return buildFullExecutionState(null, null, null, null);
        } else if ("get_text_segment".equals(method)) {
            return mapOf("textSegment", buildTextSegmentList());
        } else if ("get_memory".equals(method)) {
            int start = numInt(params.get("startAddress"), Memory.dataBaseAddress);
            int count = Math.max(1, Math.min(4096, numInt(params.get("wordCount"), 128)));
            return readMemoryChunk(start, count);
        } else if ("set_memory_word".equals(method)) {
            return handleSetMemoryWord(params);
        } else if ("set_register".equals(method)) {
            return handleSetRegister(params);
        } else if ("dump_memory".equals(method)) {
            return handleDumpMemory(params);
        } else if ("get_dump_info".equals(method)) {
            return buildDumpInfo();
        } else if ("input_response".equals(method)) {
            int reqId = numInt(params.get("requestId"), -1);
            String val = params.get("value") != null ? String.valueOf(params.get("value")) : null;
            boolean cancelled = bool(params.get("cancelled"), false);
            int btn = numInt(params.get("buttonIndex"), 0);
            BridgeIO.resolveRequest(reqId, val, cancelled, btn);
            return mapOf("resolved", true);
        } else if ("configure_tools".equals(method)) {
            return telemetry.configure(params);
        } else if ("get_tool_snapshot".equals(method)) {
            return telemetry.buildSnapshot(params);
        } else if ("reset_tools".equals(method)) {
            telemetry.reset();
            return mapOf("reset", true);
        } else if ("mmio_key_press".equals(method)) {
            int ch = numInt(params.get("charCode"), 0);
            telemetry.injectKeyboardChar(ch);
            return mapOf("ok", true);
        } else if ("digital_lab_key".equals(method)) {
            int keyIndex = numInt(params.get("keyIndex"), -1);
            telemetry.pressDigitalLabKey(keyIndex);
            return mapOf("ok", true);
        } else if ("launch_classic_tool".equals(method)) {
            return handleLaunchClassicTool(str(params.get("className"), ""));
        } else if ("get_help_html".equals(method)) {
            return handleGetHelpHtml(str(params.get("filename"), "MarsHelpIntro.html"));
        } else if ("shutdown".equals(method)) {
            handleStop();
            new Thread(new Runnable() {
                public void run() {
                    try { Thread.sleep(50); } catch (InterruptedException ignored) {}
                    System.exit(0);
                }
            }).start();
            return mapOf("bye", true);
        }
        throw new IllegalArgumentException("Unknown method: " + method);
    }

    // -------------------------------------------------------------------------
    // INIT & METADATA
    // -------------------------------------------------------------------------

    private Map<String, Object> handleInit() {
        Map<String, Object> res = new LinkedHashMap<String, Object>();
        res.put("version", Globals.version);
        res.put("copyrightYears", Globals.copyrightYears);
        res.put("copyrightHolders", Globals.copyrightHolders);
        res.put("settings", buildSettingsMap());
        res.put("memoryConfigurations", buildMemoryConfigsList());
        res.put("currentMemoryConfig", buildCurrentMemoryConfigMap());
        res.put("dumpFormats", buildDumpFormatsList());
        res.put("basicInstructions", buildInstructionsList(true));
        res.put("extendedInstructions", buildInstructionsList(false));
        res.put("directives", buildDirectivesList());
        res.put("classicTools", buildClassicToolsList());
        return res;
    }

    private List<Map<String, Object>> buildMemoryConfigsList() {
        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        Iterator it = MemoryConfigurations.getConfigurationsIterator();
        while (it.hasNext()) {
            MemoryConfiguration cfg = (MemoryConfiguration) it.next();
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("id", cfg.getConfigurationIdentifier());
            m.put("name", cfg.getConfigurationName());
            String[] names = cfg.getConfigurationItemNames();
            int[] vals = cfg.getConfigurationItemValues();
            List<Map<String, Object>> items = new ArrayList<Map<String, Object>>();
            for (int i = 0; i < names.length && i < vals.length; i++) {
                Map<String, Object> item = new LinkedHashMap<String, Object>();
                item.put("name", names[i]);
                item.put("address", vals[i]);
                items.add(item);
            }
            m.put("items", items);
            list.add(m);
        }
        return list;
    }

    private Map<String, Object> buildCurrentMemoryConfigMap() {
        MemoryConfiguration cfg = MemoryConfigurations.getCurrentConfiguration();
        Map<String, Object> m = new LinkedHashMap<String, Object>();
        m.put("id", cfg.getConfigurationIdentifier());
        m.put("name", cfg.getConfigurationName());
        m.put("textBase", Memory.textBaseAddress);
        m.put("dataBase", Memory.dataBaseAddress);
        m.put("dataSegmentBase", Memory.dataSegmentBaseAddress);
        m.put("externBase", Memory.externBaseAddress);
        m.put("globalPointer", Memory.globalPointer);
        m.put("heapBase", Memory.heapBaseAddress);
        m.put("stackPointer", Memory.stackPointer);
        m.put("stackBase", Memory.stackBaseAddress);
        m.put("kernelTextBase", Memory.kernelTextBaseAddress);
        m.put("kernelDataBase", Memory.kernelDataBaseAddress);
        m.put("exceptionHandler", Memory.exceptionHandlerAddress);
        m.put("mmioBase", Memory.memoryMapBaseAddress);
        return m;
    }

    private List<Map<String, Object>> buildDumpFormatsList() {
        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        ArrayList formats = (new DumpFormatLoader()).loadDumpFormats();
        for (int i = 0; i < formats.size(); i++) {
            DumpFormat df = (DumpFormat) formats.get(i);
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("name", df.toString());
            m.put("commandDescriptor", df.getCommandDescriptor());
            m.put("description", df.getDescription());
            m.put("fileExtension", df.getFileExtension());
            list.add(m);
        }
        return list;
    }

    private List<Map<String, Object>> buildInstructionsList(boolean basicOnly) {
        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        ArrayList all = Globals.instructionSet.getInstructionList();
        for (int i = 0; i < all.size(); i++) {
            Instruction inst = (Instruction) all.get(i);
            boolean isBasic = (inst instanceof BasicInstruction);
            if (isBasic == basicOnly) {
                Map<String, Object> m = new LinkedHashMap<String, Object>();
                m.put("name", inst.getName());
                m.put("example", inst.getExampleFormat());
                m.put("description", inst.getDescription());
                list.add(m);
            }
        }
        return list;
    }

    private List<Map<String, Object>> buildDirectivesList() {
        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        ArrayList all = Directives.getDirectiveList();
        for (int i = 0; i < all.size(); i++) {
            Directives d = (Directives) all.get(i);
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("name", d.getName());
            m.put("description", d.getDescription());
            list.add(m);
        }
        return list;
    }

    private List<Map<String, Object>> buildClassicToolsList() {
        Map<String, String[]> knownMeta = new LinkedHashMap<String, String[]>();
        knownMeta.put("mars.tools.BHTSimulator", new String[]{"BHT Simulator", "Branch History Table prediction simulator"});
        knownMeta.put("mars.tools.BitmapDisplay", new String[]{"Bitmap Display (Classic)", "Classic Java Bitmap Display window"});
        knownMeta.put("mars.tools.CacheSimulator", new String[]{"Data Cache Simulator (Classic)", "Classic Java Data Cache Simulator window"});
        knownMeta.put("mars.tools.DigitalLabSim", new String[]{"Digital Lab Sim (Classic)", "Classic Java Digital Lab Sim window"});
        knownMeta.put("mars.tools.FloatRepresentation", new String[]{"Floating Point Representation (Classic)", "Classic IEEE 754 bit inspector"});
        knownMeta.put("mars.tools.InstructionCounter", new String[]{"Instruction Counter (Classic)", "Classic Instruction Counter window"});
        knownMeta.put("mars.tools.InstructionStatistics", new String[]{"Instruction Statistics (Classic)", "Classic Instruction Statistics window"});
        knownMeta.put("mars.tools.IntroToTools", new String[]{"Introduction to Tools", "Overview of MARS Tools architecture"});
        knownMeta.put("mars.tools.KeyboardAndDisplaySimulator", new String[]{"Keyboard & Display MMIO (Classic)", "Classic MMIO terminal window"});
        knownMeta.put("mars.tools.MarsBot", new String[]{"Mars Bot", "MMIO-controlled drawing robot simulator"});
        knownMeta.put("mars.tools.MemoryReferenceVisualization", new String[]{"Memory Reference Visualization (Classic)", "Classic memory heatmap"});
        knownMeta.put("mars.tools.MipsXray", new String[]{"MIPS X-Ray", "Interactive animated MIPS datapath visualization"});
        knownMeta.put("mars.tools.ScavengerHunt", new String[]{"ScavengerHunt", "Interactive MIPS programming game"});
        knownMeta.put("mars.tools.ScreenMagnifier", new String[]{"Screen Magnifier", "Classic screen magnifier utility"});

        Set<String> classNames = new LinkedHashSet<String>();
        try {
            ArrayList discovered = FilenameFinder.getFilenameList(
                MarsBridge.class.getClassLoader(), "mars/tools", "class"
            );
            if (discovered != null) {
                for (int i = 0; i < discovered.size(); i++) {
                    String fname = String.valueOf(discovered.get(i));
                    if (fname.equals("MarsTool.class") || fname.indexOf('$') >= 0 || !fname.endsWith(".class")) {
                        continue;
                    }
                    String base = fname.substring(0, fname.length() - 6).replace('/', '.');
                    if (!base.startsWith("mars.tools.")) {
                        base = "mars.tools." + base;
                    }
                    classNames.add(base);
                }
            }
        } catch (Throwable ignored) {}
        classNames.addAll(knownMeta.keySet());

        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        for (String clsName : classNames) {
            try {
                Class<?> cls = Class.forName(clsName);
                int mods = cls.getModifiers();
                if (!MarsTool.class.isAssignableFrom(cls) || Modifier.isAbstract(mods) || Modifier.isInterface(mods)) {
                    continue;
                }
                String displayName;
                String desc;
                String[] meta = knownMeta.get(clsName);
                if (meta != null) {
                    displayName = meta[0];
                    desc = meta[1];
                } else {
                    String fallback = cls.getSimpleName();
                    try {
                        MarsTool inst = (MarsTool) cls.newInstance();
                        if (inst.getName() != null && inst.getName().trim().length() > 0) {
                            fallback = inst.getName().trim();
                        }
                    } catch (Throwable ignored) {}
                    displayName = fallback;
                    desc = "Classic MARS Tool (" + cls.getSimpleName() + ")";
                }
                Map<String, Object> m = new LinkedHashMap<String, Object>();
                m.put("className", clsName);
                m.put("name", displayName);
                m.put("description", desc);
                list.add(m);
            } catch (Throwable ignored) {}
        }
        Collections.sort(list, new Comparator<Map<String, Object>>() {
            public int compare(Map<String, Object> a, Map<String, Object> b) {
                return String.valueOf(a.get("name")).compareToIgnoreCase(String.valueOf(b.get("name")));
            }
        });
        return list;
    }

    // -------------------------------------------------------------------------
    // SETTINGS
    // -------------------------------------------------------------------------

    private Map<String, Object> buildSettingsMap() {
        Settings s = Globals.getSettings();
        Map<String, Object> m = new LinkedHashMap<String, Object>();
        m.put("extendedAssembler", s.getBooleanSetting(Settings.EXTENDED_ASSEMBLER_ENABLED));
        m.put("assembleOnOpen", s.getBooleanSetting(Settings.ASSEMBLE_ON_OPEN_ENABLED));
        m.put("assembleAll", s.getBooleanSetting(Settings.ASSEMBLE_ALL_ENABLED));
        m.put("labelWindowVisibility", s.getBooleanSetting(Settings.LABEL_WINDOW_VISIBILITY));
        m.put("displayAddressesInHex", s.getBooleanSetting(Settings.DISPLAY_ADDRESSES_IN_HEX));
        m.put("displayValuesInHex", s.getBooleanSetting(Settings.DISPLAY_VALUES_IN_HEX));
        m.put("exceptionHandlerEnabled", s.getBooleanSetting(Settings.EXCEPTION_HANDLER_ENABLED));
        m.put("exceptionHandlerPath", s.getExceptionHandler() != null ? s.getExceptionHandler() : "");
        m.put("delayedBranching", s.getBooleanSetting(Settings.DELAYED_BRANCHING_ENABLED));
        m.put("warningsAreErrors", s.getBooleanSetting(Settings.WARNINGS_ARE_ERRORS));
        m.put("programArguments", s.getBooleanSetting(Settings.PROGRAM_ARGUMENTS));
        m.put("dataSegmentHighlighting", s.getBooleanSetting(Settings.DATA_SEGMENT_HIGHLIGHTING));
        m.put("registersHighlighting", s.getBooleanSetting(Settings.REGISTERS_HIGHLIGHTING));
        m.put("startAtMain", s.getBooleanSetting(Settings.START_AT_MAIN));
        m.put("popupSyscallInput", s.getBooleanSetting(Settings.POPUP_SYSCALL_INPUT));
        m.put("selfModifyingCode", s.getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED));
        m.put("memoryConfiguration", MemoryConfigurations.getCurrentConfiguration().getConfigurationIdentifier());
        return m;
    }

    private Map<String, Object> handleUpdateSettings(Map<String, Object> params) {
        Settings s = Globals.getSettings();
        boolean prevAddrHex = s.getBooleanSetting(Settings.DISPLAY_ADDRESSES_IN_HEX);
        boolean prevValHex = s.getBooleanSetting(Settings.DISPLAY_VALUES_IN_HEX);
        boolean prevDelayedBranching = s.getBooleanSetting(Settings.DELAYED_BRANCHING_ENABLED);
        String prevMemConfig = MemoryConfigurations.getCurrentConfiguration().getConfigurationIdentifier();

        setBoolIfPresent(s, params, "extendedAssembler", Settings.EXTENDED_ASSEMBLER_ENABLED);
        setBoolIfPresent(s, params, "assembleOnOpen", Settings.ASSEMBLE_ON_OPEN_ENABLED);
        setBoolIfPresent(s, params, "assembleAll", Settings.ASSEMBLE_ALL_ENABLED);
        setBoolIfPresent(s, params, "labelWindowVisibility", Settings.LABEL_WINDOW_VISIBILITY);
        setBoolIfPresent(s, params, "displayAddressesInHex", Settings.DISPLAY_ADDRESSES_IN_HEX);
        setBoolIfPresent(s, params, "displayValuesInHex", Settings.DISPLAY_VALUES_IN_HEX);
        setBoolIfPresent(s, params, "exceptionHandlerEnabled", Settings.EXCEPTION_HANDLER_ENABLED);
        setBoolIfPresent(s, params, "delayedBranching", Settings.DELAYED_BRANCHING_ENABLED);
        setBoolIfPresent(s, params, "warningsAreErrors", Settings.WARNINGS_ARE_ERRORS);
        setBoolIfPresent(s, params, "programArguments", Settings.PROGRAM_ARGUMENTS);
        setBoolIfPresent(s, params, "dataSegmentHighlighting", Settings.DATA_SEGMENT_HIGHLIGHTING);
        setBoolIfPresent(s, params, "registersHighlighting", Settings.REGISTERS_HIGHLIGHTING);
        setBoolIfPresent(s, params, "startAtMain", Settings.START_AT_MAIN);
        setBoolIfPresent(s, params, "popupSyscallInput", Settings.POPUP_SYSCALL_INPUT);
        setBoolIfPresent(s, params, "selfModifyingCode", Settings.SELF_MODIFYING_CODE_ENABLED);

        if (params.containsKey("exceptionHandlerPath")) {
            s.setExceptionHandler(str(params.get("exceptionHandlerPath"), ""));
        }

        boolean memConfigChanged = false;
        if (params.containsKey("memoryConfiguration")) {
            String cfgName = str(params.get("memoryConfiguration"), "Default");
            MemoryConfiguration cfg = MemoryConfigurations.getConfigurationByName(cfgName);
            if (cfg != null && !cfg.getConfigurationIdentifier().equals(prevMemConfig)) {
                if (running.get()) {
                    handleStop();
                    try { Thread.sleep(30); } catch (InterruptedException ignored) {}
                }
                s.setMemoryConfiguration(cfgName);
                MemoryConfigurations.setCurrentConfiguration(cfg);
                telemetry.reattachAfterMemoryReset();
                memConfigChanged = true;
            }
        }

        boolean delayedChanged = (s.getBooleanSetting(Settings.DELAYED_BRANCHING_ENABLED) != prevDelayedBranching);
        boolean hexFmtChanged = (s.getBooleanSetting(Settings.DISPLAY_ADDRESSES_IN_HEX) != prevAddrHex)
            || (s.getBooleanSetting(Settings.DISPLAY_VALUES_IN_HEX) != prevValHex);

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("settings", buildSettingsMap());
        out.put("currentMemoryConfig", buildCurrentMemoryConfigMap());

        if (memConfigChanged || (delayedChanged && assembled)) {
            boolean reassembled = false;
            if (assembled && lastProgramsToAssemble != null && Globals.program != null) {
                try {
                    if (running.get()) {
                        handleStop();
                        try { Thread.sleep(30); } catch (InterruptedException ignored) {}
                    }
                    Globals.program.assemble(lastProgramsToAssemble, lastExtendedEnabled, lastWarningsAreErrors);
                    RegisterFile.resetRegisters();
                    Coprocessor1.resetRegisters();
                    Coprocessor1.clearConditionFlags();
                    Coprocessor0.resetRegisters();
                    SystemIO.resetFiles();
                    clearDelayedBranch();
                    Simulator.externalInterruptingDevice = Simulator.NO_DEVICE;
                    resetState = true;
                    started = false;
                    lastExecutedPC = -1;
                    lastWrittenDataAddr = null;
                    telemetry.reset();
                    telemetry.reattachAfterMemoryReset();
                    snapshotRegistersBaseline();
                    reassembled = true;
                } catch (ProcessingException pe) {
                    assembled = false;
                }
            }
            if (!reassembled) {
                assembled = false;
                started = false;
                resetState = true;
                lastExecutedPC = -1;
                lastWrittenDataAddr = null;
                RegisterFile.resetRegisters();
                Coprocessor1.resetRegisters();
                Coprocessor1.clearConditionFlags();
                Coprocessor0.resetRegisters();
                clearDelayedBranch();
                telemetry.reset();
                telemetry.reattachAfterMemoryReset();
                snapshotRegistersBaseline();
            }
            out.put("textSegment", reassembled ? buildTextSegmentList() : Collections.emptyList());
            out.put("labels", reassembled ? buildLabelsList() : Collections.emptyList());
            out.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
        } else if (hexFmtChanged && assembled) {
            out.put("textSegment", buildTextSegmentList());
        }
        return out;
    }

    private void setBoolIfPresent(Settings s, Map<String, Object> params, String key, int id) {
        if (params.containsKey(key)) {
            s.setBooleanSetting(id, bool(params.get(key), false));
        }
    }

    // -------------------------------------------------------------------------
    // ASSEMBLE
    // -------------------------------------------------------------------------

    @SuppressWarnings("unchecked")
    private Map<String, Object> handleAssemble(Map<String, Object> params) {
        if (running.get()) {
            handleStop();
        }
        String filePath = str(params.get("filePath"), "");
        if (filePath.isEmpty()) {
            throw new IllegalArgumentException("filePath is required");
        }
        String programArgs = str(params.get("programArgs"), "");
        lastProgramArgs = programArgs;

        Settings s = Globals.getSettings();
        boolean extended = s.getBooleanSetting(Settings.EXTENDED_ASSEMBLER_ENABLED);
        boolean warningsAreErrors = s.getBooleanSetting(Settings.WARNINGS_ARE_ERRORS);
        boolean assembleAll = s.getBooleanSetting(Settings.ASSEMBLE_ALL_ENABLED);

        ArrayList filesToAssemble = new ArrayList();
        if (assembleAll) {
            File parent = new File(filePath).getParentFile();
            if (parent != null) {
                filesToAssemble = FilenameFinder.getFilenameList(parent.getPath(), Globals.fileExtensions);
            }
            if (!filesToAssemble.contains(filePath)) {
                filesToAssemble.add(0, filePath);
            }
        } else {
            filesToAssemble.add(filePath);
        }

        String exceptionHandler = null;
        if (s.getBooleanSetting(Settings.EXCEPTION_HANDLER_ENABLED)
            && s.getExceptionHandler() != null
            && s.getExceptionHandler().length() > 0) {
            exceptionHandler = s.getExceptionHandler();
        }

        StringBuilder msgLog = new StringBuilder();
        List<Map<String, Object>> errorItems = new ArrayList<Map<String, Object>>();

        try {
            Globals.program = new MIPSprogram();
            ArrayList prepared = Globals.program.prepareFilesForAssembly(filesToAssemble, filePath, exceptionHandler);

            msgLog.append("Assemble: assembling ");
            for (int i = 0; i < prepared.size(); i++) {
                if (i > 0) msgLog.append(", ");
                msgLog.append(((MIPSprogram) prepared.get(i)).getFilename());
            }
            msgLog.append("\n");

            ErrorList warnings = Globals.program.assemble(prepared, extended, warningsAreErrors);
            if (warnings != null && warnings.warningsOccurred()) {
                msgLog.append(warnings.generateWarningReport());
                appendErrorList(errorItems, warnings);
            }
            msgLog.append("Assemble: operation completed successfully.\n");

            lastProgramsToAssemble = prepared;
            lastExtendedEnabled = extended;
            lastWarningsAreErrors = warningsAreErrors;
            lastLeadFile = filePath;
            assembled = true;
            started = false;
            resetState = true;
            lastExecutedPC = -1;
            lastWrittenDataAddr = null;

            RegisterFile.resetRegisters();
            Coprocessor1.resetRegisters();
            Coprocessor1.clearConditionFlags();
            Coprocessor0.resetRegisters();
            SystemIO.resetFiles();
            clearDelayedBranch();
            Simulator.externalInterruptingDevice = Simulator.NO_DEVICE;

            // Program arguments are applied once when execution actually starts (step/run from resetState),
            // matching official MARS ExecutePane behavior and preventing double-application on $sp.
            telemetry.reset();
            telemetry.reattachAfterMemoryReset();
            snapshotRegistersBaseline();

            Map<String, Object> result = new LinkedHashMap<String, Object>();
            result.put("success", true);
            result.put("messages", msgLog.toString());
            result.put("errors", errorItems);
            result.put("textSegment", buildTextSegmentList());
            result.put("labels", buildLabelsList());
            result.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
            return result;
        } catch (ProcessingException pe) {
            if (pe.errors() != null) {
                msgLog.append(pe.errors().generateErrorAndWarningReport());
                appendErrorList(errorItems, pe.errors());
            } else {
                msgLog.append(pe.toString()).append("\n");
            }
            msgLog.append("Assemble: operation completed with errors.\n");
            assembled = false;

            Map<String, Object> result = new LinkedHashMap<String, Object>();
            result.put("success", false);
            result.put("messages", msgLog.toString());
            result.put("errors", errorItems);
            return result;
        }
    }

    private void appendErrorList(List<Map<String, Object>> out, ErrorList list) {
        if (list == null) return;
        ArrayList msgs = list.getErrorMessages();
        for (int i = 0; i < msgs.size(); i++) {
            ErrorMessage em = (ErrorMessage) msgs.get(i);
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("filename", em.getFilename() != null ? em.getFilename() : "");
            m.put("line", em.getLine());
            m.put("position", em.getPosition());
            m.put("message", em.getMessage() != null ? em.getMessage() : "");
            m.put("isWarning", em.isWarning());
            out.add(m);
        }
    }

    // -------------------------------------------------------------------------
    // STEP / BACKSTEP / RUN / PAUSE / STOP / RESET
    // -------------------------------------------------------------------------

    private Map<String, Object> handleStep(Map<String, Object> params) {
        ensureAssembled();
        if (running.get()) {
            throw new IllegalStateException("Simulator is currently running");
        }
        int steps = Math.max(1, numInt(params.get("count"), 1));
        if (resetState) {
            if (params.containsKey("programArgs")) {
                lastProgramArgs = str(params.get("programArgs"), "");
            }
            applyProgramArgumentsIfNeeded(lastProgramArgs);
            resetState = false;
        }
        started = true;
        int pcBefore = RegisterFile.getProgramCounter();
        lastExecutedPC = pcBefore;
        lastWrittenDataAddr = null;
        snapshotRegistersBaseline();

        String reason = "MAX_STEPS";
        String errorMsg = null;
        boolean done = false;
        try {
            done = Globals.program.simulateFromPC(null, steps, null);
            if (done) {
                reason = "NORMAL_TERMINATION";
            }
        } catch (ProcessingException pe) {
            done = true;
            reason = "EXCEPTION";
            errorMsg = pe.errors() != null ? pe.errors().generateErrorReport() : pe.toString();
        }

        List<Integer> changedG = diffGpr();
        List<Integer> changed0 = diffCp0();
        List<Integer> changed1 = diffCp1();
        snapshotRegistersBaseline();

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("done", done);
        out.put("reason", reason);
        out.put("errorMessage", errorMsg);
        out.put("state", buildFullExecutionState(changedG, changed0, changed1, lastWrittenDataAddr));
        out.put("textSegmentDirty", Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED));
        if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
            out.put("textSegment", buildTextSegmentList());
        }
        return out;
    }

    private Map<String, Object> handleBackstep() {
        ensureAssembled();
        if (running.get()) {
            throw new IllegalStateException("Simulator is currently running");
        }
        BackStepper bs = Globals.program.getBackStepper();
        if (bs == null || bs.empty()) {
            Map<String, Object> out = new LinkedHashMap<String, Object>();
            out.put("performed", false);
            out.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
            return out;
        }
        snapshotRegistersBaseline();
        lastWrittenDataAddr = null;
        boolean bsDelay = bs.inDelaySlot();
        bs.backStep();
        List<Integer> changedG = diffGpr();
        List<Integer> changed0 = diffCp0();
        List<Integer> changed1 = diffCp1();
        snapshotRegistersBaseline();

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("performed", true);
        out.put("state", buildFullExecutionState(changedG, changed0, changed1, lastWrittenDataAddr, bsDelay));
        if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
            out.put("textSegment", buildTextSegmentList());
        }
        return out;
    }

    private Map<String, Object> handleRun(final Map<String, Object> params) {
        ensureAssembled();
        if (running.get()) {
            return mapOf("started", false, "reason", "already_running");
        }

        final int[] breakpoints = parseIntArray(params.get("breakpoints"));
        if (params.containsKey("speed")) {
            runSpeed = numDouble(params.get("speed"), runSpeed);
        }
        if (resetState) {
            if (params.containsKey("programArgs")) {
                lastProgramArgs = str(params.get("programArgs"), "");
            }
            applyProgramArgumentsIfNeeded(lastProgramArgs);
            resetState = false;
        }

        stopRequested = false;
        pauseRequested = false;
        started = true;
        running.set(true);

        simExecutor.submit(new Runnable() {
            public void run() {
                String reason = "NORMAL_TERMINATION";
                String errorMsg = null;
                boolean done = false;
                try {
                    if (runSpeed >= 40.0) {
                        // Flat-out unlimited speed via real MARS Simulator
                        snapshotRegistersBaseline();
                        lastWrittenDataAddr = null;
                        done = Globals.program.simulateFromPC(breakpoints, -1, null);
                        if (stopRequested) {
                            reason = "STOPPED";
                        } else if (pauseRequested) {
                            reason = "PAUSED";
                        } else if (!done) {
                            reason = "BREAKPOINT";
                        } else {
                            reason = "NORMAL_TERMINATION";
                        }
                    } else {
                        // Timed interactive speed: step instruction-by-instruction and stream live updates
                        Set<Integer> bpSet = new HashSet<Integer>();
                        if (breakpoints != null) {
                            for (int b : breakpoints) bpSet.add(b);
                        }
                        boolean firstIter = true;
                        while (!stopRequested && !pauseRequested) {
                            int pcNow = RegisterFile.getProgramCounter();
                            if (!firstIter && bpSet.contains(pcNow)) {
                                reason = "BREAKPOINT";
                                done = false;
                                break;
                            }
                            firstIter = false;
                            lastExecutedPC = pcNow;
                            lastWrittenDataAddr = null;
                            snapshotRegistersBaseline();
                            done = Globals.program.simulateFromPC(null, 1, null);
                            List<Integer> cg = diffGpr();
                            List<Integer> c0 = diffCp0();
                            List<Integer> c1 = diffCp1();
                            snapshotRegistersBaseline();

                            Map<String, Object> tick = new LinkedHashMap<String, Object>();
                            tick.put("event", "state_tick");
                            tick.put("state", buildFullExecutionState(cg, c0, c1, lastWrittenDataAddr));
                            if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
                                tick.put("textSegment", buildTextSegmentList());
                            }
                            emit(tick);

                            if (done) {
                                reason = "NORMAL_TERMINATION";
                                break;
                            }
                            if (bpSet.contains(RegisterFile.getProgramCounter())) {
                                reason = "BREAKPOINT";
                                done = false;
                                break;
                            }
                            double currentSpeed = runSpeed;
                            if (currentSpeed >= 40.0) {
                                // User moved slider to max mid-run: finish flat-out!
                                done = Globals.program.simulateFromPC(breakpoints, -1, null);
                                if (stopRequested) reason = "STOPPED";
                                else if (pauseRequested) reason = "PAUSED";
                                else if (!done) reason = "BREAKPOINT";
                                else reason = "NORMAL_TERMINATION";
                                break;
                            }
                            long sleepMs = Math.max(10L, (long) (1000.0 / Math.max(0.05, currentSpeed)));
                            try {
                                Thread.sleep(sleepMs);
                            } catch (InterruptedException ie) {
                                break;
                            }
                        }
                        if (stopRequested) reason = "STOPPED";
                        else if (pauseRequested) reason = "PAUSED";
                    }
                } catch (ProcessingException pe) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = pe.errors() != null ? pe.errors().generateErrorReport() : pe.toString();
                } catch (Throwable t) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = t.getMessage() != null ? t.getMessage() : t.toString();
                } finally {
                    running.set(false);
                    if (done || stopRequested) {
                        SystemIO.resetFiles();
                    }
                    List<Integer> cg = diffGpr();
                    List<Integer> c0 = diffCp0();
                    List<Integer> c1 = diffCp1();
                    snapshotRegistersBaseline();

                    Map<String, Object> ev = new LinkedHashMap<String, Object>();
                    ev.put("event", "run_finished");
                    ev.put("done", done);
                    ev.put("reason", reason);
                    ev.put("errorMessage", errorMsg);
                    ev.put("state", buildFullExecutionState(cg, c0, c1, lastWrittenDataAddr));
                    if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
                        ev.put("textSegment", buildTextSegmentList());
                    }
                    emit(ev);
                }
            }
        });

        return mapOf("started", true);
    }

    private Map<String, Object> handlePause() {
        pauseRequested = true;
        Simulator.getInstance().stopExecution(null);
        return mapOf("paused", true);
    }

    private Map<String, Object> handleStop() {
        stopRequested = true;
        pauseRequested = false;
        BridgeIO.cancelAllPending();
        Simulator.getInstance().stopExecution(null);
        SystemIO.resetFiles();
        return mapOf("stopped", true);
    }

    private Map<String, Object> handleReset(Map<String, Object> params) throws Exception {
        if (running.get()) {
            handleStop();
            try { Thread.sleep(30); } catch (InterruptedException ignored) {}
        }
        if (lastProgramsToAssemble == null || Globals.program == null) {
            throw new IllegalStateException("No assembled program to reset");
        }
        String programArgs = params.containsKey("programArgs")
            ? str(params.get("programArgs"), "")
            : lastProgramArgs;
        lastProgramArgs = programArgs;

        Globals.program.assemble(lastProgramsToAssemble, lastExtendedEnabled, lastWarningsAreErrors);
        RegisterFile.resetRegisters();
        Coprocessor1.resetRegisters();
        Coprocessor1.clearConditionFlags();
        Coprocessor0.resetRegisters();
        SystemIO.resetFiles();
        clearDelayedBranch();
        Simulator.externalInterruptingDevice = Simulator.NO_DEVICE;

        resetState = true;
        started = false;
        lastExecutedPC = -1;
        lastWrittenDataAddr = null;
        telemetry.reset();
        telemetry.reattachAfterMemoryReset();
        snapshotRegistersBaseline();

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("reset", true);
        out.put("textSegment", buildTextSegmentList());
        out.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
        return out;
    }

    private void applyProgramArgumentsIfNeeded(String args) {
        if (Globals.getSettings().getBooleanSetting(Settings.PROGRAM_ARGUMENTS) && args != null && args.trim().length() > 0) {
            telemetry.setSuppressObserver(true);
            try {
                new ProgramArgumentList(args.trim()).storeProgramArguments();
            } finally {
                telemetry.setSuppressObserver(false);
            }
        }
    }

    // -------------------------------------------------------------------------
    // MEMORY & REGISTER READ/WRITE
    // -------------------------------------------------------------------------

    private Map<String, Object> readMemoryChunk(int startAddress, int wordCount) {
        int alignedStart = startAddress & ~3;
        List<Map<String, Object>> words = new ArrayList<Map<String, Object>>(wordCount);
        for (int i = 0; i < wordCount; i++) {
            int addr = alignedStart + i * 4;
            int val = 0;
            try {
                val = Globals.memory.getWordNoNotify(addr);
            } catch (AddressErrorException e1) {
                try {
                    Integer raw = Globals.memory.getRawWordOrNull(addr);
                    val = raw != null ? raw.intValue() : 0;
                } catch (AddressErrorException ignored) {
                    val = 0;
                }
            }
            Map<String, Object> w = new LinkedHashMap<String, Object>();
            w.put("address", addr);
            w.put("value", val);
            words.add(w);
        }
        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("startAddress", alignedStart);
        out.put("words", words);
        return out;
    }

    private Map<String, Object> handleSetMemoryWord(Map<String, Object> params) throws Exception {
        int addr = numInt(params.get("address"), 0);
        int val = numInt(params.get("value"), 0);
        synchronized (Globals.memoryAndRegistersLock) {
            if (Memory.inTextSegment(addr)) {
                if (!Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
                    throw new IllegalStateException("Enable 'Self-modifying code' in Settings to edit text segment machine code.");
                }
                Globals.memory.setRawWord(addr, val);
                ProgramStatement ps = new ProgramStatement(val, addr);
                Globals.memory.setStatement(addr, ps);
            } else if (Memory.inKernelTextSegment(addr)) {
                if (!Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
                    throw new IllegalStateException("Enable 'Self-modifying code' in Settings to edit text segment machine code.");
                }
                ProgramStatement ps = new ProgramStatement(val, addr);
                Globals.memory.setStatement(addr, ps);
            } else {
                Globals.memory.setRawWord(addr, val);
            }
        }
        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("address", addr);
        out.put("value", val);
        if (Memory.inTextSegment(addr) || Memory.inKernelTextSegment(addr)) {
            out.put("textSegment", buildTextSegmentList());
        }
        return out;
    }

    private Map<String, Object> handleSetRegister(Map<String, Object> params) throws Exception {
        String bank = str(params.get("bank"), "gpr");
        int id = numInt(params.get("id"), 0);
        String rawVal = str(params.get("value"), "0").trim();

        synchronized (Globals.memoryAndRegistersLock) {
            if ("gpr".equals(bank)) {
                int v = Binary.stringToInt(rawVal);
                if (id == 32) {
                    RegisterFile.setProgramCounter(v);
                } else if (id == 33) {
                    RegisterFile.updateRegister(33, v);
                } else if (id == 34) {
                    RegisterFile.updateRegister(34, v);
                } else if (id > 0 && id < 32) {
                    RegisterFile.updateRegister(id, v);
                }
            } else if ("cp0".equals(bank)) {
                int v = Binary.stringToInt(rawVal);
                Coprocessor0.updateRegister(id, v);
            } else if ("cp1_float".equals(bank)) {
                if (rawVal.startsWith("0x") || rawVal.startsWith("0X")) {
                    int bits = Binary.stringToInt(rawVal);
                    Coprocessor1.updateRegister(id, bits);
                } else {
                    float f = Float.parseFloat(rawVal);
                    Coprocessor1.setRegisterToFloat(id, f);
                }
            } else if ("cp1_double".equals(bank)) {
                if (rawVal.startsWith("0x") || rawVal.startsWith("0X")) {
                    long bits = Long.parseUnsignedLong(rawVal.substring(2), 16);
                    Coprocessor1.setRegisterPairToLong(id, bits);
                } else {
                    double d = Double.parseDouble(rawVal);
                    Coprocessor1.setRegisterPairToDouble(id, d);
                }
            } else if ("cp1_flag".equals(bank)) {
                boolean set = "true".equalsIgnoreCase(rawVal) || "1".equals(rawVal);
                if (set) Coprocessor1.setConditionFlag(id);
                else Coprocessor1.clearConditionFlag(id);
            }
        }
        snapshotRegistersBaseline();
        return buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null);
    }

    // -------------------------------------------------------------------------
    // MEMORY DUMP
    // -------------------------------------------------------------------------

    private Map<String, Object> buildDumpInfo() {
        String[] segNames = MemoryDump.getSegmentNames();
        int[] bases = MemoryDump.getBaseAddresses(segNames);
        int[] limits = MemoryDump.getLimitAddresses(segNames);
        List<Map<String, Object>> segments = new ArrayList<Map<String, Object>>();
        for (int i = 0; i < segNames.length; i++) {
            int high;
            try {
                high = Globals.memory.getAddressOfFirstNull(bases[i], limits[i]) - Memory.WORD_LENGTH_BYTES;
            } catch (AddressErrorException e) {
                high = bases[i] - Memory.WORD_LENGTH_BYTES;
            }
            if (high >= bases[i]) {
                Map<String, Object> seg = new LinkedHashMap<String, Object>();
                seg.put("name", segNames[i]);
                seg.put("baseAddress", bases[i]);
                seg.put("highAddress", high);
                segments.add(seg);
            }
        }
        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("segments", segments);
        out.put("formats", buildDumpFormatsList());
        return out;
    }

    private Map<String, Object> handleDumpMemory(Map<String, Object> params) throws Exception {
        int firstAddress = numInt(params.get("firstAddress"), Memory.textBaseAddress);
        int lastAddress = numInt(params.get("lastAddress"), Memory.textBaseAddress);
        String formatDescriptor = str(params.get("formatDescriptor"), "HexText");
        String outputPath = str(params.get("outputPath"), "");
        if (outputPath.isEmpty()) {
            throw new IllegalArgumentException("outputPath is required");
        }
        ArrayList formats = (new DumpFormatLoader()).loadDumpFormats();
        DumpFormat format = DumpFormatLoader.findDumpFormatGivenCommandDescriptor(formats, formatDescriptor);
        if (format == null) {
            for (int i = 0; i < formats.size(); i++) {
                DumpFormat df = (DumpFormat) formats.get(i);
                if (df.toString().equals(formatDescriptor)) {
                    format = df;
                    break;
                }
            }
        }
        if (format == null) {
            throw new IllegalArgumentException("Unknown dump format: " + formatDescriptor);
        }
        format.dumpMemoryRange(new File(outputPath), firstAddress, lastAddress);
        return mapOf("dumped", true, "path", outputPath);
    }

    // -------------------------------------------------------------------------
    // CLASSIC MARS TOOLS & HELP HTML
    // -------------------------------------------------------------------------

    private Map<String, Object> handleLaunchClassicTool(final String className) throws Exception {
        if (className == null || className.isEmpty()) {
            throw new IllegalArgumentException("className is required");
        }
        final Class<?> cls = Class.forName(className);
        if (!MarsTool.class.isAssignableFrom(cls)) {
            throw new IllegalArgumentException(className + " does not implement MarsTool");
        }
        SwingUtilities.invokeLater(new Runnable() {
            public void run() {
                try {
                    MarsTool tool = (MarsTool) cls.newInstance();
                    tool.action();
                } catch (Throwable t) {
                    BridgeIO.emitMarsMessage("Error launching classic tool " + className + ": " + t + "\n");
                }
            }
        });
        return mapOf("launched", className);
    }

    private Map<String, Object> handleGetHelpHtml(String filename) throws Exception {
        String resourcePath = filename.equals("MARSlicense.txt") ? "/MARSlicense.txt" : (Globals.helpPath + filename);
        InputStream is = MarsBridge.class.getResourceAsStream(resourcePath);
        if (is == null) {
            throw new FileNotFoundException("Help resource not found: " + resourcePath);
        }
        ByteArrayOutputStream baos = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int n;
        while ((n = is.read(buf)) != -1) {
            baos.write(buf, 0, n);
        }
        is.close();
        String text = new String(baos.toByteArray(), StandardCharsets.UTF_8);
        return mapOf("filename", filename, "content", text);
    }

    // -------------------------------------------------------------------------
    // SNAPSHOT BUILDERS
    // -------------------------------------------------------------------------

    private List<Map<String, Object>> buildTextSegmentList() {
        List<Map<String, Object>> rows = new ArrayList<Map<String, Object>>();
        if (Globals.program == null || Globals.program.getMachineList() == null) {
            return rows;
        }
        ArrayList machineList = Globals.program.getMachineList();
        for (int i = 0; i < machineList.size(); i++) {
            ProgramStatement ps = (ProgramStatement) machineList.get(i);
            int addr = ps.getAddress();
            // Check if self-modifying code changed the statement in memory
            ProgramStatement live = ps;
            try {
                ProgramStatement memPs = Globals.memory.getStatementNoNotify(addr);
                if (memPs != null) live = memPs;
            } catch (AddressErrorException ignored) {}

            Map<String, Object> r = new LinkedHashMap<String, Object>();
            r.put("address", addr);
            r.put("code", live.getBinaryStatement());
            r.put("basic", live.getPrintableBasicAssemblyStatement());
            boolean smcModified = (live.getBinaryStatement() != ps.getBinaryStatement());
            r.put("source", smcModified ? " ------ " : (ps.getSource() != null ? ps.getSource() : ""));
            r.put("sourceLine", ps.getSourceLine());
            r.put("sourceFile", ps.getSourceMIPSprogram() != null && ps.getSourceMIPSprogram().getFilename() != null
                ? ps.getSourceMIPSprogram().getFilename() : "");
            rows.add(r);
        }
        return rows;
    }

    private List<Map<String, Object>> buildLabelsList() {
        List<Map<String, Object>> list = new ArrayList<Map<String, Object>>();
        // Global symbol table
        addSymbolTableEntries(list, Globals.symbolTable, "global");
        // Local symbol tables for all assembled files
        if (lastProgramsToAssemble != null) {
            for (int i = 0; i < lastProgramsToAssemble.size(); i++) {
                MIPSprogram p = (MIPSprogram) lastProgramsToAssemble.get(i);
                if (p.getLocalSymbolTable() != null) {
                    String fname = p.getFilename() != null ? new File(p.getFilename()).getName() : "local";
                    addSymbolTableEntries(list, p.getLocalSymbolTable(), fname);
                }
            }
        }
        return list;
    }

    private void addSymbolTableEntries(List<Map<String, Object>> out, SymbolTable st, String scope) {
        if (st == null) return;
        ArrayList syms = st.getAllSymbols();
        for (int i = 0; i < syms.size(); i++) {
            Symbol sym = (Symbol) syms.get(i);
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("name", sym.getName());
            m.put("address", sym.getAddress());
            m.put("isData", sym.getType());
            m.put("scope", scope);
            out.add(m);
        }
    }

    private Map<String, Object> buildFullExecutionState(
        List<Integer> changedGpr,
        List<Integer> changedCp0,
        List<Integer> changedCp1,
        Integer writtenDataAddr
    ) {
        return buildFullExecutionState(changedGpr, changedCp0, changedCp1, writtenDataAddr, Simulator.inDelaySlot());
    }

    private Map<String, Object> buildFullExecutionState(
        List<Integer> changedGpr,
        List<Integer> changedCp0,
        List<Integer> changedCp1,
        Integer writtenDataAddr,
        boolean inDelaySlot
    ) {
        Map<String, Object> state = new LinkedHashMap<String, Object>();
        state.put("assembled", assembled);
        state.put("running", running.get());
        state.put("started", started);
        state.put("reset", resetState);
        state.put("pc", RegisterFile.getProgramCounter());
        state.put("lastExecutedPC", lastExecutedPC);
        state.put("inDelaySlot", inDelaySlot);
        state.put("canBackstep", assembled && Globals.program != null && Globals.program.getBackStepper() != null && !Globals.program.getBackStepper().empty());
        state.put("lastWrittenDataAddress", writtenDataAddr);

        // GPRs 0..31 + pc(32), hi(33), lo(34)
        Register[] gprs = RegisterFile.getRegisters();
        List<Map<String, Object>> gprList = new ArrayList<Map<String, Object>>(35);
        for (int i = 0; i < gprs.length; i++) {
            Map<String, Object> r = new LinkedHashMap<String, Object>();
            r.put("number", gprs[i].getNumber());
            r.put("name", gprs[i].getName());
            r.put("value", gprs[i].getValue());
            gprList.add(r);
        }
        gprList.add(regMap(32, "pc", RegisterFile.getProgramCounter()));
        gprList.add(regMap(33, "hi", RegisterFile.getValue(33)));
        gprList.add(regMap(34, "lo", RegisterFile.getValue(34)));
        state.put("gpr", gprList);

        // Coprocessor 0
        Register[] cp0Regs = Coprocessor0.getRegisters();
        List<Map<String, Object>> cp0List = new ArrayList<Map<String, Object>>(cp0Regs.length);
        for (int i = 0; i < cp0Regs.length; i++) {
            cp0List.add(regMap(cp0Regs[i].getNumber(), cp0Regs[i].getName(), cp0Regs[i].getValue()));
        }
        state.put("cp0", cp0List);

        // Coprocessor 1
        Register[] cp1Regs = Coprocessor1.getRegisters();
        List<Map<String, Object>> cp1List = new ArrayList<Map<String, Object>>(cp1Regs.length);
        for (int i = 0; i < cp1Regs.length; i++) {
            int raw = cp1Regs[i].getValue();
            Map<String, Object> r = new LinkedHashMap<String, Object>();
            r.put("number", i);
            r.put("name", cp1Regs[i].getName());
            r.put("rawInt", raw);
            r.put("floatValue", Float.toString(Float.intBitsToFloat(raw)));
            if (i % 2 == 0) {
                try {
                    long pair = Coprocessor1.getLongFromRegisterPair(cp1Regs[i].getName());
                    r.put("doubleRawHex", String.format("0x%016x", pair));
                    r.put("doubleValue", Double.toString(Double.longBitsToDouble(pair)));
                } catch (InvalidRegisterAccessException ignored) {
                    r.put("doubleRawHex", "");
                    r.put("doubleValue", "");
                }
            } else {
                r.put("doubleRawHex", "");
                r.put("doubleValue", "");
            }
            cp1List.add(r);
        }
        state.put("cp1", cp1List);

        int flagCount = Coprocessor1.getConditionFlagCount();
        boolean[] flags = new boolean[flagCount];
        for (int i = 0; i < flagCount; i++) {
            flags[i] = (Coprocessor1.getConditionFlag(i) == 1);
        }
        state.put("cp1Flags", flags);

        state.put("changedGpr", changedGpr != null ? changedGpr : Collections.emptyList());
        state.put("changedCp0", changedCp0 != null ? changedCp0 : Collections.emptyList());
        state.put("changedCp1", changedCp1 != null ? changedCp1 : Collections.emptyList());
        state.put("currentMemoryConfig", buildCurrentMemoryConfigMap());
        state.put("telemetry", telemetry.buildCompactStats());
        return state;
    }

    private Map<String, Object> regMap(int number, String name, int value) {
        Map<String, Object> r = new LinkedHashMap<String, Object>();
        r.put("number", number);
        r.put("name", name);
        r.put("value", value);
        return r;
    }

    private void snapshotRegistersBaseline() {
        Register[] gprs = RegisterFile.getRegisters();
        for (int i = 0; i < 32 && i < gprs.length; i++) prevGpr[i] = gprs[i].getValue();
        prevGpr[32] = RegisterFile.getProgramCounter();
        prevGpr[33] = RegisterFile.getValue(33);
        prevGpr[34] = RegisterFile.getValue(34);
        Register[] cp0 = Coprocessor0.getRegisters();
        for (int i = 0; i < cp0.length && i < prevCp0.length; i++) prevCp0[i] = cp0[i].getValue();
        Register[] cp1 = Coprocessor1.getRegisters();
        for (int i = 0; i < cp1.length && i < prevCp1.length; i++) prevCp1[i] = cp1[i].getValue();
    }

    private List<Integer> diffGpr() {
        List<Integer> out = new ArrayList<Integer>();
        Register[] gprs = RegisterFile.getRegisters();
        for (int i = 0; i < 32 && i < gprs.length; i++) {
            if (gprs[i].getValue() != prevGpr[i]) out.add(i);
        }
        if (RegisterFile.getProgramCounter() != prevGpr[32]) out.add(32);
        if (RegisterFile.getValue(33) != prevGpr[33]) out.add(33);
        if (RegisterFile.getValue(34) != prevGpr[34]) out.add(34);
        return out;
    }

    private List<Integer> diffCp0() {
        List<Integer> out = new ArrayList<Integer>();
        Register[] cp0 = Coprocessor0.getRegisters();
        for (int i = 0; i < cp0.length && i < prevCp0.length; i++) {
            if (cp0[i].getValue() != prevCp0[i]) out.add(cp0[i].getNumber());
        }
        return out;
    }

    private List<Integer> diffCp1() {
        List<Integer> out = new ArrayList<Integer>();
        Register[] cp1 = Coprocessor1.getRegisters();
        for (int i = 0; i < cp1.length && i < prevCp1.length; i++) {
            if (cp1[i].getValue() != prevCp1[i]) out.add(i);
        }
        return out;
    }

    private void ensureAssembled() {
        if (!assembled || Globals.program == null) {
            throw new IllegalStateException("Program must be assembled first.");
        }
    }

    // -------------------------------------------------------------------------
    // LIVE TOOL TELEMETRY (Bitmap, Keyboard/Display MMIO, Digital Lab Sim,
    // Instruction Counter & Statistics, Data Cache Simulator, Memory Vis)
    // -------------------------------------------------------------------------

    private final class ToolTelemetry implements Observer {
        private final ThreadLocal<Boolean> suppressObserver = new ThreadLocal<Boolean>() {
            protected Boolean initialValue() { return Boolean.FALSE; }
        };

        void setSuppressObserver(boolean suppress) {
            suppressObserver.set(suppress ? Boolean.TRUE : Boolean.FALSE);
        }

        private boolean areExternalInterruptsEnabled() {
            int st = Coprocessor0.getValue(Coprocessor0.STATUS);
            return (st & 1) == 1 && (st & 2) == 0;
        }

        // Instruction classification sets matching MIPS ISA
        private final Set<String> branchMnemonics = new HashSet<String>(Arrays.asList(
            "beq", "bne", "bgez", "bgezal", "bgtz", "blez", "bltz", "bltzal",
            "beql", "bnel", "bgezl", "bgezall", "bgtzl", "blezl", "bltzl", "bltzall",
            "bc1t", "bc1f", "bc1tl", "bc1fl"
        ));
        private final Set<String> jumpMnemonics = new HashSet<String>(Arrays.asList(
            "j", "jal", "jr", "jalr"
        ));
        private final Set<String> memoryMnemonics = new HashSet<String>(Arrays.asList(
            "lb", "lbu", "lh", "lhu", "lw", "lwl", "lwr", "ll", "lwc1", "ldc1",
            "sb", "sh", "sw", "swl", "swr", "sc", "swc1", "sdc1"
        ));
        private final Set<String> otherMnemonics = new HashSet<String>(Arrays.asList(
            "syscall", "break", "eret", "nop",
            "teq", "teqi", "tne", "tnei", "tge", "tgeu", "tgei", "tgeiu", "tlt", "tltu", "tlti", "tltiu"
        ));

        // Instruction counter & statistics
        volatile boolean statsEnabled = true;
        long totalInstructions = 0;
        long countR = 0, countI = 0, countJ = 0;
        long catAlu = 0, catJump = 0, catBranch = 0, catMemory = 0, catOther = 0;
        int lastInstAddr = -1;

        // Keyboard & Display MMIO
        volatile boolean mmioDisplayEnabled = false;
        volatile boolean mmioKeyboardActive = false;
        final StringBuilder mmioDisplayOutput = new StringBuilder();

        // Digital Lab Sim
        volatile boolean digitalLabEnabled = false;
        volatile int sevenSegLeft = 0;
        volatile int sevenSegRight = 0;
        volatile int hexKeyScanMask = 0;
        volatile boolean hexKeyInterruptEnabled = false;
        volatile boolean counterInterruptEnabled = false;
        volatile int counterCountdown = 30;
        volatile int lastPressedKeyCode = 0;

        // Data Cache Simulator
        volatile boolean cacheEnabled = false;
        int cachePlacement = 0; // 0 = direct mapped, 1 = fully associative, 2 = N-way set associative
        int cacheReplacement = 0; // 0 = LRU, 1 = Random
        int cacheSetSize = 1;
        int cacheNumBlocks = 8;
        int cacheBlockSizeWords = 4;
        long cacheAccesses = 0;
        long cacheHits = 0;
        long cacheMisses = 0;
        boolean[] cacheValid = new boolean[8];
        long[] cacheTag = new long[8];
        long[] cacheLru = new long[8];
        long cacheClock = 0;
        final Random cacheRand = new Random();

        // Memory Reference Visualization
        volatile boolean memVisEnabled = false;
        int memVisBase = 0x10010000;
        int memVisWords = 256;
        int[] memVisCounts = new int[256];

        // Bitmap Display
        volatile boolean bitmapEnabled = false;
        int bitmapBase = 0x10008000;
        int bitmapWords = 64 * 64;
        volatile boolean bitmapDirty = true;

        void attachMemoryObserver() {
            try {
                Globals.memory.addObserver(this);
            } catch (Throwable ignored) {}
        }

        void reattachAfterMemoryReset() {
            try {
                Globals.memory.deleteObserver(this);
            } catch (Throwable ignored) {}
            try {
                Globals.memory.addObserver(this);
            } catch (Throwable ignored) {}
            if (mmioDisplayEnabled) {
                initTransmitterReady();
            }
        }

        synchronized void reset() {
            totalInstructions = 0;
            countR = countI = countJ = 0;
            catAlu = catJump = catBranch = catMemory = catOther = 0;
            lastInstAddr = -1;

            mmioDisplayOutput.setLength(0);
            mmioKeyboardActive = false;
            if (mmioDisplayEnabled) {
                initTransmitterReady();
            }

            sevenSegLeft = 0;
            sevenSegRight = 0;
            hexKeyScanMask = 0;
            hexKeyInterruptEnabled = false;
            counterInterruptEnabled = false;
            counterCountdown = 30;
            lastPressedKeyCode = 0;

            resetCacheArrays();
            Arrays.fill(memVisCounts, 0);
            bitmapDirty = true;
        }

        private void initTransmitterReady() {
            setSuppressObserver(true);
            try {
                Globals.memory.setRawWord(Memory.memoryMapBaseAddress + 8, 1);
            } catch (AddressErrorException ignored) {
            } finally {
                setSuppressObserver(false);
            }
        }

        private void resetCacheArrays() {
            cacheAccesses = 0;
            cacheHits = 0;
            cacheMisses = 0;
            cacheClock = 0;
            cacheValid = new boolean[Math.max(1, cacheNumBlocks)];
            cacheTag = new long[Math.max(1, cacheNumBlocks)];
            cacheLru = new long[Math.max(1, cacheNumBlocks)];
        }

        synchronized Map<String, Object> configure(Map<String, Object> params) {
            if (params.containsKey("statsEnabled")) statsEnabled = bool(params.get("statsEnabled"), statsEnabled);
            if (params.containsKey("mmioDisplayEnabled")) {
                mmioDisplayEnabled = bool(params.get("mmioDisplayEnabled"), mmioDisplayEnabled);
                if (mmioDisplayEnabled) initTransmitterReady();
            }
            if (params.containsKey("digitalLabEnabled")) {
                digitalLabEnabled = bool(params.get("digitalLabEnabled"), digitalLabEnabled);
            }
            if (params.containsKey("bitmapEnabled")) {
                bitmapEnabled = bool(params.get("bitmapEnabled"), bitmapEnabled);
                bitmapDirty = true;
            }
            if (params.containsKey("bitmapBase")) {
                bitmapBase = numInt(params.get("bitmapBase"), bitmapBase);
                bitmapDirty = true;
            }
            if (params.containsKey("bitmapWords")) {
                bitmapWords = Math.max(1, Math.min(262144, numInt(params.get("bitmapWords"), bitmapWords)));
                bitmapDirty = true;
            }
            if (params.containsKey("cacheEnabled")) {
                cacheEnabled = bool(params.get("cacheEnabled"), cacheEnabled);
            }
            if (params.containsKey("cachePlacement") || params.containsKey("cacheReplacement")
                || params.containsKey("cacheSetSize") || params.containsKey("cacheNumBlocks")
                || params.containsKey("cacheBlockSizeWords")) {
                cachePlacement = numInt(params.get("cachePlacement"), cachePlacement);
                cacheReplacement = numInt(params.get("cacheReplacement"), cacheReplacement);
                cacheSetSize = Math.max(1, numInt(params.get("cacheSetSize"), cacheSetSize));
                cacheNumBlocks = Math.max(1, Math.min(256, numInt(params.get("cacheNumBlocks"), cacheNumBlocks)));
                cacheBlockSizeWords = Math.max(1, Math.min(64, numInt(params.get("cacheBlockSizeWords"), cacheBlockSizeWords)));
                resetCacheArrays();
            }
            if (params.containsKey("memVisEnabled")) {
                memVisEnabled = bool(params.get("memVisEnabled"), memVisEnabled);
            }
            if (params.containsKey("memVisBase")) {
                memVisBase = numInt(params.get("memVisBase"), memVisBase);
                Arrays.fill(memVisCounts, 0);
            }
            if (params.containsKey("memVisWords")) {
                memVisWords = Math.max(16, Math.min(4096, numInt(params.get("memVisWords"), memVisWords)));
                memVisCounts = new int[memVisWords];
            }
            return buildSnapshot(params);
        }

        public void update(Observable o, Object arg) {
            if (Boolean.TRUE.equals(suppressObserver.get())) return;
            if (!(arg instanceof MemoryAccessNotice)) return;
            MemoryAccessNotice notice = (MemoryAccessNotice) arg;
            int addr = notice.getAddress();
            int accessType = notice.getAccessType();

            if (accessType == AccessNotice.WRITE && !Memory.inTextSegment(addr) && !Memory.inKernelTextSegment(addr)) {
                lastWrittenDataAddr = addr;
            }

            // Instruction fetch in text segment
            if (accessType == AccessNotice.READ && (Memory.inTextSegment(addr) || Memory.inKernelTextSegment(addr))) {
                if (Memory.inTextSegment(addr)) {
                    if (addr != lastInstAddr) {
                        lastInstAddr = addr;
                        if (statsEnabled) {
                            recordInstruction(addr);
                        }
                    }
                    if (digitalLabEnabled && counterInterruptEnabled) {
                        if (counterCountdown > 0) {
                            counterCountdown--;
                        } else {
                            counterCountdown = 30;
                            if (areExternalInterruptsEnabled()) {
                                Simulator.externalInterruptingDevice = 0x00000100;
                            }
                        }
                    }
                }
                return;
            }

            // Keyboard MMIO: reading Receiver Data (0xFFFF0004) clears Receiver Control ready bit 0
            if ((mmioDisplayEnabled || mmioKeyboardActive) && accessType == AccessNotice.READ) {
                int rxCtrl = Memory.memoryMapBaseAddress;
                int rxData = Memory.memoryMapBaseAddress + 4;
                if (addr == rxData) {
                    setSuppressObserver(true);
                    try {
                        int ctrl = Globals.memory.getWordNoNotify(rxCtrl);
                        if ((ctrl & 1) != 0) {
                            Globals.memory.setRawWord(rxCtrl, ctrl & ~1);
                        }
                    } catch (AddressErrorException ignored) {
                    } finally {
                        setSuppressObserver(false);
                    }
                }
            }

            // Display MMIO writes
            if (mmioDisplayEnabled && accessType == AccessNotice.WRITE) {
                int txData = Memory.memoryMapBaseAddress + 12;
                int txCtrl = Memory.memoryMapBaseAddress + 8;
                if (addr == txData) {
                    int val = notice.getValue();
                    char ch = (char) (val & 0xFF);
                    synchronized (this) {
                        if (ch == 12) { // form feed clears screen
                            mmioDisplayOutput.setLength(0);
                        } else {
                            mmioDisplayOutput.append(ch);
                        }
                    }
                    setSuppressObserver(true);
                    try {
                        int ctrl = Globals.memory.getWordNoNotify(txCtrl);
                        Globals.memory.setRawWord(txCtrl, ctrl | 1);
                        if ((ctrl & 2) != 0 && areExternalInterruptsEnabled()) {
                            Simulator.externalInterruptingDevice = Exceptions.EXTERNAL_INTERRUPT_DISPLAY;
                        }
                    } catch (AddressErrorException ignored) {
                    } finally {
                        setSuppressObserver(false);
                    }
                    Map<String, Object> ev = new LinkedHashMap<String, Object>();
                    ev.put("event", "mmio_display");
                    ev.put("charCode", val & 0xFF);
                    ev.put("clear", ch == 12);
                    emit(ev);
                }
            }

            if (digitalLabEnabled && accessType == AccessNotice.WRITE) {
                int base = Memory.memoryMapBaseAddress;
                int val = notice.getValue() & 0xFF;
                if (addr == base + 0x10) {
                    sevenSegRight = val;
                } else if (addr == base + 0x11) {
                    sevenSegLeft = val;
                } else if (addr == base + 0x12) {
                    hexKeyScanMask = val & 0x0F;
                    hexKeyInterruptEnabled = (val & 0x80) != 0;
                    updateDigitalLabKeyOut();
                } else if (addr == base + 0x13) {
                    counterInterruptEnabled = (val != 0);
                    if (counterInterruptEnabled) counterCountdown = 30;
                }
            }

            if (bitmapEnabled && accessType == AccessNotice.WRITE) {
                long offset = ((long) addr - (long) bitmapBase);
                if (offset >= 0 && offset < (long) bitmapWords * 4L) {
                    bitmapDirty = true;
                }
            }

            boolean isUserDataOrStack = Memory.inDataSegment(addr)
                || (addr > Memory.stackLimitAddress && addr <= Memory.stackBaseAddress);
            if (cacheEnabled && isUserDataOrStack) {
                recordCacheAccess(addr);
            }

            if (memVisEnabled && !Memory.inTextSegment(addr) && !Memory.inKernelTextSegment(addr)) {
                long idx = (((long) addr - (long) memVisBase) >> 2);
                if (idx >= 0 && idx < memVisCounts.length) {
                    memVisCounts[(int) idx]++;
                }
            }
        }

        // Zero-allocation instruction classification cache (format<<4 | category)
        private static final int FMT_R = 1, FMT_I = 2, FMT_J = 3;
        private static final int CAT_ALU = 0, CAT_JUMP = 1, CAT_BRANCH = 2, CAT_MEM = 3, CAT_OTHER = 4;
        private final IdentityHashMap<BasicInstruction, Integer> instClassCache = new IdentityHashMap<BasicInstruction, Integer>(256);

        private int classifyInstruction(BasicInstruction bi) {
            Integer cached = instClassCache.get(bi);
            if (cached != null) return cached.intValue();
            int f = 0;
            BasicInstructionFormat fmt = bi.getInstructionFormat();
            if (fmt == BasicInstructionFormat.R_FORMAT) f = FMT_R;
            else if (fmt == BasicInstructionFormat.I_FORMAT || fmt == BasicInstructionFormat.I_BRANCH_FORMAT) f = FMT_I;
            else if (fmt == BasicInstructionFormat.J_FORMAT) f = FMT_J;

            String name = bi.getName().toLowerCase();
            int c;
            if (jumpMnemonics.contains(name)) {
                c = CAT_JUMP;
            } else if (fmt == BasicInstructionFormat.I_BRANCH_FORMAT || branchMnemonics.contains(name)) {
                c = CAT_BRANCH;
            } else if (memoryMnemonics.contains(name)) {
                c = CAT_MEM;
            } else if (otherMnemonics.contains(name)) {
                c = CAT_OTHER;
            } else {
                c = CAT_ALU;
            }
            int packed = (f << 4) | c;
            instClassCache.put(bi, Integer.valueOf(packed));
            return packed;
        }

        private void recordInstruction(int addr) {
            try {
                ProgramStatement ps = Globals.memory.getStatementNoNotify(addr);
                if (ps == null) return;
                totalInstructions++;
                BasicInstruction bi = (BasicInstruction) ps.getInstruction();
                if (bi != null) {
                    int packed = classifyInstruction(bi);
                    int f = (packed >> 4) & 0xF;
                    if (f == FMT_R) countR++;
                    else if (f == FMT_I) countI++;
                    else if (f == FMT_J) countJ++;

                    switch (packed & 0xF) {
                        case CAT_JUMP: catJump++; break;
                        case CAT_BRANCH: catBranch++; break;
                        case CAT_MEM: catMemory++; break;
                        case CAT_OTHER: catOther++; break;
                        default: catAlu++; break;
                    }
                }
            } catch (AddressErrorException ignored) {}
        }

        private synchronized void recordCacheAccess(int addr) {
            cacheAccesses++;
            cacheClock++;
            long blockBytes = (long) cacheBlockSizeWords * 4L;
            long blockAddr = (addr & 0xFFFFFFFFL) / blockBytes;
            int blocksPerSet;
            if (cachePlacement == 0) blocksPerSet = 1;
            else if (cachePlacement == 1) blocksPerSet = cacheNumBlocks;
            else blocksPerSet = Math.max(1, Math.min(cacheNumBlocks, cacheSetSize));

            int numSets = Math.max(1, cacheNumBlocks / blocksPerSet);
            int setIndex = (int) (blockAddr % (long) numSets);
            long tag = blockAddr / (long) numSets;
            int start = setIndex * blocksPerSet;
            int end = Math.min(cacheNumBlocks, start + blocksPerSet);

            // Check hit
            for (int i = start; i < end; i++) {
                if (cacheValid[i] && cacheTag[i] == tag) {
                    cacheHits++;
                    cacheLru[i] = cacheClock;
                    return;
                }
            }
            // Miss -> pick slot
            cacheMisses++;
            int victim = start;
            for (int i = start; i < end; i++) {
                if (!cacheValid[i]) {
                    victim = i;
                    break;
                }
                if (cacheReplacement == 0) {
                    if (cacheLru[i] < cacheLru[victim]) victim = i;
                }
            }
            if (cacheReplacement == 1 && cacheValid[victim]) {
                victim = start + cacheRand.nextInt(Math.max(1, end - start));
            }
            cacheValid[victim] = true;
            cacheTag[victim] = tag;
            cacheLru[victim] = cacheClock;
        }

        void injectKeyboardChar(int charCode) {
            mmioKeyboardActive = true;
            int rxCtrl = Memory.memoryMapBaseAddress;
            int rxData = Memory.memoryMapBaseAddress + 4;
            synchronized (Globals.memoryAndRegistersLock) {
                setSuppressObserver(true);
                try {
                    Globals.memory.setRawWord(rxData, charCode & 0xFF);
                    int ctrl = Globals.memory.getWordNoNotify(rxCtrl);
                    Globals.memory.setRawWord(rxCtrl, ctrl | 1);
                    if ((ctrl & 2) != 0 && areExternalInterruptsEnabled()) {
                        Simulator.externalInterruptingDevice = Exceptions.EXTERNAL_INTERRUPT_KEYBOARD;
                    }
                } catch (AddressErrorException ignored) {
                } finally {
                    setSuppressObserver(false);
                }
            }
        }

        void pressDigitalLabKey(int keyIndex) {
            if (keyIndex < 0 || keyIndex > 15) {
                lastPressedKeyCode = 0;
            } else {
                int row = keyIndex / 4; // 0..3 -> 0x01, 0x02, 0x04, 0x08
                int col = keyIndex % 4; // 0..3 -> 0x10, 0x20, 0x40, 0x80
                lastPressedKeyCode = (1 << row) | (0x10 << col);
            }
            updateDigitalLabKeyOut();
            if (lastPressedKeyCode != 0 && hexKeyInterruptEnabled) {
                if (areExternalInterruptsEnabled()) {
                    Simulator.externalInterruptingDevice = 0x00000200;
                }
            }
        }

        private void updateDigitalLabKeyOut() {
            int outAddr = Memory.memoryMapBaseAddress + 0x14;
            int rowMask = hexKeyScanMask & 0x0F;
            int val = (rowMask != 0 && (lastPressedKeyCode & rowMask) != 0) ? lastPressedKeyCode : 0;
            synchronized (Globals.memoryAndRegistersLock) {
                setSuppressObserver(true);
                try {
                    Globals.memory.setByte(outAddr, val);
                } catch (AddressErrorException ignored) {
                } finally {
                    setSuppressObserver(false);
                }
            }
        }

        synchronized Map<String, Object> buildCompactStats() {
            Map<String, Object> m = new LinkedHashMap<String, Object>();
            m.put("totalInstructions", totalInstructions);
            m.put("countR", countR);
            m.put("countI", countI);
            m.put("countJ", countJ);
            m.put("catAlu", catAlu);
            m.put("catJump", catJump);
            m.put("catBranch", catBranch);
            m.put("catMemory", catMemory);
            m.put("catOther", catOther);
            m.put("cacheAccesses", cacheAccesses);
            m.put("cacheHits", cacheHits);
            m.put("cacheMisses", cacheMisses);
            m.put("sevenSegLeft", sevenSegLeft);
            m.put("sevenSegRight", sevenSegRight);
            m.put("mmioDisplayText", mmioDisplayOutput.toString());
            return m;
        }

        synchronized Map<String, Object> buildSnapshot(Map<String, Object> params) {
            Map<String, Object> m = buildCompactStats();
            if (bool(params.get("includeBitmap"), bitmapEnabled)) {
                boolean onlyIfDirty = bool(params.get("onlyIfDirty"), false);
                if (onlyIfDirty && !bitmapDirty) {
                    m.put("bitmapUnchanged", true);
                } else {
                    int base = numInt(params.get("bitmapBase"), bitmapBase);
                    int words = Math.max(1, Math.min(262144, numInt(params.get("bitmapWords"), bitmapWords)));
                    String fmt = str(params.get("bitmapFormat"), "int_array");
                    if ("rgba_base64".equals(fmt)) {
                        byte[] rgba = new byte[words * 4];
                        for (int i = 0; i < words; i++) {
                            int px = 0;
                            try {
                                Integer w = Globals.memory.getRawWordOrNull(base + i * 4);
                                if (w != null) px = w.intValue();
                            } catch (AddressErrorException ignored) {}
                            int off = i << 2;
                            rgba[off] = (byte) ((px >> 16) & 0xFF);
                            rgba[off + 1] = (byte) ((px >> 8) & 0xFF);
                            rgba[off + 2] = (byte) (px & 0xFF);
                            rgba[off + 3] = (byte) 0xFF;
                        }
                        m.put("bitmapBase64", Base64.getEncoder().encodeToString(rgba));
                        m.put("bitmapWordCount", words);
                    } else {
                        int[] pixels = new int[words];
                        for (int i = 0; i < words; i++) {
                            try {
                                Integer w = Globals.memory.getRawWordOrNull(base + i * 4);
                                pixels[i] = w != null ? w.intValue() : 0;
                            } catch (AddressErrorException ignored) {
                                pixels[i] = 0;
                            }
                        }
                        m.put("bitmapPixels", pixels);
                    }
                    bitmapDirty = false;
                }
            }
            if (bool(params.get("includeMemVis"), memVisEnabled)) {
                m.put("memVisBase", memVisBase);
                m.put("memVisCounts", Arrays.copyOf(memVisCounts, memVisCounts.length));
            }
            return m;
        }
    }

    // -------------------------------------------------------------------------
    // HELPERS
    // -------------------------------------------------------------------------

    private static void clearDelayedBranch() {
        try {
            java.lang.reflect.Method m = DelayedBranch.class.getDeclaredMethod("clear");
            m.setAccessible(true);
            m.invoke(null);
        } catch (Throwable ignored) {}
    }

    private static String str(Object o, String def) {
        return o == null ? def : String.valueOf(o);
    }

    private static boolean bool(Object o, boolean def) {
        if (o instanceof Boolean) return ((Boolean) o).booleanValue();
        if (o instanceof String) return Boolean.parseBoolean((String) o);
        return def;
    }

    private static int numInt(Object o, int def) {
        if (o instanceof Number) return ((Number) o).intValue();
        if (o instanceof String) {
            try { return Binary.stringToInt(((String) o).trim()); } catch (Exception ignored) {}
        }
        return def;
    }

    private static double numDouble(Object o, double def) {
        if (o instanceof Number) return ((Number) o).doubleValue();
        if (o instanceof String) {
            try { return Double.parseDouble(((String) o).trim()); } catch (Exception ignored) {}
        }
        return def;
    }

    private static int[] parseIntArray(Object o) {
        if (!(o instanceof Collection)) return null;
        Collection<?> c = (Collection<?>) o;
        if (c.isEmpty()) return null;
        int[] arr = new int[c.size()];
        int i = 0;
        for (Object item : c) {
            arr[i++] = numInt(item, 0);
        }
        return arr;
    }

    private static Map<String, Object> mapOf(Object... kv) {
        Map<String, Object> m = new LinkedHashMap<String, Object>();
        for (int i = 0; i + 1 < kv.length; i += 2) {
            m.put(String.valueOf(kv[i]), kv[i + 1]);
        }
        return m;
    }
}

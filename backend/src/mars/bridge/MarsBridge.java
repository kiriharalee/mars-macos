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
import java.util.concurrent.atomic.AtomicLong;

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
    private final ExecutorService toolIoExecutor = Executors.newSingleThreadExecutor(new ThreadFactory() {
        public Thread newThread(Runnable r) {
            Thread t = new Thread(r, "MarsBridge-ToolIO");
            t.setDaemon(true);
            return t;
        }
    });
    private final ScheduledExecutorService periodicExecutor = Executors.newSingleThreadScheduledExecutor(new ThreadFactory() {
        public Thread newThread(Runnable r) {
            Thread t = new Thread(r, "MarsBridge-Periodic");
            t.setDaemon(true);
            return t;
        }
    });
    private final AtomicBoolean running = new AtomicBoolean(false);
    private volatile boolean finishing = false;
    private final Object simDoneLock = new Object();
    private volatile Future<?> activeSimFuture = null;
    private final AtomicLong runGeneration = new AtomicLong(0);
    private final Object sleepLock = new Object();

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
            public synchronized void write(int b) {
                buf.write(b);
                if (b == '\n') {
                    flush();
                }
            }
            public synchronized void flush() {
                if (buf.size() > 0) {
                    String s = new String(buf.toByteArray(), StandardCharsets.UTF_8);
                    buf.reset();
                    if (BridgeIO.isActive()) {
                        BridgeIO.emitMarsMessage(s);
                    }
                }
            }
        }, true, "UTF-8"));

        MarsBridge bridge = new MarsBridge(rawIn, rawOut);
        bridge.start();
    }

    private void emit(Map<String, Object> obj) {
        String line = JsonCodec.stringify(obj);
        boolean broken;
        synchronized (writeLock) {
            rpcOut.println(line);
            rpcOut.flush();
            broken = rpcOut.checkError();
        }
        if (broken) {
            stopRequested = true;
            BridgeIO.cancelAllPending();
            synchronized (sleepLock) {
                sleepLock.notifyAll();
            }
            Simulator.getInstance().stopExecution(null);
            System.exit(0);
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

                if ("step".equals(method)) {
                    handleStepAsync(id, params);
                } else {
                    Object result = dispatch(method, params);
                    sendResponse(id, true, result, null);
                }
            } catch (Throwable t) {
                String errMsg = t.getMessage() != null ? t.getMessage() : t.toString();
                if (id != null) {
                    sendResponse(id, false, null, errMsg);
                } else {
                    BridgeIO.emitMarsMessage("MarsBridge RPC error: " + errMsg + "\n");
                }
            }
        }
        waitForSimStop(1500);
        periodicExecutor.shutdownNow();
        BridgeIO.shutdown();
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
            synchronized (sleepLock) {
                sleepLock.notifyAll();
            }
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
            String scope = str(params.get("scope"), "all");
            if (scope.isEmpty()) scope = "all";
            telemetry.reset(scope);
            return mapOf("reset", true, "scope", scope);
        } else if ("clear_mmio_display".equals(method)) {
            telemetry.clearMmioDisplay();
            return mapOf("cleared", true);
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
            waitForSimStop(1500);
            periodicExecutor.shutdownNow();
            BridgeIO.shutdown();
            toolIoExecutor.shutdownNow();
            simExecutor.shutdownNow();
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
    // EXECUTION COORDINATION HELPERS
    // -------------------------------------------------------------------------

    private void awaitFinishingIfNeeded() {
        if (!running.get() || !finishing) {
            return;
        }
        long deadline = System.currentTimeMillis() + 500L;
        synchronized (simDoneLock) {
            while (running.get() && finishing) {
                long rem = deadline - System.currentTimeMillis();
                if (rem <= 0L) break;
                try {
                    simDoneLock.wait(rem);
                } catch (InterruptedException ie) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
        }
    }

    private void waitForSimStop(long timeoutMs) {
        Future<?> fut = activeSimFuture;
        if (!running.get() && (fut == null || fut.isDone())) {
            return;
        }
        stopRequested = true;
        pauseRequested = false;
        BridgeIO.cancelAllPending();
        synchronized (sleepLock) {
            sleepLock.notifyAll();
        }
        Simulator.getInstance().stopExecution(null);
        if (fut != null && !fut.isDone()) {
            try {
                fut.get(timeoutMs, TimeUnit.MILLISECONDS);
            } catch (TimeoutException te) {
                fut.cancel(true);
            } catch (InterruptedException ie) {
                Thread.currentThread().interrupt();
            } catch (ExecutionException ignored) {
            } catch (CancellationException ignored) {
            }
        }
        long deadline = System.currentTimeMillis() + Math.min(250L, timeoutMs);
        synchronized (simDoneLock) {
            while (running.get()) {
                long rem = deadline - System.currentTimeMillis();
                if (rem <= 0L) break;
                try {
                    simDoneLock.wait(rem);
                } catch (InterruptedException ie) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
        }
    }

    private void finishSimRun() {
        synchronized (simDoneLock) {
            running.set(false);
            finishing = false;
            simDoneLock.notifyAll();
        }
    }

    private static String completionReasonFromSimulator() {
        return (Simulator.getInstance().getLastReturnReason() == Simulator.CLIFF_TERMINATION)
            ? "CLIFF_TERMINATION"
            : "NORMAL_TERMINATION";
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

        ClassLoader cl = MarsBridge.class.getClassLoader();
        Set<String> classNames = new LinkedHashSet<String>();
        try {
            ArrayList discovered = FilenameFinder.getFilenameList(cl, "mars/tools", "class");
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
                Class<?> cls = Class.forName(clsName, false, cl);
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
        boolean prevStartAtMain = s.getBooleanSetting(Settings.START_AT_MAIN);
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
                waitForSimStop(1500);
                s.setMemoryConfiguration(cfgName);
                MemoryConfigurations.setCurrentConfiguration(cfg);
                telemetry.reattachAfterMemoryReset();
                memConfigChanged = true;
            }
        }

        boolean delayedChanged = (s.getBooleanSetting(Settings.DELAYED_BRANCHING_ENABLED) != prevDelayedBranching);
        boolean startAtMainChanged = (s.getBooleanSetting(Settings.START_AT_MAIN) != prevStartAtMain);
        boolean hexFmtChanged = (s.getBooleanSetting(Settings.DISPLAY_ADDRESSES_IN_HEX) != prevAddrHex)
            || (s.getBooleanSetting(Settings.DISPLAY_VALUES_IN_HEX) != prevValHex);

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("settings", buildSettingsMap());
        out.put("currentMemoryConfig", buildCurrentMemoryConfigMap());

        if (memConfigChanged || (delayedChanged && assembled)) {
            waitForSimStop(1500);
            boolean reassembled = false;
            Globals.exitCode = 0;
            if (assembled && lastProgramsToAssemble != null && Globals.program != null) {
                try {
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
                    telemetry.reset("all");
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
                telemetry.reset("all");
                telemetry.reattachAfterMemoryReset();
                snapshotRegistersBaseline();
            }
            out.put("textSegment", reassembled ? buildTextSegmentList() : Collections.emptyList());
            out.put("labels", reassembled ? buildLabelsList() : Collections.emptyList());
            out.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
        } else {
            if (startAtMainChanged && assembled && resetState) {
                RegisterFile.initializeProgramCounter(s.getBooleanSetting(Settings.START_AT_MAIN));
                snapshotRegistersBaseline();
                out.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
            }
            if (hexFmtChanged && assembled) {
                out.put("textSegment", buildTextSegmentList());
            }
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
        waitForSimStop(1500);
        String filePath = str(params.get("filePath"), "");
        if (filePath.isEmpty()) {
            throw new IllegalArgumentException("filePath is required");
        }
        String programArgs = str(params.get("programArgs"), "");
        lastProgramArgs = programArgs;
        Globals.exitCode = 0;

        // Set relative File I/O working directory from the assembled file's directory
        File parentDir = new File(filePath).getParentFile();
        if (parentDir != null && parentDir.isDirectory() && !parentDir.getName().startsWith("MARS_Scratch_")) {
            SystemIO.setWorkingDirectory(parentDir);
        } else {
            SystemIO.setWorkingDirectory(new File(System.getProperty("user.home", ".")));
        }

        Settings s = Globals.getSettings();
        boolean extended = s.getBooleanSetting(Settings.EXTENDED_ASSEMBLER_ENABLED);
        boolean warningsAreErrors = s.getBooleanSetting(Settings.WARNINGS_ARE_ERRORS);
        boolean assembleAll = s.getBooleanSetting(Settings.ASSEMBLE_ALL_ENABLED);

        String exceptionHandler = null;
        String exceptionHandlerCanon = null;
        if (s.getBooleanSetting(Settings.EXCEPTION_HANDLER_ENABLED)
            && s.getExceptionHandler() != null
            && s.getExceptionHandler().length() > 0) {
            exceptionHandler = s.getExceptionHandler();
            exceptionHandlerCanon = canonicalPathSafe(exceptionHandler);
        }

        ArrayList filesToAssemble = new ArrayList();
        if (assembleAll) {
            Set<String> seenCanon = new HashSet<String>();
            filesToAssemble.add(filePath);
            seenCanon.add(canonicalPathSafe(filePath));
            if (exceptionHandlerCanon != null) {
                seenCanon.add(exceptionHandlerCanon);
            }
            if (parentDir != null) {
                ArrayList found = FilenameFinder.getFilenameList(parentDir.getPath(), Globals.fileExtensions);
                if (found != null) {
                    for (int i = 0; i < found.size(); i++) {
                        String candidate = String.valueOf(found.get(i));
                        String canon = canonicalPathSafe(candidate);
                        if (seenCanon.add(canon)) {
                            filesToAssemble.add(candidate);
                        }
                    }
                }
            }
        } else {
            filesToAssemble.add(filePath);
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
            Globals.exitCode = 0;

            RegisterFile.resetRegisters();
            Coprocessor1.resetRegisters();
            Coprocessor1.clearConditionFlags();
            Coprocessor0.resetRegisters();
            SystemIO.resetFiles();
            clearDelayedBranch();
            Simulator.externalInterruptingDevice = Simulator.NO_DEVICE;

            // Program arguments are applied once when execution actually starts (step/run from resetState),
            // matching official MARS ExecutePane behavior and preventing double-application on $sp.
            telemetry.reset("all");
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
            lastProgramsToAssemble = null;
            assembled = false;
            started = false;
            resetState = true;
            lastExecutedPC = -1;
            lastWrittenDataAddr = null;
            Globals.exitCode = 0;

            Map<String, Object> result = new LinkedHashMap<String, Object>();
            result.put("success", false);
            result.put("messages", msgLog.toString());
            result.put("errors", errorItems);
            result.put("state", buildFullExecutionState(Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), Collections.<Integer>emptyList(), null));
            return result;
        }
    }

    private static String canonicalPathSafe(String path) {
        try {
            return new File(path).getCanonicalPath();
        } catch (IOException e) {
            return new File(path).getAbsolutePath();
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

    private void handleStepAsync(final Object id, final Map<String, Object> params) {
        awaitFinishingIfNeeded();
        ensureAssembled();
        if (!running.compareAndSet(false, true)) {
            throw new IllegalStateException("Simulator is currently running");
        }

        final int steps = Math.max(1, numInt(params.get("count"), 1));
        final boolean applyArgs = resetState;
        if (resetState) {
            if (params.containsKey("programArgs")) {
                lastProgramArgs = str(params.get("programArgs"), "");
            }
            resetState = false;
        }

        stopRequested = false;
        pauseRequested = false;
        BridgeIO.beginRun();
        Simulator.getInstance().clearPendingStop();
        started = true;
        runGeneration.incrementAndGet();

        activeSimFuture = simExecutor.submit(new Runnable() {
            public void run() {
                String reason = "MAX_STEPS";
                String errorMsg = null;
                boolean done = false;
                try {
                    if (applyArgs) {
                        applyProgramArgumentsIfNeeded(lastProgramArgs);
                    }
                    int pcBefore = RegisterFile.getProgramCounter();
                    lastExecutedPC = pcBefore;
                    lastWrittenDataAddr = null;
                    telemetry.clearTextSegmentDirty();
                    snapshotRegistersBaseline();

                    done = Globals.program.simulateFromPC(null, steps, null);
                    if (stopRequested) {
                        reason = "STOPPED";
                        done = false;
                    } else if (pauseRequested) {
                        reason = "PAUSED";
                        done = false;
                    } else if (done) {
                        reason = completionReasonFromSimulator();
                    }
                } catch (BridgeIO.StoppedException se) {
                    done = false;
                    reason = "STOPPED";
                } catch (ProcessingException pe) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = pe.errors() != null ? pe.errors().generateErrorReport() : pe.toString();
                } catch (Throwable t) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = t.getMessage() != null ? t.getMessage() : t.toString();
                } finally {
                    try {
                        BridgeIO.flushRunOutput(true);
                        telemetry.flushMmioDisplay();
                        if (done || stopRequested) {
                            SystemIO.resetFiles();
                        }
                        List<Integer> changedG = diffGpr();
                        List<Integer> changed0 = diffCp0();
                        List<Integer> changed1 = diffCp1();
                        snapshotRegistersBaseline();

                        boolean smcEnabled = Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED);
                        boolean smcDirty = smcEnabled && telemetry.consumeTextSegmentDirty();

                        Map<String, Object> out = new LinkedHashMap<String, Object>();
                        out.put("done", done);
                        out.put("reason", reason);
                        out.put("exitCode", Globals.exitCode);
                        out.put("errorMessage", errorMsg);
                        out.put("state", buildFullExecutionState(changedG, changed0, changed1, lastWrittenDataAddr, Simulator.inDelaySlot(), false));
                        out.put("textSegmentDirty", smcDirty);
                        if (smcDirty) {
                            out.put("textSegment", buildTextSegmentList());
                        }
                        finishing = true;
                        sendResponse(id, true, out, null);
                    } finally {
                        finishSimRun();
                    }
                }
            }
        });
    }

    private Map<String, Object> handleBackstep() {
        awaitFinishingIfNeeded();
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
        boolean bsDelay;
        synchronized (Globals.memoryAndRegistersLock) {
            snapshotRegistersBaseline();
            lastWrittenDataAddr = null;
            bsDelay = bs.inDelaySlot();
            telemetry.setSuppressTelemetry(true);
            try {
                bs.backStep();
            } finally {
                telemetry.setSuppressTelemetry(false);
            }
            lastExecutedPC = -1;
        }
        List<Integer> changedG = diffGpr();
        List<Integer> changed0 = diffCp0();
        List<Integer> changed1 = diffCp1();
        snapshotRegistersBaseline();

        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("performed", true);
        out.put("state", buildFullExecutionState(changedG, changed0, changed1, lastWrittenDataAddr, bsDelay, false));
        if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
            out.put("textSegment", buildTextSegmentList());
        }
        return out;
    }

    private Map<String, Object> handleRun(final Map<String, Object> params) {
        awaitFinishingIfNeeded();
        ensureAssembled();
        if (!running.compareAndSet(false, true)) {
            return mapOf("started", false, "reason", "already_running");
        }

        final int[] breakpoints = parseIntArray(params.get("breakpoints"));
        if (params.containsKey("speed")) {
            runSpeed = numDouble(params.get("speed"), runSpeed);
        }
        final boolean applyArgs = resetState;
        if (resetState) {
            if (params.containsKey("programArgs")) {
                lastProgramArgs = str(params.get("programArgs"), "");
            }
            resetState = false;
        }

        stopRequested = false;
        pauseRequested = false;
        BridgeIO.beginRun();
        Simulator.getInstance().clearPendingStop();
        started = true;
        final long gen = runGeneration.incrementAndGet();

        activeSimFuture = simExecutor.submit(new Runnable() {
            public void run() {
                String reason = "NORMAL_TERMINATION";
                String errorMsg = null;
                boolean done = false;
                ScheduledFuture<?> progressFuture = null;
                try {
                    if (applyArgs) {
                        applyProgramArgumentsIfNeeded(lastProgramArgs);
                    }
                    telemetry.clearTextSegmentDirty();
                    if (runSpeed >= 40.0) {
                        progressFuture = startMaxSpeedProgressReporter(gen);
                        // Flat-out unlimited speed via real MARS Simulator
                        snapshotRegistersBaseline();
                        lastWrittenDataAddr = null;
                        if (stopRequested) {
                            reason = "STOPPED";
                            done = false;
                        } else if (pauseRequested) {
                            reason = "PAUSED";
                            done = false;
                        } else {
                            done = Globals.program.simulateFromPC(breakpoints, -1, null);
                            if (stopRequested) {
                                reason = "STOPPED";
                                done = false;
                            } else if (pauseRequested) {
                                reason = "PAUSED";
                                done = false;
                            } else if (!done) {
                                reason = "BREAKPOINT";
                            } else {
                                reason = completionReasonFromSimulator();
                            }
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
                            if (stopRequested || pauseRequested) {
                                break;
                            }
                            BridgeIO.flushRunOutput(false);
                            telemetry.flushMmioDisplay();
                            List<Integer> cg = diffGpr();
                            List<Integer> c0 = diffCp0();
                            List<Integer> c1 = diffCp1();
                            snapshotRegistersBaseline();

                            Map<String, Object> tick = new LinkedHashMap<String, Object>();
                            tick.put("event", "state_tick");
                            tick.put("runId", gen);
                            tick.put("state", buildFullExecutionState(cg, c0, c1, lastWrittenDataAddr, Simulator.inDelaySlot(), true));
                            if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)
                                && telemetry.consumeTextSegmentDirty()) {
                                tick.put("textSegment", buildTextSegmentList());
                            }
                            emit(tick);

                            if (done) {
                                reason = completionReasonFromSimulator();
                                break;
                            }
                            if (stopRequested || pauseRequested) {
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
                                if (stopRequested) {
                                    reason = "STOPPED";
                                    done = false;
                                } else if (pauseRequested) {
                                    reason = "PAUSED";
                                    done = false;
                                } else {
                                    progressFuture = startMaxSpeedProgressReporter(gen);
                                    done = Globals.program.simulateFromPC(breakpoints, -1, null);
                                    if (stopRequested) {
                                        reason = "STOPPED";
                                        done = false;
                                    } else if (pauseRequested) {
                                        reason = "PAUSED";
                                        done = false;
                                    } else if (!done) {
                                        reason = "BREAKPOINT";
                                    } else {
                                        reason = completionReasonFromSimulator();
                                    }
                                }
                                break;
                            }
                            long sleepMs = Math.max(10L, (long) (1000.0 / Math.max(0.05, currentSpeed)));
                            synchronized (sleepLock) {
                                if (!stopRequested && !pauseRequested && runSpeed < 40.0) {
                                    try {
                                        sleepLock.wait(sleepMs);
                                    } catch (InterruptedException ie) {
                                        break;
                                    }
                                }
                            }
                        }
                        if (stopRequested) {
                            reason = "STOPPED";
                            done = false;
                        } else if (pauseRequested) {
                            reason = "PAUSED";
                            done = false;
                        }
                    }
                } catch (BridgeIO.StoppedException se) {
                    done = false;
                    reason = "STOPPED";
                } catch (ProcessingException pe) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = pe.errors() != null ? pe.errors().generateErrorReport() : pe.toString();
                } catch (Throwable t) {
                    done = true;
                    reason = "EXCEPTION";
                    errorMsg = t.getMessage() != null ? t.getMessage() : t.toString();
                } finally {
                    if (progressFuture != null) {
                        progressFuture.cancel(false);
                    }
                    try {
                        BridgeIO.flushRunOutput(true);
                        telemetry.flushMmioDisplay();
                        if (done || stopRequested) {
                            SystemIO.resetFiles();
                        }
                        List<Integer> cg = diffGpr();
                        List<Integer> c0 = diffCp0();
                        List<Integer> c1 = diffCp1();
                        snapshotRegistersBaseline();

                        Map<String, Object> ev = new LinkedHashMap<String, Object>();
                        ev.put("event", "run_finished");
                        ev.put("runId", gen);
                        ev.put("done", done);
                        ev.put("reason", reason);
                        ev.put("exitCode", Globals.exitCode);
                        ev.put("errorMessage", errorMsg);
                        ev.put("state", buildFullExecutionState(cg, c0, c1, lastWrittenDataAddr, Simulator.inDelaySlot(), false));
                        if (Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)
                            && telemetry.consumeTextSegmentDirty()) {
                            ev.put("textSegment", buildTextSegmentList());
                        }
                        finishing = true;
                        emit(ev);
                    } finally {
                        finishSimRun();
                    }
                }
            }
        });

        return mapOf("started", true, "runId", gen);
    }

    private ScheduledFuture<?> startMaxSpeedProgressReporter(final long gen) {
        try {
            return periodicExecutor.scheduleAtFixedRate(new Runnable() {
                public void run() {
                    if (!running.get() || stopRequested || pauseRequested || runGeneration.get() != gen) {
                        return;
                    }
                    Map<String, Object> ev = new LinkedHashMap<String, Object>();
                    ev.put("event", "run_progress");
                    ev.put("runId", gen);
                    ev.put("totalInstructions", telemetry.totalInstructions);
                    emit(ev);
                }
            }, 250L, 250L, TimeUnit.MILLISECONDS);
        } catch (RejectedExecutionException ignored) {
            return null;
        }
    }

    private Map<String, Object> handlePause() {
        boolean wasRunning = running.get();
        pauseRequested = true;
        BridgeIO.notifyPause();
        synchronized (sleepLock) {
            sleepLock.notifyAll();
        }
        Simulator.getInstance().stopExecution(null);
        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("paused", true);
        out.put("wasRunning", wasRunning);
        if (!wasRunning) {
            out.put("state", buildFullExecutionState(
                Collections.<Integer>emptyList(),
                Collections.<Integer>emptyList(),
                Collections.<Integer>emptyList(),
                null,
                Simulator.inDelaySlot(),
                false
            ));
        }
        return out;
    }

    private Map<String, Object> handleStop() {
        boolean wasRunning = running.get();
        stopRequested = true;
        pauseRequested = false;
        BridgeIO.cancelAllPending();
        synchronized (sleepLock) {
            sleepLock.notifyAll();
        }
        Simulator.getInstance().stopExecution(null);
        Map<String, Object> out = new LinkedHashMap<String, Object>();
        out.put("stopped", true);
        out.put("wasRunning", wasRunning);
        if (!wasRunning) {
            SystemIO.resetFiles();
            out.put("state", buildFullExecutionState(
                Collections.<Integer>emptyList(),
                Collections.<Integer>emptyList(),
                Collections.<Integer>emptyList(),
                null,
                Simulator.inDelaySlot(),
                false
            ));
        }
        return out;
    }

    private Map<String, Object> handleReset(Map<String, Object> params) throws Exception {
        waitForSimStop(1500);
        if (lastProgramsToAssemble == null || Globals.program == null) {
            throw new IllegalStateException("No assembled program to reset");
        }
        String programArgs = params.containsKey("programArgs")
            ? str(params.get("programArgs"), "")
            : lastProgramArgs;
        lastProgramArgs = programArgs;
        Globals.exitCode = 0;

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
        telemetry.reset("all");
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
        long startUnsigned = alignedStart & 0xFFFFFFFFL;
        long maxWords = ((0xFFFFFFFFL - startUnsigned) / 4L) + 1L;
        int safeCount = (int) Math.min((long) wordCount, maxWords);

        List<Map<String, Object>> words = new ArrayList<Map<String, Object>>(safeCount);
        for (int i = 0; i < safeCount; i++) {
            int addr = (int) (startUnsigned + (long) i * 4L);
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
        if (running.get()) {
            throw new IllegalStateException("Pause or stop execution before editing memory.");
        }
        int addr = numInt(params.get("address"), 0);
        int val = numInt(params.get("value"), 0);
        synchronized (Globals.memoryAndRegistersLock) {
            if (Memory.inTextSegment(addr)) {
                if (!Globals.getSettings().getBooleanSetting(Settings.SELF_MODIFYING_CODE_ENABLED)) {
                    throw new IllegalStateException("Enable 'Self-modifying code' in Settings to edit text segment machine code.");
                }
                Globals.memory.setRawWord(addr, val);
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

    private static int parseInt32(String rawVal) {
        String s = rawVal.trim();
        if (s.startsWith("0x") || s.startsWith("0X")) {
            return Integer.parseUnsignedInt(s.substring(2), 16);
        }
        return Binary.stringToInt(s);
    }

    private static boolean isValidCp0Register(int id) {
        Register[] regs = Coprocessor0.getRegisters();
        for (int i = 0; i < regs.length; i++) {
            if (regs[i].getNumber() == id) {
                return true;
            }
        }
        return false;
    }

    private Map<String, Object> handleSetRegister(Map<String, Object> params) throws Exception {
        if (running.get()) {
            throw new IllegalStateException("Pause or stop execution before editing registers.");
        }
        String bank = str(params.get("bank"), "gpr");
        int id = numInt(params.get("id"), 0);
        String rawVal = str(params.get("value"), "0").trim();

        synchronized (Globals.memoryAndRegistersLock) {
            if ("gpr".equals(bank)) {
                if (id < 0 || id > 34) {
                    throw new IllegalArgumentException("Invalid GPR register id: " + id);
                }
                int v = parseInt32(rawVal);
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
                if (!isValidCp0Register(id)) {
                    throw new IllegalArgumentException("Invalid CP0 register id: " + id);
                }
                int v = parseInt32(rawVal);
                Coprocessor0.updateRegister(id, v);
            } else if ("cp1_float".equals(bank)) {
                if (id < 0 || id >= 32) {
                    throw new IllegalArgumentException("Invalid CP1 float register id: " + id);
                }
                if (rawVal.startsWith("0x") || rawVal.startsWith("0X")) {
                    int bits = Integer.parseUnsignedInt(rawVal.substring(2), 16);
                    Coprocessor1.updateRegister(id, bits);
                } else {
                    float f = Float.parseFloat(rawVal);
                    Coprocessor1.setRegisterToFloat(id, f);
                }
            } else if ("cp1_double".equals(bank)) {
                if (id < 0 || id >= 32 || (id % 2) != 0) {
                    throw new IllegalArgumentException("Invalid CP1 double register id: " + id);
                }
                if (rawVal.startsWith("0x") || rawVal.startsWith("0X")) {
                    long bits = Long.parseUnsignedLong(rawVal.substring(2), 16);
                    Coprocessor1.setRegisterPairToLong(id, bits);
                } else {
                    double d = Double.parseDouble(rawVal);
                    Coprocessor1.setRegisterPairToDouble(id, d);
                }
            } else if ("cp1_flag".equals(bank)) {
                int flagCount = Coprocessor1.getConditionFlagCount();
                if (id < 0 || id >= flagCount) {
                    throw new IllegalArgumentException("Invalid CP1 condition flag id: " + id);
                }
                boolean set = "true".equalsIgnoreCase(rawVal) || "1".equals(rawVal);
                if (set) Coprocessor1.setConditionFlag(id);
                else Coprocessor1.clearConditionFlag(id);
            } else {
                throw new IllegalArgumentException("Unknown register bank: " + bank);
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
        InputStream rawIs = MarsBridge.class.getResourceAsStream(resourcePath);
        if (rawIs == null) {
            throw new FileNotFoundException("Help resource not found: " + resourcePath);
        }
        try (InputStream is = rawIs) {
            ByteArrayOutputStream baos = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            int n;
            while ((n = is.read(buf)) != -1) {
                baos.write(buf, 0, n);
            }
            String text = new String(baos.toByteArray(), StandardCharsets.UTF_8);
            return mapOf("filename", filename, "content", text);
        }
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
        addSymbolTableEntries(list, Globals.symbolTable, "global");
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
        return buildFullExecutionState(changedGpr, changedCp0, changedCp1, writtenDataAddr, Simulator.inDelaySlot(), running.get());
    }

    private Map<String, Object> buildFullExecutionState(
        List<Integer> changedGpr,
        List<Integer> changedCp0,
        List<Integer> changedCp1,
        Integer writtenDataAddr,
        boolean inDelaySlot,
        boolean stateRunning
    ) {
        Map<String, Object> state = new LinkedHashMap<String, Object>();
        state.put("assembled", assembled);
        state.put("running", stateRunning);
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
        private static final int MMIO_DISPLAY_MAX_CHARS = 65536;

        private final ThreadLocal<Boolean> suppressObserver = new ThreadLocal<Boolean>() {
            protected Boolean initialValue() { return Boolean.FALSE; }
        };
        private volatile boolean suppressTelemetry = false;
        private volatile boolean textSegmentDirty = false;

        void setSuppressObserver(boolean suppress) {
            suppressObserver.set(suppress ? Boolean.TRUE : Boolean.FALSE);
        }

        void setSuppressTelemetry(boolean suppress) {
            suppressTelemetry = suppress;
        }

        void clearTextSegmentDirty() {
            textSegmentDirty = false;
        }

        boolean consumeTextSegmentDirty() {
            boolean dirty = textSegmentDirty;
            textSegmentDirty = false;
            return dirty;
        }

        private boolean areExternalInterruptsEnabled() {
            int st = Coprocessor0.getValue(Coprocessor0.STATUS);
            return (st & 1) == 1 && (st & 2) == 0;
        }

        private void withoutBackStepper(Runnable action) {
            BackStepper bs = (Globals.program != null) ? Globals.program.getBackStepper() : null;
            boolean prevEnabled = (bs != null) && bs.enabled();
            if (bs != null && prevEnabled) {
                bs.setEnabled(false);
            }
            try {
                action.run();
            } finally {
                if (bs != null && prevEnabled) {
                    bs.setEnabled(true);
                }
            }
        }

        private int readRawWordQuiet(int addr) {
            try {
                Integer w = Globals.memory.getRawWordOrNull(addr);
                return w != null ? w.intValue() : 0;
            } catch (AddressErrorException ignored) {
                return 0;
            }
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
        volatile long totalInstructions = 0;
        long countR = 0, countI = 0, countJ = 0;
        long catAlu = 0, catJump = 0, catBranch = 0, catMemory = 0, catOther = 0;

        // Keyboard & Display MMIO
        volatile boolean mmioDisplayEnabled = false;
        volatile boolean mmioKeyboardActive = false;
        final StringBuilder mmioDisplayOutput = new StringBuilder();
        private final Object mmioEmitLock = new Object();
        private final StringBuilder mmioPendingText = new StringBuilder();
        private boolean mmioPendingClear = false;
        private boolean mmioFlushScheduled = false;
        private long lastMmioFlushNs = 0L;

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
            if (mmioDisplayEnabled) {
                initTransmitterReady();
            }
        }

        void clearMmioDisplay() {
            synchronized (this) {
                mmioDisplayOutput.setLength(0);
            }
            synchronized (mmioEmitLock) {
                mmioPendingText.setLength(0);
                mmioPendingClear = false;
            }
        }

        void flushMmioDisplay() {
            boolean doClear;
            String text;
            synchronized (mmioEmitLock) {
                if (!mmioPendingClear && mmioPendingText.length() == 0) {
                    return;
                }
                doClear = mmioPendingClear;
                text = mmioPendingText.toString();
                mmioPendingClear = false;
                mmioPendingText.setLength(0);
                lastMmioFlushNs = System.nanoTime();
            }
            if (doClear) {
                Map<String, Object> clrEv = new LinkedHashMap<String, Object>();
                clrEv.put("event", "mmio_display");
                clrEv.put("charCode", 12);
                clrEv.put("clear", true);
                emit(clrEv);
            }
            if (!text.isEmpty()) {
                Map<String, Object> ev = new LinkedHashMap<String, Object>();
                ev.put("event", "mmio_display");
                ev.put("text", text);
                if (text.length() == 1) {
                    ev.put("charCode", (int) text.charAt(0));
                }
                ev.put("clear", false);
                emit(ev);
            }
        }

        private void enqueueMmioDisplayChar(char ch) {
            if (stopRequested) return;
            boolean shouldFlushNow = false;
            boolean shouldSchedule = false;
            synchronized (mmioEmitLock) {
                if (ch == 12) {
                    mmioPendingText.setLength(0);
                    mmioPendingClear = true;
                } else {
                    mmioPendingText.append(ch);
                    if (mmioPendingText.length() > MMIO_DISPLAY_MAX_CHARS) {
                        mmioPendingText.delete(0, mmioPendingText.length() - MMIO_DISPLAY_MAX_CHARS);
                    }
                }
                long now = System.nanoTime();
                if (lastMmioFlushNs == 0L || (now - lastMmioFlushNs) >= 16_000_000L || mmioPendingText.length() >= 4096) {
                    shouldFlushNow = true;
                } else if (!mmioFlushScheduled) {
                    mmioFlushScheduled = true;
                    shouldSchedule = true;
                }
            }
            if (shouldFlushNow) {
                flushMmioDisplay();
            } else if (shouldSchedule) {
                try {
                    periodicExecutor.schedule(new Runnable() {
                        public void run() {
                            synchronized (mmioEmitLock) {
                                mmioFlushScheduled = false;
                            }
                            flushMmioDisplay();
                        }
                    }, 16L, TimeUnit.MILLISECONDS);
                } catch (RejectedExecutionException ignored) {
                    synchronized (mmioEmitLock) {
                        mmioFlushScheduled = false;
                    }
                }
            }
        }

        void reset() {
            reset("all");
        }

        void reset(String scope) {
            String s = (scope == null || scope.isEmpty()) ? "all" : scope;
            boolean needTxInit = false;
            synchronized (this) {
                if ("all".equals(s) || "stats".equals(s)) {
                    totalInstructions = 0;
                    countR = countI = countJ = 0;
                    catAlu = catJump = catBranch = catMemory = catOther = 0;
                }
                if ("all".equals(s) || "mmio".equals(s)) {
                    mmioDisplayOutput.setLength(0);
                    synchronized (mmioEmitLock) {
                        mmioPendingText.setLength(0);
                        mmioPendingClear = false;
                        lastMmioFlushNs = 0L;
                    }
                    mmioKeyboardActive = false;
                    if (mmioDisplayEnabled) {
                        needTxInit = true;
                    }
                }
                if ("all".equals(s) || "digitalLab".equals(s)) {
                    sevenSegLeft = 0;
                    sevenSegRight = 0;
                    hexKeyScanMask = 0;
                    hexKeyInterruptEnabled = false;
                    counterInterruptEnabled = false;
                    counterCountdown = 30;
                    lastPressedKeyCode = 0;
                }
                if ("all".equals(s) || "cache".equals(s)) {
                    resetCacheArrays();
                }
                if ("all".equals(s) || "memVis".equals(s)) {
                    Arrays.fill(memVisCounts, 0);
                }
                if ("all".equals(s) || "bitmap".equals(s)) {
                    bitmapDirty = true;
                }
                if ("all".equals(s)) {
                    textSegmentDirty = false;
                }
            }
            if (needTxInit) {
                initTransmitterReady();
            }
        }

        private void runToolMemoryOp(final Runnable op) {
            if (running.get()) {
                toolIoExecutor.submit(op);
            } else {
                op.run();
            }
        }

        private void initTransmitterReady() {
            runToolMemoryOp(new Runnable() {
                public void run() {
                    synchronized (Globals.memoryAndRegistersLock) {
                        setSuppressObserver(true);
                        try {
                            withoutBackStepper(new Runnable() {
                                public void run() {
                                    try {
                                        Globals.memory.setRawWord(Memory.memoryMapBaseAddress + 8, 1);
                                    } catch (AddressErrorException ignored) {}
                                }
                            });
                        } finally {
                            setSuppressObserver(false);
                        }
                    }
                }
            });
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

        Map<String, Object> configure(Map<String, Object> params) {
            boolean needTxInit = false;
            synchronized (this) {
                if (params.containsKey("statsEnabled")) {
                    statsEnabled = bool(params.get("statsEnabled"), statsEnabled);
                }
                if (params.containsKey("mmioDisplayEnabled")) {
                    mmioDisplayEnabled = bool(params.get("mmioDisplayEnabled"), mmioDisplayEnabled);
                    if (mmioDisplayEnabled) {
                        needTxInit = true;
                    } else {
                        mmioKeyboardActive = false;
                    }
                }
                if (params.containsKey("digitalLabEnabled")) {
                    digitalLabEnabled = bool(params.get("digitalLabEnabled"), digitalLabEnabled);
                }
                if (params.containsKey("bitmapEnabled")) {
                    boolean newBitmapEnabled = bool(params.get("bitmapEnabled"), bitmapEnabled);
                    if (newBitmapEnabled != bitmapEnabled) {
                        bitmapEnabled = newBitmapEnabled;
                        bitmapDirty = true;
                    }
                }
                if (params.containsKey("bitmapBase")) {
                    int newBase = numInt(params.get("bitmapBase"), bitmapBase);
                    if (newBase != bitmapBase) {
                        bitmapBase = newBase;
                        bitmapDirty = true;
                    }
                }
                if (params.containsKey("bitmapWords")) {
                    int newWords = Math.max(1, Math.min(262144, numInt(params.get("bitmapWords"), bitmapWords)));
                    if (newWords != bitmapWords) {
                        bitmapWords = newWords;
                        bitmapDirty = true;
                    }
                }
                if (params.containsKey("cacheEnabled")) {
                    cacheEnabled = bool(params.get("cacheEnabled"), cacheEnabled);
                }
                int newCachePlacement = params.containsKey("cachePlacement")
                    ? numInt(params.get("cachePlacement"), cachePlacement) : cachePlacement;
                int newCacheReplacement = params.containsKey("cacheReplacement")
                    ? numInt(params.get("cacheReplacement"), cacheReplacement) : cacheReplacement;
                int newCacheSetSize = params.containsKey("cacheSetSize")
                    ? Math.max(1, numInt(params.get("cacheSetSize"), cacheSetSize)) : cacheSetSize;
                int newCacheNumBlocks = params.containsKey("cacheNumBlocks")
                    ? Math.max(1, Math.min(256, numInt(params.get("cacheNumBlocks"), cacheNumBlocks))) : cacheNumBlocks;
                int newCacheBlockSizeWords = params.containsKey("cacheBlockSizeWords")
                    ? Math.max(1, Math.min(64, numInt(params.get("cacheBlockSizeWords"), cacheBlockSizeWords))) : cacheBlockSizeWords;
                if (newCachePlacement != cachePlacement
                    || newCacheReplacement != cacheReplacement
                    || newCacheSetSize != cacheSetSize
                    || newCacheNumBlocks != cacheNumBlocks
                    || newCacheBlockSizeWords != cacheBlockSizeWords) {
                    cachePlacement = newCachePlacement;
                    cacheReplacement = newCacheReplacement;
                    cacheSetSize = newCacheSetSize;
                    cacheNumBlocks = newCacheNumBlocks;
                    cacheBlockSizeWords = newCacheBlockSizeWords;
                    resetCacheArrays();
                }

                if (params.containsKey("memVisEnabled")) {
                    memVisEnabled = bool(params.get("memVisEnabled"), memVisEnabled);
                }
                int newMemVisBase = params.containsKey("memVisBase")
                    ? numInt(params.get("memVisBase"), memVisBase) : memVisBase;
                int newMemVisWords = params.containsKey("memVisWords")
                    ? Math.max(16, Math.min(4096, numInt(params.get("memVisWords"), memVisWords))) : memVisWords;
                if (newMemVisWords != memVisWords) {
                    memVisBase = newMemVisBase;
                    memVisWords = newMemVisWords;
                    memVisCounts = new int[memVisWords];
                } else if (newMemVisBase != memVisBase) {
                    memVisBase = newMemVisBase;
                    Arrays.fill(memVisCounts, 0);
                }
            }
            if (needTxInit) {
                initTransmitterReady();
            }
            return buildSnapshot(params);
        }

        public void update(Observable o, Object arg) {
            if (Boolean.TRUE.equals(suppressObserver.get()) || suppressTelemetry) return;
            if (!(arg instanceof MemoryAccessNotice)) return;
            MemoryAccessNotice notice = (MemoryAccessNotice) arg;
            if (!notice.accessIsFromMIPS()) return;

            int addr = notice.getAddress();
            int accessType = notice.getAccessType();

            if (accessType == AccessNotice.WRITE) {
                if (Memory.inTextSegment(addr) || Memory.inKernelTextSegment(addr)) {
                    textSegmentDirty = true;
                } else {
                    lastWrittenDataAddr = addr;
                }
            }

            // Instruction fetch in text segment
            if (accessType == AccessNotice.READ && (Memory.inTextSegment(addr) || Memory.inKernelTextSegment(addr))) {
                if (Memory.inTextSegment(addr)) {
                    synchronized (this) {
                        if (statsEnabled) {
                            recordInstruction(addr);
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
                }
                return;
            }

            // Keyboard MMIO: reading Receiver Data (0xFFFF0004) clears Receiver Control ready bit 0
            if ((mmioDisplayEnabled || mmioKeyboardActive) && accessType == AccessNotice.READ) {
                final int rxCtrl = Memory.memoryMapBaseAddress;
                final int rxData = Memory.memoryMapBaseAddress + 4;
                if (addr == rxData) {
                    setSuppressObserver(true);
                    try {
                        withoutBackStepper(new Runnable() {
                            public void run() {
                                try {
                                    int ctrl = Globals.memory.getWordNoNotify(rxCtrl);
                                    if ((ctrl & 1) != 0) {
                                        Globals.memory.setRawWord(rxCtrl, ctrl & ~1);
                                    }
                                } catch (AddressErrorException ignored) {}
                            }
                        });
                    } finally {
                        setSuppressObserver(false);
                    }
                }
            }

            // Display MMIO writes
            if (mmioDisplayEnabled && accessType == AccessNotice.WRITE) {
                final int txData = Memory.memoryMapBaseAddress + 12;
                final int txCtrl = Memory.memoryMapBaseAddress + 8;
                if (addr == txData) {
                    int val = notice.getValue();
                    char ch = (char) (val & 0xFF);
                    synchronized (this) {
                        if (ch == 12) { // form feed clears screen
                            mmioDisplayOutput.setLength(0);
                        } else {
                            mmioDisplayOutput.append(ch);
                            if (mmioDisplayOutput.length() > MMIO_DISPLAY_MAX_CHARS) {
                                mmioDisplayOutput.delete(0, mmioDisplayOutput.length() - MMIO_DISPLAY_MAX_CHARS);
                            }
                        }
                    }
                    setSuppressObserver(true);
                    try {
                        withoutBackStepper(new Runnable() {
                            public void run() {
                                try {
                                    int ctrl = Globals.memory.getWordNoNotify(txCtrl);
                                    Globals.memory.setRawWord(txCtrl, ctrl | 1);
                                    if ((ctrl & 2) != 0 && areExternalInterruptsEnabled()) {
                                        Simulator.externalInterruptingDevice = Exceptions.EXTERNAL_INTERRUPT_DISPLAY;
                                    }
                                } catch (AddressErrorException ignored) {}
                            }
                        });
                    } finally {
                        setSuppressObserver(false);
                    }
                    enqueueMmioDisplayChar(ch);
                }
            }

            boolean needDigitalLabKeyUpdate = false;
            synchronized (this) {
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
                        needDigitalLabKeyUpdate = true;
                    } else if (addr == base + 0x13) {
                        counterInterruptEnabled = (val != 0);
                        if (counterInterruptEnabled) counterCountdown = 30;
                    }
                }

                if (bitmapEnabled && accessType == AccessNotice.WRITE) {
                    long offset = (addr & 0xFFFFFFFFL) - (bitmapBase & 0xFFFFFFFFL);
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
                    long byteOffset = (addr & 0xFFFFFFFFL) - (memVisBase & 0xFFFFFFFFL);
                    if (byteOffset >= 0) {
                        long idx = byteOffset >> 2;
                        if (idx < memVisCounts.length) {
                            memVisCounts[(int) idx]++;
                        }
                    }
                }
            }

            if (needDigitalLabKeyUpdate) {
                updateDigitalLabKeyOut();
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

        private void recordCacheAccess(int addr) {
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

        void injectKeyboardChar(final int charCode) {
            mmioKeyboardActive = true;
            final int rxCtrl = Memory.memoryMapBaseAddress;
            final int rxData = Memory.memoryMapBaseAddress + 4;
            runToolMemoryOp(new Runnable() {
                public void run() {
                    synchronized (Globals.memoryAndRegistersLock) {
                        setSuppressObserver(true);
                        try {
                            withoutBackStepper(new Runnable() {
                                public void run() {
                                    try {
                                        Globals.memory.setRawWord(rxData, charCode & 0xFF);
                                        int ctrl = Globals.memory.getWordNoNotify(rxCtrl);
                                        Globals.memory.setRawWord(rxCtrl, ctrl | 1);
                                        if ((ctrl & 2) != 0 && areExternalInterruptsEnabled()) {
                                            Simulator.externalInterruptingDevice = Exceptions.EXTERNAL_INTERRUPT_KEYBOARD;
                                        }
                                    } catch (AddressErrorException ignored) {}
                                }
                            });
                        } finally {
                            setSuppressObserver(false);
                        }
                    }
                }
            });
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
            final int outAddr = Memory.memoryMapBaseAddress + 0x14;
            int rowMask = hexKeyScanMask & 0x0F;
            final int val = (rowMask != 0 && (lastPressedKeyCode & rowMask) != 0) ? lastPressedKeyCode : 0;
            runToolMemoryOp(new Runnable() {
                public void run() {
                    synchronized (Globals.memoryAndRegistersLock) {
                        setSuppressObserver(true);
                        try {
                            withoutBackStepper(new Runnable() {
                                public void run() {
                                    try {
                                        Globals.memory.setByte(outAddr, val);
                                    } catch (AddressErrorException ignored) {}
                                }
                            });
                        } finally {
                            setSuppressObserver(false);
                        }
                    }
                }
            });
        }

        Map<String, Object> buildCompactStats() {
            int rxCtrl = readRawWordQuiet(Memory.memoryMapBaseAddress);
            int txCtrl = readRawWordQuiet(Memory.memoryMapBaseAddress + 8);
            synchronized (this) {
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
                m.put("mmioRxCtrl", rxCtrl);
                m.put("mmioTxCtrl", txCtrl);
                return m;
            }
        }

        Map<String, Object> buildSnapshot(Map<String, Object> params) {
            Map<String, Object> m = buildCompactStats();
            boolean includeBitmap;
            boolean includeMemVis;
            int bBase;
            int bWords;
            String mmioText;
            int mvBase;
            int[] mvCounts = null;

            synchronized (this) {
                mmioText = mmioDisplayOutput.toString();
                includeBitmap = bool(params.get("includeBitmap"), bitmapEnabled);
                bBase = numInt(params.get("bitmapBase"), bitmapBase);
                bWords = Math.max(1, Math.min(262144, numInt(params.get("bitmapWords"), bitmapWords)));
                includeMemVis = bool(params.get("includeMemVis"), memVisEnabled);
                mvBase = memVisBase;
                if (includeMemVis) {
                    mvCounts = Arrays.copyOf(memVisCounts, memVisCounts.length);
                }
            }

            m.put("mmioDisplayText", mmioText);

            if (includeBitmap) {
                boolean onlyIfDirty = bool(params.get("onlyIfDirty"), false);
                if (onlyIfDirty && !bitmapDirty) {
                    m.put("bitmapUnchanged", true);
                } else {
                    bitmapDirty = false;
                    String fmt = str(params.get("bitmapFormat"), "int_array");
                    long baseUnsigned = bBase & 0xFFFFFFFFL;
                    if ("rgba_base64".equals(fmt)) {
                        byte[] rgba = new byte[bWords * 4];
                        for (int i = 0; i < bWords; i++) {
                            int px = 0;
                            long addrLong = baseUnsigned + (long) i * 4L;
                            if (addrLong <= 0xFFFFFFFFL) {
                                try {
                                    Integer w = Globals.memory.getRawWordOrNull((int) addrLong);
                                    if (w != null) px = w.intValue();
                                } catch (AddressErrorException ignored) {}
                            }
                            int off = i << 2;
                            rgba[off] = (byte) ((px >> 16) & 0xFF);
                            rgba[off + 1] = (byte) ((px >> 8) & 0xFF);
                            rgba[off + 2] = (byte) (px & 0xFF);
                            rgba[off + 3] = (byte) 0xFF;
                        }
                        m.put("bitmapBase64", Base64.getEncoder().encodeToString(rgba));
                        m.put("bitmapWordCount", bWords);
                    } else {
                        int[] pixels = new int[bWords];
                        for (int i = 0; i < bWords; i++) {
                            long addrLong = baseUnsigned + (long) i * 4L;
                            if (addrLong <= 0xFFFFFFFFL) {
                                try {
                                    Integer w = Globals.memory.getRawWordOrNull((int) addrLong);
                                    pixels[i] = w != null ? w.intValue() : 0;
                                } catch (AddressErrorException ignored) {
                                    pixels[i] = 0;
                                }
                            } else {
                                pixels[i] = 0;
                            }
                        }
                        m.put("bitmapPixels", pixels);
                    }
                }
            }

            if (includeMemVis) {
                m.put("memVisBase", mvBase);
                m.put("memVisCounts", mvCounts);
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
            try { return parseInt32((String) o); } catch (Exception ignored) {}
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

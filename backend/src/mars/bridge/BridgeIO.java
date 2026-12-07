package mars.bridge;

import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Routes MARS Run I/O and interactive syscall dialogs to/from the native macOS SwiftUI frontend.
 * Coalesces and pace-limits sustained Run I/O bursts so runaway print loops never saturate
 * the JSON-line stdio pipe or starve Stop/Pause RPC commands.
 */
public final class BridgeIO {

    public interface EventSink {
        void emit(Map<String, Object> event);
    }

    /**
     * Unchecked sentinel exception thrown when a blocking input/dialog syscall
     * is aborted by a user Stop request (distinct from clicking Cancel on a dialog).
     */
    public static final class StoppedException extends RuntimeException {
        public StoppedException() {
            super("Execution stopped");
        }
    }

    public static final class DialogReply {
        public final String value;
        public final boolean cancelled;
        public final int buttonIndex;
        public final boolean stopped;

        public DialogReply(String value, boolean cancelled, int buttonIndex) {
            this(value, cancelled, buttonIndex, false);
        }

        public DialogReply(String value, boolean cancelled, int buttonIndex, boolean stopped) {
            this.value = value;
            this.cancelled = cancelled;
            this.buttonIndex = buttonIndex;
            this.stopped = stopped;
        }
    }

    private static final int RUN_IO_FLUSH_THRESHOLD_CHARS = 8192;
    private static final int RUN_IO_MAX_CHUNK_CHARS = 32768;
    private static final long RUN_IO_FLUSH_INTERVAL_NS = 16_000_000L; // ~60 Hz
    private static final long RUN_IO_BURST_ALLOWANCE_CHARS = 262_144L; // 256 KB unthrottled burst per run

    private static volatile boolean active = false;
    private static volatile EventSink sink = null;
    private static volatile boolean stopRequested = false;
    private static volatile boolean pauseRequested = false;
    private static final AtomicInteger nextRequestId = new AtomicInteger(1);
    private static final ConcurrentHashMap<Integer, BlockingQueue<DialogReply>> pending =
        new ConcurrentHashMap<Integer, BlockingQueue<DialogReply>>();

    // Lock hierarchy: runIOFlushLock -> runIOLock (brief swap only) -> sink.emit (writeLock)
    // cancelAllPending / notifyPause only acquire runIOLock, never waiting on runIOFlushLock or writeLock.
    private static final Object runIOFlushLock = new Object();
    private static final Object runIOLock = new Object();
    private static final StringBuilder runIOBuf = new StringBuilder(4096);
    private static long lastRunIOFlushNs = 0L;
    private static long runIOCharsInRun = 0L;
    private static boolean runIOFlushScheduled = false;

    private static final ScheduledExecutorService flushScheduler =
        Executors.newSingleThreadScheduledExecutor(new ThreadFactory() {
            public Thread newThread(Runnable r) {
                Thread t = new Thread(r, "MarsBridge-IOFlush");
                t.setDaemon(true);
                return t;
            }
        });

    private BridgeIO() {}

    public static void activate(EventSink eventSink) {
        sink = eventSink;
        active = true;
    }

    public static boolean isActive() {
        return active && sink != null;
    }

    public static void beginRun() {
        stopRequested = false;
        pauseRequested = false;
        synchronized (runIOLock) {
            runIOBuf.setLength(0);
            lastRunIOFlushNs = 0L;
            runIOCharsInRun = 0L;
        }
    }

    public static void clearStopRequested() {
        stopRequested = false;
        pauseRequested = false;
    }

    public static boolean isStopRequested() {
        return stopRequested;
    }

    public static void notifyPause() {
        pauseRequested = true;
        synchronized (runIOLock) {
            runIOLock.notifyAll();
        }
    }

    public static void shutdown() {
        flushScheduler.shutdownNow();
    }

    public static void emitRunOutput(String text) {
        if (!isActive() || text == null || text.isEmpty()) return;
        if (stopRequested) return;

        boolean shouldFlushNow = false;
        boolean shouldScheduleFlush = false;

        synchronized (runIOLock) {
            if (stopRequested) return;

            runIOBuf.append(text);
            long now = System.nanoTime();
            boolean firstInRun = (lastRunIOFlushNs == 0L);
            long elapsedNs = firstInRun ? RUN_IO_FLUSH_INTERVAL_NS : (now - lastRunIOFlushNs);

            // Sustained high-volume flood pacing after initial 256 KB burst:
            // pace to ~60 Hz x 32 KB (~2 MB/s) while staying instantly interruptible on Stop/Pause.
            if (!firstInRun
                && runIOCharsInRun >= RUN_IO_BURST_ALLOWANCE_CHARS
                && runIOBuf.length() >= RUN_IO_MAX_CHUNK_CHARS
                && elapsedNs < RUN_IO_FLUSH_INTERVAL_NS) {
                long remainingNs = RUN_IO_FLUSH_INTERVAL_NS - elapsedNs;
                while (remainingNs > 0L && !stopRequested && !pauseRequested) {
                    long ms = remainingNs / 1_000_000L;
                    int ns = (int) (remainingNs % 1_000_000L);
                    try {
                        runIOLock.wait(ms, ns);
                    } catch (InterruptedException ie) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                    remainingNs = RUN_IO_FLUSH_INTERVAL_NS - (System.nanoTime() - lastRunIOFlushNs);
                }
                if (stopRequested) {
                    return;
                }
                shouldFlushNow = true;
            } else if (firstInRun
                || elapsedNs >= RUN_IO_FLUSH_INTERVAL_NS
                || (runIOCharsInRun < RUN_IO_BURST_ALLOWANCE_CHARS && runIOBuf.length() >= RUN_IO_FLUSH_THRESHOLD_CHARS)) {
                shouldFlushNow = true;
            } else if (!runIOFlushScheduled) {
                runIOFlushScheduled = true;
                shouldScheduleFlush = true;
            }
        }

        if (shouldFlushNow) {
            flushRunOutput(false);
        } else if (shouldScheduleFlush) {
            try {
                flushScheduler.schedule(new Runnable() {
                    public void run() {
                        synchronized (runIOLock) {
                            runIOFlushScheduled = false;
                        }
                        flushRunOutput(false);
                    }
                }, 16L, TimeUnit.MILLISECONDS);
            } catch (RejectedExecutionException ignored) {
                synchronized (runIOLock) {
                    runIOFlushScheduled = false;
                }
            }
        }
    }

    public static void flushRunOutput() {
        flushRunOutput(false);
    }

    public static void flushRunOutput(boolean forceEvenIfStopped) {
        if (!isActive()) return;
        synchronized (runIOFlushLock) {
            String chunk = null;
            synchronized (runIOLock) {
                if (runIOBuf.length() == 0) {
                    return;
                }
                if (stopRequested && !forceEvenIfStopped) {
                    return;
                }
                chunk = runIOBuf.toString();
                runIOBuf.setLength(0);
                lastRunIOFlushNs = System.nanoTime();
                runIOCharsInRun += chunk.length();
            }
            if (chunk != null && !chunk.isEmpty()) {
                EventSink s = sink;
                if (s != null) {
                    Map<String, Object> ev = new LinkedHashMap<String, Object>();
                    ev.put("event", "run_io");
                    ev.put("text", chunk);
                    s.emit(ev);
                }
            }
        }
    }

    public static void emitClearRunIO() {
        if (!isActive()) return;
        flushRunOutput(false);
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "clear_run_io");
        sink.emit(ev);
    }

    public static void emitMarsMessage(String text) {
        if (!isActive() || text == null) return;
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "mars_message");
        ev.put("text", text);
        sink.emit(ev);
    }

    private static DialogReply awaitReply(int reqId, BlockingQueue<DialogReply> queue, Map<String, Object> ev) {
        if (stopRequested) {
            throw new StoppedException();
        }
        flushRunOutput(false);
        pending.put(reqId, queue);
        try {
            if (stopRequested) {
                throw new StoppedException();
            }
            sink.emit(ev);
            while (true) {
                try {
                    DialogReply reply = queue.take();
                    if (reply.stopped || stopRequested) {
                        throw new StoppedException();
                    }
                    return reply;
                } catch (InterruptedException ie) {
                    if (stopRequested) {
                        throw new StoppedException();
                    }
                    // Interrupted while paused (not stopped): keep waiting cleanly
                    // so pending interactive input is not corrupted; Stop will cancel it.
                }
            }
        } finally {
            pending.remove(reqId);
        }
    }

    /**
     * Request input from the native UI (inline in Run I/O or native Liquid Glass popup sheet).
     */
    public static String requestInput(String kind, String prompt, int maxLength, boolean popup) {
        if (!isActive()) return "";
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "input_request");
        ev.put("requestId", reqId);
        ev.put("kind", kind);
        ev.put("prompt", prompt != null ? prompt : "");
        ev.put("maxLength", maxLength);
        ev.put("popup", popup);

        DialogReply reply = awaitReply(reqId, queue, ev);
        if (reply.cancelled) {
            return null;
        }
        return reply.value != null ? reply.value : "";
    }

    /**
     * Show a native macOS message dialog (syscalls 55-59). Blocks until user dismisses.
     */
    public static void showMessageDialog(String message, int messageType) {
        if (!isActive()) return;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "dialog_request");
        ev.put("requestId", reqId);
        ev.put("kind", "message");
        ev.put("message", message != null ? message : "");
        ev.put("messageType", messageType);

        awaitReply(reqId, queue, ev);
    }

    /**
     * Show a native macOS confirm dialog (syscall 50: 0=Yes, 1=No, 2=Cancel).
     */
    public static int showConfirmDialog(String message) {
        if (!isActive()) return 2;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "dialog_request");
        ev.put("requestId", reqId);
        ev.put("kind", "confirm");
        ev.put("message", message != null ? message : "");

        DialogReply reply = awaitReply(reqId, queue, ev);
        if (reply.cancelled) return 2;
        return reply.buttonIndex;
    }

    /**
     * Show a native macOS input dialog (syscalls 51-54). Returns null on Cancel, "" on empty OK.
     */
    public static String showInputDialog(String message, String expectedKind) {
        if (!isActive()) return null;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "dialog_request");
        ev.put("requestId", reqId);
        ev.put("kind", "input");
        ev.put("expectedKind", expectedKind != null ? expectedKind : "string");
        ev.put("message", message != null ? message : "");

        DialogReply reply = awaitReply(reqId, queue, ev);
        if (reply.cancelled) return null;
        return reply.value != null ? reply.value : "";
    }

    public static void resolveRequest(int requestId, String value, boolean cancelled, int buttonIndex) {
        BlockingQueue<DialogReply> q = pending.get(requestId);
        if (q != null) {
            q.offer(new DialogReply(value, cancelled, buttonIndex, false));
        }
    }

    public static void cancelAllPending() {
        stopRequested = true;
        synchronized (runIOLock) {
            runIOLock.notifyAll();
        }
        for (Map.Entry<Integer, BlockingQueue<DialogReply>> entry : pending.entrySet()) {
            entry.getValue().offer(new DialogReply(null, true, 2, true));
        }
        pending.clear();
    }
}

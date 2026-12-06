package mars.bridge;

import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Routes MARS Run I/O and interactive syscall dialogs to/from the native macOS SwiftUI frontend.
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

    private static volatile boolean active = false;
    private static volatile EventSink sink = null;
    private static volatile boolean stopRequested = false;
    private static final AtomicInteger nextRequestId = new AtomicInteger(1);
    private static final ConcurrentHashMap<Integer, BlockingQueue<DialogReply>> pending =
        new ConcurrentHashMap<Integer, BlockingQueue<DialogReply>>();

    private BridgeIO() {}

    public static void activate(EventSink eventSink) {
        sink = eventSink;
        active = true;
    }

    public static boolean isActive() {
        return active && sink != null;
    }

    public static void clearStopRequested() {
        stopRequested = false;
    }

    public static boolean isStopRequested() {
        return stopRequested;
    }

    public static void emitRunOutput(String text) {
        if (!isActive() || text == null) return;
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "run_io");
        ev.put("text", text);
        sink.emit(ev);
    }

    public static void emitClearRunIO() {
        if (!isActive()) return;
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
        for (Map.Entry<Integer, BlockingQueue<DialogReply>> entry : pending.entrySet()) {
            entry.getValue().offer(new DialogReply(null, true, 2, true));
        }
        pending.clear();
    }
}

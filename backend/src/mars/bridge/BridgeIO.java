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

    public static final class DialogReply {
        public final String value;
        public final boolean cancelled;
        public final int buttonIndex;

        public DialogReply(String value, boolean cancelled, int buttonIndex) {
            this.value = value;
            this.cancelled = cancelled;
            this.buttonIndex = buttonIndex;
        }
    }

    private static volatile boolean active = false;
    private static volatile EventSink sink = null;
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

    public static void emitRunOutput(String text) {
        if (!isActive() || text == null) return;
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "run_io");
        ev.put("text", text);
        sink.emit(ev);
    }

    public static void emitMarsMessage(String text) {
        if (!isActive() || text == null) return;
        Map<String, Object> ev = new LinkedHashMap<String, Object>();
        ev.put("event", "mars_message");
        ev.put("text", text);
        sink.emit(ev);
    }

    /**
     * Request input from the native UI (inline in Run I/O or native Liquid Glass popup sheet).
     */
    public static String requestInput(String kind, String prompt, int maxLength, boolean popup) {
        if (!isActive()) return "";
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        pending.put(reqId, queue);
        try {
            Map<String, Object> ev = new LinkedHashMap<String, Object>();
            ev.put("event", "input_request");
            ev.put("requestId", reqId);
            ev.put("kind", kind);
            ev.put("prompt", prompt != null ? prompt : "");
            ev.put("maxLength", maxLength);
            ev.put("popup", popup);
            sink.emit(ev);

            DialogReply reply = queue.take();
            if (reply.cancelled) {
                return null;
            }
            return reply.value != null ? reply.value : "";
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
            return null;
        } finally {
            pending.remove(reqId);
        }
    }

    /**
     * Show a native macOS message dialog (syscalls 55-59). Blocks until user dismisses.
     */
    public static void showMessageDialog(String message, int messageType) {
        if (!isActive()) return;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        pending.put(reqId, queue);
        try {
            Map<String, Object> ev = new LinkedHashMap<String, Object>();
            ev.put("event", "dialog_request");
            ev.put("requestId", reqId);
            ev.put("kind", "message");
            ev.put("message", message != null ? message : "");
            ev.put("messageType", messageType);
            sink.emit(ev);
            queue.take();
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
        } finally {
            pending.remove(reqId);
        }
    }

    /**
     * Show a native macOS confirm dialog (syscall 50: 0=Yes, 1=No, 2=Cancel).
     */
    public static int showConfirmDialog(String message) {
        if (!isActive()) return 2;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        pending.put(reqId, queue);
        try {
            Map<String, Object> ev = new LinkedHashMap<String, Object>();
            ev.put("event", "dialog_request");
            ev.put("requestId", reqId);
            ev.put("kind", "confirm");
            ev.put("message", message != null ? message : "");
            sink.emit(ev);
            DialogReply reply = queue.take();
            if (reply.cancelled) return 2;
            return reply.buttonIndex;
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
            return 2;
        } finally {
            pending.remove(reqId);
        }
    }

    /**
     * Show a native macOS input dialog (syscalls 51-54). Returns null on Cancel, "" on empty OK.
     */
    public static String showInputDialog(String message, String expectedKind) {
        if (!isActive()) return null;
        int reqId = nextRequestId.getAndIncrement();
        BlockingQueue<DialogReply> queue = new ArrayBlockingQueue<DialogReply>(1);
        pending.put(reqId, queue);
        try {
            Map<String, Object> ev = new LinkedHashMap<String, Object>();
            ev.put("event", "dialog_request");
            ev.put("requestId", reqId);
            ev.put("kind", "input");
            ev.put("expectedKind", expectedKind != null ? expectedKind : "string");
            ev.put("message", message != null ? message : "");
            sink.emit(ev);
            DialogReply reply = queue.take();
            if (reply.cancelled) return null;
            return reply.value != null ? reply.value : "";
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
            return null;
        } finally {
            pending.remove(reqId);
        }
    }

    public static void resolveRequest(int requestId, String value, boolean cancelled, int buttonIndex) {
        BlockingQueue<DialogReply> q = pending.get(requestId);
        if (q != null) {
            q.offer(new DialogReply(value, cancelled, buttonIndex));
        }
    }

    public static void cancelAllPending() {
        for (Map.Entry<Integer, BlockingQueue<DialogReply>> entry : pending.entrySet()) {
            entry.getValue().offer(new DialogReply(null, true, 2));
        }
        pending.clear();
    }
}

package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import javax.swing.*;

/**
 * Syscall 60: Clear the Run I/O console window.
 * Emits a clear_run_io event when running under MarsBridge.
 */
public class SyscallClearScreen extends AbstractSyscall {

    public SyscallClearScreen() {
        super(60, "ClearScreen");
    }

    @Override
    public void simulate(ProgramStatement statement) throws ProcessingException {
        if (BridgeIO.isActive()) {
            BridgeIO.emitClearRunIO();
            return;
        }
        if (Globals.getGui() == null) return;

        final JTextArea runConsole = Globals.getGui()
                .getMessagesPane()
                .getRunTextArea();

        if (runConsole != null) {
            SwingUtilities.invokeLater(new Runnable() {
                public void run() {
                    runConsole.setText("");
                }
            });
        }
    }
}

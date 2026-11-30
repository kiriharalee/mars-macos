package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallMessageDialogString extends AbstractSyscall {
    public SyscallMessageDialogString() {
        super(59, "MessageDialogString");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String message2 = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(5));
        String full = message + message2;
        if (BridgeIO.isActive()) {
            BridgeIO.showMessageDialog(full, JOptionPane.INFORMATION_MESSAGE);
        } else {
            JOptionPane.showMessageDialog(null, full, null, JOptionPane.INFORMATION_MESSAGE);
        }
    }
}

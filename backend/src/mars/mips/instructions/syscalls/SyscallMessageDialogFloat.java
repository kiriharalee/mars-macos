package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallMessageDialogFloat extends AbstractSyscall {
    public SyscallMessageDialogFloat() {
        super(57, "MessageDialogFloat");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String full = message + Float.toString(Coprocessor1.getFloatFromRegister("$f12"));
        if (BridgeIO.isActive()) {
            BridgeIO.showMessageDialog(full, JOptionPane.INFORMATION_MESSAGE);
        } else {
            JOptionPane.showMessageDialog(null, full, null, JOptionPane.INFORMATION_MESSAGE);
        }
    }
}

// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallMessageDialogInt extends AbstractSyscall {
    public SyscallMessageDialogInt() {
        super(56, "MessageDialogInt");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String full = message + Integer.toString(RegisterFile.getValue(5));
        if (BridgeIO.isActive()) {
            BridgeIO.showMessageDialog(full, JOptionPane.INFORMATION_MESSAGE);
        } else {
            JOptionPane.showMessageDialog(null, full, null, JOptionPane.INFORMATION_MESSAGE);
        }
    }
}

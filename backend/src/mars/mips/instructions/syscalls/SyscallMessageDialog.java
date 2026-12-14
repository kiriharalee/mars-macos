// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallMessageDialog extends AbstractSyscall {
    public SyscallMessageDialog() {
        super(55, "MessageDialog");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        int msgType = RegisterFile.getValue(5);
        if (msgType < 0 || msgType > 3) msgType = -1;
        if (BridgeIO.isActive()) {
            BridgeIO.showMessageDialog(message, msgType);
        } else {
            JOptionPane.showMessageDialog(null, message, null, msgType);
        }
    }
}

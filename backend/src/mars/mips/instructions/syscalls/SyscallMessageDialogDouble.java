// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import mars.simulator.*;
import javax.swing.JOptionPane;

public class SyscallMessageDialogDouble extends AbstractSyscall {
    public SyscallMessageDialogDouble() {
        super(58, "MessageDialogDouble");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        try {
            String full = message + Double.toString(Coprocessor1.getDoubleFromRegisterPair("$f12"));
            if (BridgeIO.isActive()) {
                BridgeIO.showMessageDialog(full, JOptionPane.INFORMATION_MESSAGE);
            } else {
                JOptionPane.showMessageDialog(null, full, null, JOptionPane.INFORMATION_MESSAGE);
            }
        } catch (InvalidRegisterAccessException e) {
            RegisterFile.updateRegister(5, -1);
            throw new ProcessingException(statement,
                "invalid int reg. access during double input (syscall " + this.getNumber() + ")",
                Exceptions.SYSCALL_EXCEPTION);
        }
    }
}

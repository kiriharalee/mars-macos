// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallInputDialogInt extends AbstractSyscall {
    public SyscallInputDialogInt() {
        super(51, "InputDialogInt");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String inputValue = BridgeIO.isActive()
            ? BridgeIO.showInputDialog(message, "int")
            : JOptionPane.showInputDialog(message);
        if (inputValue == null) {
            RegisterFile.updateRegister(4, 0);
            RegisterFile.updateRegister(5, -2);
        } else if (inputValue.length() == 0) {
            RegisterFile.updateRegister(4, 0);
            RegisterFile.updateRegister(5, -3);
        } else {
            try {
                int i = Integer.parseInt(inputValue.trim());
                RegisterFile.updateRegister(4, i);
                RegisterFile.updateRegister(5, 0);
            } catch (NumberFormatException e) {
                RegisterFile.updateRegister(4, 0);
                RegisterFile.updateRegister(5, -1);
            }
        }
    }
}

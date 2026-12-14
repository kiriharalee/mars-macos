// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import mars.simulator.*;
import javax.swing.JOptionPane;

public class SyscallInputDialogDouble extends AbstractSyscall {
    public SyscallInputDialogDouble() {
        super(53, "InputDialogDouble");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String inputValue = BridgeIO.isActive()
            ? BridgeIO.showInputDialog(message, "double")
            : JOptionPane.showInputDialog(message);
        try {
            Coprocessor1.setRegisterPairToDouble(0, 0.0);
            if (inputValue == null) {
                RegisterFile.updateRegister(5, -2);
            } else if (inputValue.length() == 0) {
                RegisterFile.updateRegister(5, -3);
            } else {
                double d = Double.parseDouble(inputValue.trim());
                Coprocessor1.setRegisterPairToDouble(0, d);
                RegisterFile.updateRegister(5, 0);
            }
        } catch (InvalidRegisterAccessException e) {
            RegisterFile.updateRegister(5, -1);
            throw new ProcessingException(statement,
                "invalid int reg. access during double input (syscall " + this.getNumber() + ")",
                Exceptions.SYSCALL_EXCEPTION);
        } catch (NumberFormatException e) {
            RegisterFile.updateRegister(5, -1);
        }
    }
}

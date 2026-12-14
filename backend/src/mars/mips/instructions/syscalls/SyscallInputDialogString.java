// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallInputDialogString extends AbstractSyscall {
    public SyscallInputDialogString() {
        super(54, "InputDialogString");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = SyscallConfirmDialog.readNullTerminated(statement, RegisterFile.getValue(4));
        String inputString = BridgeIO.isActive()
            ? BridgeIO.showInputDialog(message, "string")
            : JOptionPane.showInputDialog(message);
        int byteAddress = RegisterFile.getValue(5);
        int maxLength = RegisterFile.getValue(6);
        try {
            if (inputString == null) {
                RegisterFile.updateRegister(5, -2);
            } else if (inputString.length() == 0) {
                RegisterFile.updateRegister(5, -3);
            } else if (maxLength <= 0) {
                RegisterFile.updateRegister(5, -4);
            } else {
                for (int index = 0; (index < inputString.length()) && (index < maxLength - 1); index++) {
                    Globals.memory.setByte(byteAddress + index, inputString.charAt(index));
                }
                if (inputString.length() < maxLength - 1) {
                    Globals.memory.setByte(byteAddress + Math.min(inputString.length(), maxLength - 2), '\n');
                }
                Globals.memory.setByte(byteAddress + Math.min(inputString.length() + 1, maxLength - 1), 0);
                if (inputString.length() > maxLength - 1) {
                    RegisterFile.updateRegister(5, -4);
                } else {
                    RegisterFile.updateRegister(5, 0);
                }
            }
        } catch (AddressErrorException e) {
            throw new ProcessingException(statement, e);
        }
    }
}

// Adapted from MARS 4.5. Copyright (c) 2003-2008,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import javax.swing.JOptionPane;

public class SyscallConfirmDialog extends AbstractSyscall {
    public SyscallConfirmDialog() {
        super(50, "ConfirmDialog");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        String message = readNullTerminated(statement, RegisterFile.getValue(4));
        int result = BridgeIO.isActive()
            ? BridgeIO.showConfirmDialog(message)
            : JOptionPane.showConfirmDialog(null, message);
        RegisterFile.updateRegister(4, result);
    }

    static String readNullTerminated(ProgramStatement statement, int byteAddress) throws ProcessingException {
        StringBuilder sb = new StringBuilder();
        try {
            byte b = (byte) Globals.memory.getByte(byteAddress);
            while (b != 0) {
                sb.append((char) (b & 0xFF));
                byteAddress++;
                b = (byte) Globals.memory.getByte(byteAddress);
            }
        } catch (AddressErrorException e) {
            throw new ProcessingException(statement, e);
        }
        return sb.toString();
    }
}

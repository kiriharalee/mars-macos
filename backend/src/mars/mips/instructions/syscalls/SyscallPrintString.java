// Adapted from MARS 4.5. Copyright (c) 2003-2006,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.mips.instructions.syscalls;

import mars.*;
import mars.bridge.BridgeIO;
import mars.mips.hardware.*;
import mars.util.*;

/**
 * Service to display string stored starting at address in $a0 onto the console.
 * Batches bytes into a StringBuilder (flushing every 4096 chars and at NUL)
 * instead of emitting one RPC event per character.
 */
public class SyscallPrintString extends AbstractSyscall {
    private static final int FLUSH_THRESHOLD = 4096;

    public SyscallPrintString() {
        super(4, "PrintString");
    }

    public void simulate(ProgramStatement statement) throws ProcessingException {
        int byteAddress = RegisterFile.getValue(4);
        StringBuilder sb = new StringBuilder(128);
        try {
            int b = Globals.memory.getByte(byteAddress) & 0xFF;
            while (b != 0) {
                sb.append((char) b);
                if (sb.length() >= FLUSH_THRESHOLD) {
                    if (BridgeIO.isStopRequested()) {
                        throw new BridgeIO.StoppedException();
                    }
                    SystemIO.printString(sb.toString());
                    sb.setLength(0);
                }
                byteAddress++;
                b = Globals.memory.getByte(byteAddress) & 0xFF;
            }
            if (sb.length() > 0) {
                SystemIO.printString(sb.toString());
            }
        } catch (AddressErrorException e) {
            if (sb.length() > 0) {
                SystemIO.printString(sb.toString());
            }
            throw new ProcessingException(statement, e);
        }
    }
}

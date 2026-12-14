// Adapted from MARS 4.5. Copyright (c) 2003-2013,  Pete Sanderson and Kenneth Vollmar
// SPDX-License-Identifier: MIT
// See licenses/MARSlicense.txt for the upstream notice.
package mars.util;

import mars.*;
import mars.bridge.BridgeIO;
import java.io.*;
import java.nio.charset.StandardCharsets;
import javax.swing.*;
import java.util.*;

/**
 * MARS SystemIO with MarsBridge hook for native macOS SwiftUI frontend while preserving
 * 100% compatibility with standard MARS file descriptors, CLI mode, and Swing GUI mode.
 */
public class SystemIO {
    public static final int SYSCALL_BUFSIZE = 128;
    public static final int SYSCALL_MAXFILES = 32;
    public static String fileErrorString = new String("File operation OK");

    private static final int O_RDONLY = 0x00000000;
    private static final int O_WRONLY = 0x00000001;
    private static final int O_RDWR   = 0x00000002;
    private static final int O_APPEND = 0x00000008;
    private static final int O_CREAT  = 0x00000200;
    private static final int O_TRUNC  = 0x00000400;
    private static final int O_EXCL   = 0x00000800;

    private static final int STDIN  = 0;
    private static final int STDOUT = 1;
    private static final int STDERR = 2;

    private static volatile File workingDirectory = new File(System.getProperty("user.home", "."));
    private static BufferedReader inputReader = null;

    public static void setWorkingDirectory(File dir) {
        if (dir != null && dir.isDirectory()) {
            workingDirectory = dir;
        }
    }

    public static File getWorkingDirectory() {
        return workingDirectory;
    }

    public static int readInteger(int serviceNumber) {
        String input = "0";
        if (BridgeIO.isActive()) {
            boolean popup = Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT);
            String prompt = popup ? ("Enter an integer value (syscall " + serviceNumber + ")") : "Enter an integer";
            input = BridgeIO.requestInput("int", prompt, -1, popup);
            if (input == null) {
                throw new NumberFormatException("Input cancelled");
            }
            if (popup) {
                BridgeIO.emitRunOutput(Globals.userInputAlert + input + "\n");
            }
        } else if (Globals.getGui() == null) {
            try {
                input = getInputReader().readLine();
            } catch (IOException e) {}
        } else {
            if (Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT)) {
                input = Globals.getGui().getMessagesPane().getInputString(
                    "Enter an integer value (syscall " + serviceNumber + ")");
            } else {
                input = Globals.getGui().getMessagesPane().getInputString(-1);
            }
        }
        return Integer.parseInt(input.trim());
    }

    public static float readFloat(int serviceNumber) {
        String input = "0";
        if (BridgeIO.isActive()) {
            boolean popup = Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT);
            String prompt = popup ? ("Enter a float value (syscall " + serviceNumber + ")") : "Enter a float";
            input = BridgeIO.requestInput("float", prompt, -1, popup);
            if (input == null) {
                throw new NumberFormatException("Input cancelled");
            }
            if (popup) {
                BridgeIO.emitRunOutput(Globals.userInputAlert + input + "\n");
            }
        } else if (Globals.getGui() == null) {
            try {
                input = getInputReader().readLine();
            } catch (IOException e) {}
        } else {
            if (Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT)) {
                input = Globals.getGui().getMessagesPane().getInputString(
                    "Enter a float value (syscall " + serviceNumber + ")");
            } else {
                input = Globals.getGui().getMessagesPane().getInputString(-1);
            }
        }
        return Float.parseFloat(input.trim());
    }

    public static double readDouble(int serviceNumber) {
        String input = "0";
        if (BridgeIO.isActive()) {
            boolean popup = Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT);
            String prompt = popup ? ("Enter a double value (syscall " + serviceNumber + ")") : "Enter a double";
            input = BridgeIO.requestInput("double", prompt, -1, popup);
            if (input == null) {
                throw new NumberFormatException("Input cancelled");
            }
            if (popup) {
                BridgeIO.emitRunOutput(Globals.userInputAlert + input + "\n");
            }
        } else if (Globals.getGui() == null) {
            try {
                input = getInputReader().readLine();
            } catch (IOException e) {}
        } else {
            if (Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT)) {
                input = Globals.getGui().getMessagesPane().getInputString(
                    "Enter a double value (syscall " + serviceNumber + ")");
            } else {
                input = Globals.getGui().getMessagesPane().getInputString(-1);
            }
        }
        return Double.parseDouble(input.trim());
    }

    public static void printString(String string) {
        if (BridgeIO.isActive()) {
            BridgeIO.emitRunOutput(string);
        } else if (Globals.getGui() == null) {
            System.out.print(string);
        } else {
            Globals.getGui().getMessagesPane().postRunMessage(string);
        }
    }

    public static String readString(int serviceNumber, int maxLength) {
        String input = "";
        if (BridgeIO.isActive()) {
            boolean popup = Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT);
            String prompt = popup
                ? ("Enter a string of maximum length " + maxLength + " (syscall " + serviceNumber + ")")
                : ("Enter a string (max " + maxLength + " chars)");
            String raw = BridgeIO.requestInput("string", prompt, maxLength, popup);
            input = (raw == null) ? "" : raw;
            if (input.endsWith("\n")) {
                input = input.substring(0, input.length() - 1);
            }
            if (popup) {
                BridgeIO.emitRunOutput(Globals.userInputAlert + input + "\n");
            }
        } else if (Globals.getGui() == null) {
            try {
                input = getInputReader().readLine();
            } catch (IOException e) {}
        } else {
            if (Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT)) {
                input = Globals.getGui().getMessagesPane().getInputString(
                    "Enter a string of maximum length " + maxLength
                    + " (syscall " + serviceNumber + ")");
            } else {
                input = Globals.getGui().getMessagesPane().getInputString(maxLength);
                if (input.endsWith("\n")) {
                    input = input.substring(0, input.length() - 1);
                }
            }
        }

        if (input == null) return "";
        if (input.length() > maxLength) {
            return (maxLength <= 0) ? "" : input.substring(0, maxLength);
        } else {
            return input;
        }
    }

    public static int readChar(int serviceNumber) {
        String input = "0";
        int returnValue = 0;
        if (BridgeIO.isActive()) {
            boolean popup = Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT);
            String prompt = popup ? ("Enter a character value (syscall " + serviceNumber + ")") : "Enter a character";
            String raw = BridgeIO.requestInput("char", prompt, 1, popup);
            input = (raw == null) ? "" : raw;
            if (popup) {
                BridgeIO.emitRunOutput(Globals.userInputAlert + input + "\n");
            }
        } else if (Globals.getGui() == null) {
            try {
                input = getInputReader().readLine();
            } catch (IOException e) {}
        } else {
            if (Globals.getSettings().getBooleanSetting(Settings.POPUP_SYSCALL_INPUT)) {
                input = Globals.getGui().getMessagesPane().getInputString(
                    "Enter a character value (syscall " + serviceNumber + ")");
            } else {
                input = Globals.getGui().getMessagesPane().getInputString(1);
            }
        }
        try {
            returnValue = (int) (input.charAt(0));
        } catch (IndexOutOfBoundsException e) {
            throw e;
        }
        return returnValue;
    }

    public static int writeToFile(int fd, byte[] myBuffer, int lengthRequested) {
        if ((fd == STDOUT || fd == STDERR) && BridgeIO.isActive()) {
            int len = Math.max(0, Math.min(lengthRequested, myBuffer.length));
            String data = new String(myBuffer, 0, len, StandardCharsets.UTF_8);
            BridgeIO.emitRunOutput(data);
            return len;
        }
        if ((fd == STDOUT || fd == STDERR) && Globals.getGui() != null) {
            int len = Math.max(0, Math.min(lengthRequested, myBuffer.length));
            String data = new String(myBuffer, 0, len, StandardCharsets.UTF_8);
            Globals.getGui().getMessagesPane().postRunMessage(data);
            return data.length();
        }
        if (!FileIOData.fdInUse(fd, 1)) {
            fileErrorString = new String("File descriptor " + fd + " is not open for writing");
            return -1;
        }
        OutputStream outputStream = (OutputStream) FileIOData.getStreamInUse(fd);
        try {
            for (int ii = 0; ii < lengthRequested; ii++) {
                outputStream.write(myBuffer[ii]);
            }
            outputStream.flush();
        } catch (IOException e) {
            fileErrorString = new String("IO Exception on write of file with fd " + fd);
            return -1;
        } catch (IndexOutOfBoundsException e) {
            fileErrorString = new String("IndexOutOfBoundsException on write of file with fd" + fd);
            return -1;
        }
        return lengthRequested;
    }

    public static int readFromFile(int fd, byte[] myBuffer, int lengthRequested) {
        int retValue = -1;
        if (fd == STDIN && BridgeIO.isActive()) {
            String input = BridgeIO.requestInput("string", "STDIN read (" + lengthRequested + " bytes)", lengthRequested, false);
            if (input == null) input = "";
            if (!input.endsWith("\n") && input.length() < lengthRequested) {
                input = input + "\n";
            }
            byte[] bytesRead = input.getBytes(StandardCharsets.UTF_8);
            int limit = Math.max(0, Math.min(lengthRequested, myBuffer.length));
            int count = Math.min(limit, bytesRead.length);
            for (int i = 0; i < myBuffer.length; i++) {
                myBuffer[i] = (i < count) ? bytesRead[i] : 0;
            }
            return count;
        }
        if (fd == STDIN && Globals.getGui() != null) {
            String input = Globals.getGui().getMessagesPane().getInputString(lengthRequested);
            byte[] bytesRead = input.getBytes(StandardCharsets.UTF_8);
            for (int i = 0; i < myBuffer.length; i++) {
                myBuffer[i] = (i < bytesRead.length) ? bytesRead[i] : 0;
            }
            return Math.min(myBuffer.length, bytesRead.length);
        }
        if (!FileIOData.fdInUse(fd, 0)) {
            fileErrorString = new String("File descriptor " + fd + " is not open for reading");
            return -1;
        }
        InputStream inputStream = (InputStream) FileIOData.getStreamInUse(fd);
        try {
            retValue = inputStream.read(myBuffer, 0, lengthRequested);
            if (retValue == -1) {
                retValue = 0;
            }
        } catch (IOException e) {
            fileErrorString = new String("IO Exception on read of file with fd " + fd);
            return -1;
        } catch (IndexOutOfBoundsException e) {
            fileErrorString = new String("IndexOutOfBoundsException on read of file with fd " + fd);
            return -1;
        }
        return retValue;
    }

    public static int openFile(String filename, int flags) {
        int retValue = -1;
        FileInputStream inputStream;
        FileOutputStream outputStream;

        File targetFile = new File(filename);
        if (!targetFile.isAbsolute()) {
            File wd = workingDirectory;
            if (wd != null) {
                targetFile = new File(wd, filename);
            }
        }
        String resolvedPath = targetFile.getPath();

        int fdToUse = FileIOData.nowOpening(resolvedPath, flags);
        retValue = fdToUse;
        if (fdToUse < 0) {
            return -1;
        }
        if (flags == O_RDONLY) {
            try {
                inputStream = new FileInputStream(targetFile);
                FileIOData.setStreamInUse(fdToUse, inputStream);
            } catch (FileNotFoundException e) {
                FileIOData.close(fdToUse);
                fileErrorString = new String("File " + filename + " not found, open for input.");
                retValue = -1;
            }
        } else if ((flags & O_WRONLY) != 0) {
            try {
                outputStream = new FileOutputStream(targetFile, ((flags & O_APPEND) != 0));
                FileIOData.setStreamInUse(fdToUse, outputStream);
            } catch (FileNotFoundException e) {
                FileIOData.close(fdToUse);
                fileErrorString = new String("File " + filename + " not found, open for output.");
                retValue = -1;
            }
        }
        return retValue;
    }

    public static void closeFile(int fd) {
        FileIOData.close(fd);
    }

    public static void resetFiles() {
        FileIOData.resetFiles();
    }

    public static String getFileErrorMessage() {
        return fileErrorString;
    }

    private static BufferedReader getInputReader() {
        if (inputReader == null) {
            inputReader = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        }
        return inputReader;
    }

    private static class FileIOData {
        private static String[] fileNames = new String[SYSCALL_MAXFILES];
        private static int[] fileFlags = new int[SYSCALL_MAXFILES];
        private static Object[] streams = new Object[SYSCALL_MAXFILES];

        private static synchronized void resetFiles() {
            for (int i = 0; i < SYSCALL_MAXFILES; i++) {
                close(i);
            }
            setupStdio();
        }

        private static synchronized void setupStdio() {
            fileNames[STDIN]  = "STDIN";
            fileNames[STDOUT] = "STDOUT";
            fileNames[STDERR] = "STDERR";
            fileFlags[STDIN]  = SystemIO.O_RDONLY;
            fileFlags[STDOUT] = SystemIO.O_WRONLY;
            fileFlags[STDERR] = SystemIO.O_WRONLY;
            streams[STDIN]  = System.in;
            streams[STDOUT] = System.out;
            streams[STDERR] = System.err;
            System.out.flush();
            System.err.flush();
        }

        private static synchronized void setStreamInUse(int fd, Object s) {
            if (fd >= 0 && fd < SYSCALL_MAXFILES) {
                streams[fd] = s;
            }
        }

        private static synchronized Object getStreamInUse(int fd) {
            if (fd < 0 || fd >= SYSCALL_MAXFILES) return null;
            return streams[fd];
        }

        private static synchronized boolean filenameInUse(String requestedFilename) {
            for (int i = 0; i < SYSCALL_MAXFILES; i++) {
                if (fileNames[i] != null && fileNames[i].equals(requestedFilename)) {
                    return true;
                }
            }
            return false;
        }

        private static synchronized boolean fdInUse(int fd, int flag) {
            if (fd < 0 || fd >= SYSCALL_MAXFILES) {
                return false;
            } else if (fileNames[fd] != null && fileFlags[fd] == 0 && flag == 0) {
                return true;
            } else if (fileNames[fd] != null && ((fileFlags[fd] & flag & O_WRONLY) == O_WRONLY)) {
                return true;
            }
            return false;
        }

        private static synchronized void close(int fd) {
            if (fd <= STDERR || fd >= SYSCALL_MAXFILES)
                return;
            fileNames[fd] = null;
            if (streams[fd] != null) {
                int keepFlag = fileFlags[fd];
                Object keepStream = streams[fd];
                fileFlags[fd] = -1;
                streams[fd] = null;
                try {
                    if (keepFlag == O_RDONLY)
                        ((FileInputStream) keepStream).close();
                    else
                        ((FileOutputStream) keepStream).close();
                } catch (IOException ioe) {}
            } else {
                fileFlags[fd] = -1;
            }
        }

        private static synchronized int nowOpening(String filename, int flag) {
            int i = 0;
            if (filenameInUse(filename)) {
                fileErrorString = new String("File name " + filename + " is already open.");
                return -1;
            }
            if (flag != O_RDONLY && flag != O_WRONLY && flag != (O_WRONLY | O_APPEND)) {
                fileErrorString = new String("File name " + filename + " has unknown requested opening flag");
                return -1;
            }
            while (i < SYSCALL_MAXFILES && fileNames[i] != null) {
                i++;
            }
            if (i >= SYSCALL_MAXFILES) {
                fileErrorString = new String("File name " + filename + " exceeds maximum open file limit of " + SYSCALL_MAXFILES);
                return -1;
            }
            fileNames[i] = new String(filename);
            fileFlags[i] = flag;
            fileErrorString = new String("File operation OK");
            return i;
        }
    }
}

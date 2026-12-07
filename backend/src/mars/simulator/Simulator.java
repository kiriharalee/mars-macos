package mars.simulator;

import mars.*;
import mars.bridge.BridgeIO;
import mars.venus.*;
import mars.util.*;
import mars.mips.hardware.*;
import mars.mips.instructions.*;
import java.util.*;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import javax.swing.*;
import java.awt.event.*;

/*
Copyright (c) 2003-2010,  Pete Sanderson and Kenneth Vollmar

Developed by Pete Sanderson (psanderson@otterbein.edu)
and Kenneth Vollmar (kenvollmar@missouristate.edu)

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject
to the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

(MIT license, http://www.opensource.org/licenses/mit-license.html)
 */

/**
 * Used to simulate the execution of an assembled MIPS program.
 * Hardened override fixing volatile/local SimThread race on stop/pause,
 * exposing lastReturnReason, interrupting blocked sleeps, and cleanly
 * propagating BridgeIO.StoppedException without firing MIPS exceptions.
 */
public class Simulator extends Observable {
    private volatile SimThread simulatorThread;
    private final Object simThreadLock = new Object();
    private boolean pendingStop = false;
    private volatile int lastReturnReason = NORMAL_TERMINATION;
    private static Simulator simulator = null;  // Singleton object
    private static Runnable interactiveGUIUpdater = null;

    public static final int NO_DEVICE = 0;
    public static volatile int externalInterruptingDevice = NO_DEVICE;

    /** various reasons for simulate to end... */
    public static final int BREAKPOINT = 1;
    public static final int EXCEPTION  = 2;
    public static final int MAX_STEPS  = 3;  // includes step mode (where maxSteps is 1)
    public static final int NORMAL_TERMINATION = 4;
    public static final int CLIFF_TERMINATION = 5; // run off bottom of program
    public static final int PAUSE_OR_STOP = 6;

    /**
     * Returns the Simulator object
     *
     * @return the Simulator object in use
     */
    public static Simulator getInstance() {
        if (simulator == null) {
            simulator = new Simulator();
        }
        return simulator;
    }

    private Simulator() {
        simulatorThread = null;
        if (Globals.getGui() != null) {
            interactiveGUIUpdater = new UpdateGUI();
        }
    }

    /**
     * Returns the return reason from the most recent completed simulation.
     */
    public int getLastReturnReason() {
        return lastReturnReason;
    }

    /**
     * Clears any pending stop/pause signal prior to launching a new simulation run.
     */
    public void clearPendingStop() {
        synchronized (simThreadLock) {
            this.pendingStop = false;
        }
    }

    /**
     * Determine whether or not the next instruction to be executed is in a "delay slot".
     */
    public static boolean inDelaySlot() {
        return DelayedBranch.isTriggered();
    }

    /**
     * Simulate execution of given MIPS program. It must have already been assembled.
     */
    public boolean simulate(MIPSprogram p, int pc, int maxSteps, int[] breakPoints, AbstractAction actor) throws ProcessingException {
        final SimThread thread = new SimThread(p, pc, maxSteps, breakPoints, actor);
        synchronized (simThreadLock) {
            if (this.pendingStop) {
                this.pendingStop = false;
                this.lastReturnReason = PAUSE_OR_STOP;
                return false;
            }
            this.simulatorThread = thread;
            thread.start();
        }

        // Condition should only be true if run from command-line/bridge instead of Swing GUI.
        // If so, wait until execution thread is finished.
        if (actor == null) {
            try {
                thread.get(); // join worker thread
                thread.awaitConstructDone(); // ensure construct() finished even if interrupt() cleared SwingWorker's threadVar
                ProcessingException pe = thread.pe;
                RuntimeException re = thread.runtimeException;
                boolean done = thread.done;
                this.lastReturnReason = thread.constructReturnReason;
                if (done) {
                    SystemIO.resetFiles(); // close any files opened in MIPS program
                }
                if (re != null) {
                    throw re;
                }
                if (pe != null) {
                    throw pe;
                }
                return done;
            } finally {
                synchronized (simThreadLock) {
                    if (this.simulatorThread == thread) {
                        this.simulatorThread = null;
                    }
                }
            }
        }
        return true;
    }

    /**
     * Signal the execution thread to stop/pause gracefully and interrupt blocked sleeps.
     * Safe to invoke multiple times (e.g. Pause followed by Stop while blocked on I/O).
     */
    public void stopExecution(AbstractAction actor) {
        SimThread t;
        synchronized (simThreadLock) {
            t = this.simulatorThread;
            if (t == null) {
                this.pendingStop = true;
            }
        }
        if (t != null) {
            t.setStop(actor);
            for (StopListener l : stopListeners) {
                l.stopped(this);
            }
            t.interruptWorker();
        }
    }

    public interface StopListener {
        void stopped(Simulator s);
    }

    private final CopyOnWriteArrayList<StopListener> stopListeners = new CopyOnWriteArrayList<StopListener>();

    public void addStopListener(StopListener l) {
        stopListeners.add(l);
    }

    public void removeStopListener(StopListener l) {
        stopListeners.remove(l);
    }

    private void notifyObserversOfExecutionStart(int maxSteps, int programCounter) {
        this.setChanged();
        this.notifyObservers(new SimulatorNotice(SimulatorNotice.SIMULATOR_START,
            maxSteps, RunSpeedPanel.getInstance().getRunSpeed(), programCounter));
    }

    private void notifyObserversOfExecutionStop(int maxSteps, int programCounter) {
        this.setChanged();
        this.notifyObservers(new SimulatorNotice(SimulatorNotice.SIMULATOR_STOP,
            maxSteps, RunSpeedPanel.getInstance().getRunSpeed(), programCounter));
    }

    class SimThread extends SwingWorker {
        private MIPSprogram p;
        private int pc, maxSteps;
        private int[] breakPoints;
        private volatile boolean done;
        private volatile ProcessingException pe;
        private volatile RuntimeException runtimeException;
        private volatile boolean stop = false;
        private volatile AbstractAction stopper;
        private AbstractAction starter;
        private volatile int constructReturnReason;
        private volatile Thread workerThread;
        private final CountDownLatch constructDone = new CountDownLatch(1);

        SimThread(MIPSprogram p, int pc, int maxSteps, int[] breakPoints, AbstractAction starter) {
            super(Globals.getGui() != null);
            this.p = p;
            this.pc = pc;
            this.maxSteps = maxSteps;
            this.breakPoints = breakPoints;
            this.done = false;
            this.pe = null;
            this.runtimeException = null;
            this.starter = starter;
            this.stopper = null;
            this.constructReturnReason = NORMAL_TERMINATION;
        }

        public void setStop(AbstractAction actor) {
            stop = true;
            stopper = actor;
        }

        public void interruptWorker() {
            super.interrupt();
            Thread wt = this.workerThread;
            if (wt != null) {
                wt.interrupt();
            }
        }

        void awaitConstructDone() {
            boolean interrupted = false;
            while (true) {
                try {
                    constructDone.await();
                    break;
                } catch (InterruptedException ie) {
                    interrupted = true;
                }
            }
            if (interrupted) {
                Thread.currentThread().interrupt();
            }
        }

        public Object construct() {
            this.workerThread = Thread.currentThread();
            try {
                return runSimulation();
            } finally {
                this.workerThread = null;
                Simulator.this.lastReturnReason = this.constructReturnReason;
                constructDone.countDown();
            }
        }

        private Object runSimulation() {
            Thread.currentThread().setPriority(Thread.NORM_PRIORITY - 1);
            Thread.yield();

            if (breakPoints == null || breakPoints.length == 0) {
                breakPoints = null;
            } else {
                Arrays.sort(breakPoints);
            }

            Simulator.getInstance().notifyObserversOfExecutionStart(maxSteps, pc);

            RegisterFile.initializeProgramCounter(pc);
            ProgramStatement statement = null;
            try {
                statement = Globals.memory.getStatement(RegisterFile.getProgramCounter());
            } catch (AddressErrorException e) {
                ErrorList el = new ErrorList();
                el.add(new ErrorMessage((MIPSprogram) null, 0, 0,
                    "invalid program counter value: " + Binary.intToHexString(RegisterFile.getProgramCounter())));
                this.pe = new ProcessingException(el, e);
                Coprocessor0.updateRegister(Coprocessor0.EPC, RegisterFile.getProgramCounter());
                this.constructReturnReason = EXCEPTION;
                this.done = true;
                SystemIO.resetFiles();
                Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                return done;
            }

            int steps = 0;
            int pc = 0;

            while (statement != null) {
                if (stop) {
                    this.constructReturnReason = PAUSE_OR_STOP;
                    this.done = false;
                    Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, RegisterFile.getProgramCounter());
                    return done;
                }

                pc = RegisterFile.getProgramCounter();
                RegisterFile.incrementPC();

                synchronized (Globals.memoryAndRegistersLock) {
                    try {
                        if (Simulator.externalInterruptingDevice != NO_DEVICE) {
                            int deviceInterruptCode = externalInterruptingDevice;
                            Simulator.externalInterruptingDevice = NO_DEVICE;
                            throw new ProcessingException(statement, "External Interrupt", deviceInterruptCode);
                        }
                        BasicInstruction instruction = (BasicInstruction) statement.getInstruction();
                        if (instruction == null) {
                            throw new ProcessingException(statement,
                                "undefined instruction (" + Binary.intToHexString(statement.getBinaryStatement()) + ")",
                                Exceptions.RESERVED_INSTRUCTION_EXCEPTION);
                        }
                        instruction.getSimulationCode().simulate(statement);

                        if (Globals.getSettings().getBackSteppingEnabled()) {
                            Globals.program.getBackStepper().addDoNothing(pc);
                        }
                    } catch (BridgeIO.StoppedException se) {
                        this.constructReturnReason = PAUSE_OR_STOP;
                        this.done = false;
                        this.runtimeException = se;
                        Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                        return done;
                    } catch (ProcessingException pe) {
                        if (pe.errors() == null) {
                            this.constructReturnReason = NORMAL_TERMINATION;
                            this.done = true;
                            SystemIO.resetFiles();
                            Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                            return done;
                        } else {
                            ProgramStatement exceptionHandler = null;
                            try {
                                exceptionHandler = Globals.memory.getStatement(Memory.exceptionHandlerAddress);
                            } catch (AddressErrorException aee) {}
                            if (exceptionHandler != null) {
                                RegisterFile.setProgramCounter(Memory.exceptionHandlerAddress);
                            } else {
                                this.constructReturnReason = EXCEPTION;
                                this.pe = pe;
                                this.done = true;
                                SystemIO.resetFiles();
                                Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                                return done;
                            }
                        }
                    } catch (RuntimeException re) {
                        this.constructReturnReason = EXCEPTION;
                        this.done = true;
                        this.runtimeException = re;
                        SystemIO.resetFiles();
                        Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                        return done;
                    }
                }

                if (DelayedBranch.isTriggered()) {
                    RegisterFile.setProgramCounter(DelayedBranch.getBranchTargetAddress());
                    DelayedBranch.clear();
                } else if (DelayedBranch.isRegistered()) {
                    DelayedBranch.trigger();
                }

                if (stop) {
                    this.constructReturnReason = PAUSE_OR_STOP;
                    this.done = false;
                    Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                    return done;
                }

                if ((breakPoints != null) &&
                    (Arrays.binarySearch(breakPoints, RegisterFile.getProgramCounter()) >= 0)) {
                    this.constructReturnReason = BREAKPOINT;
                    this.done = false;
                    Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                    return done;
                }

                if (maxSteps > 0) {
                    steps++;
                    if (steps >= maxSteps) {
                        this.constructReturnReason = MAX_STEPS;
                        this.done = false;
                        Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                        return done;
                    }
                }

                if (interactiveGUIUpdater != null && maxSteps != 1 &&
                    RunSpeedPanel.getInstance().getRunSpeed() < RunSpeedPanel.UNLIMITED_SPEED) {
                    SwingUtilities.invokeLater(interactiveGUIUpdater);
                }
                if (Globals.getGui() != null || Globals.runSpeedPanelExists) {
                    if (maxSteps != 1 &&
                        RunSpeedPanel.getInstance().getRunSpeed() < RunSpeedPanel.UNLIMITED_SPEED) {
                        try {
                            Thread.sleep((int) (1000 / RunSpeedPanel.getInstance().getRunSpeed()));
                        } catch (InterruptedException e) {
                            if (stop) {
                                this.constructReturnReason = PAUSE_OR_STOP;
                                this.done = false;
                                Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                                return done;
                            }
                        }
                    }
                }

                try {
                    statement = Globals.memory.getStatement(RegisterFile.getProgramCounter());
                } catch (AddressErrorException e) {
                    ErrorList el = new ErrorList();
                    el.add(new ErrorMessage((MIPSprogram) null, 0, 0,
                        "invalid program counter value: " + Binary.intToHexString(RegisterFile.getProgramCounter())));
                    this.pe = new ProcessingException(el, e);
                    Coprocessor0.updateRegister(Coprocessor0.EPC, RegisterFile.getProgramCounter());
                    this.constructReturnReason = EXCEPTION;
                    this.done = true;
                    SystemIO.resetFiles();
                    Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
                    return done;
                }
            }

            if (DelayedBranch.isTriggered() || DelayedBranch.isRegistered()) {
                DelayedBranch.clear();
            }

            this.constructReturnReason = CLIFF_TERMINATION;
            this.done = true;
            SystemIO.resetFiles();
            Simulator.getInstance().notifyObserversOfExecutionStop(maxSteps, pc);
            return done;
        }

        public void finished() {
            if (Globals.getGui() == null) {
                return;
            }
            String starterName = (String) starter.getValue(AbstractAction.NAME);
            if ("Step".equals(starterName)) {
                ((RunStepAction) starter).stepped(done, constructReturnReason, pe);
            }
            if ("Go".equals(starterName)) {
                if (done) {
                    ((RunGoAction) starter).stopped(pe, constructReturnReason);
                } else if (constructReturnReason == BREAKPOINT) {
                    ((RunGoAction) starter).paused(done, constructReturnReason, pe);
                } else if (stopper != null) {
                    String stopperName = (String) stopper.getValue(AbstractAction.NAME);
                    if ("Pause".equals(stopperName)) {
                        ((RunGoAction) starter).paused(done, constructReturnReason, pe);
                    } else if ("Stop".equals(stopperName)) {
                        ((RunGoAction) starter).stopped(pe, constructReturnReason);
                    }
                }
            }
        }
    }

    private class UpdateGUI implements Runnable {
        public void run() {
            if (Globals.getGui().getRegistersPane().getSelectedComponent() ==
                Globals.getGui().getMainPane().getExecutePane().getRegistersWindow()) {
                Globals.getGui().getMainPane().getExecutePane().getRegistersWindow().updateRegisters();
            } else {
                Globals.getGui().getMainPane().getExecutePane().getCoprocessor1Window().updateRegisters();
            }
            Globals.getGui().getMainPane().getExecutePane().getDataSegmentWindow().updateValues();
            Globals.getGui().getMainPane().getExecutePane().getTextSegmentWindow().setCodeHighlighting(true);
            Globals.getGui().getMainPane().getExecutePane().getTextSegmentWindow().highlightStepAtPC();
        }
    }
}

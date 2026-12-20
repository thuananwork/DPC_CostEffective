package common;

import ca.pfv.spmf.tools.MemoryLogger;

/** Measures repeated sampling in a fresh JVM. */
public final class MemoryLoggerDiagnostic {
    private static volatile double sink;

    public static void main(String[] args) {
        measure("warmup", 10_000_000);
        measure("measured", 10_000_000);
        measure("measured", 39_000_000);
    }

    private static void measure(String phase, int calls) {
        MemoryLogger logger = MemoryLogger.getInstance();
        logger.reset();
        double total = 0;
        long start = System.nanoTime();
        for (int index = 0; index < calls; index++) {
            total += logger.checkMemory();
        }
        long nanos = System.nanoTime() - start;
        sink = total;
        System.out.println(phase + "," + calls + "," + nanos);
    }
}

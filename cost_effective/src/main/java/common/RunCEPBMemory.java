package common;

import java.lang.reflect.Field;
import ca.pfv.spmf.algorithms.sequentialpatterns.cost.AlgoCEPM;

/** Runs baseline CEPB with results retained in memory. */
public final class RunCEPBMemory {
    private RunCEPBMemory() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 4 || args.length > 5) {
            throw new IllegalArgumentException(
                    "Usage: RunCEPBMemory <input> <minsup> <maxcost> <minOccupancy> [lowerBound=1]");
        }
        String lowerBound = args.length == 5 ? args[4] : "1";
        if (!lowerBound.equals("0") && !lowerBound.equals("1")) {
            throw new IllegalArgumentException("lowerBound must be 0 or 1");
        }

        AlgoCEPM algo = new AlgoCEPM();
        algo.setMaximumPatternLength(999);
        algo.setUseLowerBound(lowerBound.equals("1"));
        algo.runAlgorithmCEPB(args[0], null, Integer.parseInt(args[1]),
                Double.parseDouble(args[2]), Double.parseDouble(args[3]));
        algo.printStatistics();
        printCounter(algo, "consideredPatternCount", "Candidates");
        printCounter(algo, "projectedDatabaseCount", "Projections");
    }

    private static void printCounter(AlgoCEPM algo, String fieldName, String label) {
        try {
            Field field = AlgoCEPM.class.getDeclaredField(fieldName);
            field.setAccessible(true);
            System.out.println(label + ": " + field.getInt(algo));
        } catch (ReflectiveOperationException | RuntimeException ex) {
            System.out.println(label + ": n/a");
            System.err.println("Cannot read " + fieldName + ": " + ex);
        }
    }
}

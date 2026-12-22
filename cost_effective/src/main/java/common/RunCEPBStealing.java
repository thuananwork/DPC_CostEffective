package common;

import parallel.AlgoCEPBStealing;

/** Command-line entry point for the work-stealing CEPB implementation. */
public final class RunCEPBStealing {
    private RunCEPBStealing() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 6 || args.length > 7) {
            throw new IllegalArgumentException(
                    "Usage: RunCEPBStealing <input> <output> <minsup> <maxcost> <minOccupancy> <threads> [lowerBound=1]");
        }
        String lowerBound = args.length == 7 ? args[6] : "1";
        if (!lowerBound.equals("0") && !lowerBound.equals("1")) {
            throw new IllegalArgumentException("lowerBound must be 0 or 1");
        }
        AlgoCEPBStealing algorithm = new AlgoCEPBStealing(
                Integer.parseInt(args[2]), Double.parseDouble(args[3]),
                Double.parseDouble(args[4]), lowerBound.equals("1"));
        String output = args[1].equals("-") ? null : args[1];
        algorithm.run(args[0], output, Integer.parseInt(args[5]));
        algorithm.printStatistics();
    }
}

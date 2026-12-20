package common;

import parallel.AlgoCEPBParallel;

/** Command-line entry point for the parallel CEPB implementation. */
public final class RunCEPBParallel {
    private RunCEPBParallel() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 6 || args.length > 8) {
            throw new IllegalArgumentException(
                    "Usage: RunCEPBParallel <input> <output> <minsup> <maxcost> <minOccupancy> <threads> [lowerBound=1] [branchCsv]");
        }
        String lowerBound = args.length >= 7 ? args[6] : "1";
        if (!lowerBound.equals("0") && !lowerBound.equals("1")) {
            throw new IllegalArgumentException("lowerBound must be 0 or 1");
        }
        AlgoCEPBParallel algorithm = new AlgoCEPBParallel(
                Integer.parseInt(args[2]), Double.parseDouble(args[3]),
                Double.parseDouble(args[4]), lowerBound.equals("1"));
        String output = args[1].equals("-") ? null : args[1];
        algorithm.run(args[0], output, Integer.parseInt(args[5]), args.length == 8 ? args[7] : null);
        algorithm.printStatistics();
    }
}

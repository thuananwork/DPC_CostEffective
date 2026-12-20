package common;

import java.lang.reflect.Field;

import ca.pfv.spmf.algorithms.sequentialpatterns.cost.AlgoCEPM;

/**
 * Chương trình nhỏ để chạy thuật toán CEPB của SPMF từ dòng lệnh.
 *
 * Cách dùng (5 tham số bắt buộc và 1 tùy chọn):
 *   RunCEPB <file_dữ_liệu_vào> <file_kết_quả_ra> <minsup> <maxcost> <minoccupancy> [lowerBound=1]
 *
 * Ví dụ:
 *   RunCEPB data/raw/example_CEPB.txt results/raw/cepb_example_output.txt 2 50 0.1
 *
 * Đây chỉ là "cái vỏ" gọi thuật toán gốc; mã thuật toán gốc (AlgoCEPM) giữ nguyên, không sửa.
 */
public class RunCEPB {

    public static void main(String[] args) throws Exception {
        if (args.length < 5 || args.length > 6) {
            System.err.println("Cách dùng: <vào> <ra> <minsup> <maxcost> <minoccupancy> [lowerBound=1]");
            System.exit(1);
        }
        String inputFile = args[0];
        String outputFile = args[1];
        int minsup = Integer.parseInt(args[2]);
        double maxcost = Double.parseDouble(args[3]);
        double minOccupancy = Double.parseDouble(args[4]);

        String lowerBound = args.length == 6 ? args[5] : "1";
        if (!lowerBound.equals("0") && !lowerBound.equals("1")) {
            throw new IllegalArgumentException("lowerBound must be 0 or 1");
        }

        AlgoCEPM algo = new AlgoCEPM();
        algo.setMaximumPatternLength(999); // giống giá trị mặc định của SPMF
        algo.setUseLowerBound(lowerBound.equals("1"));
        algo.runAlgorithmCEPB(inputFile, outputFile, minsup, maxcost, minOccupancy);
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

package common;

import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.Set;
import java.util.TreeSet;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class CEPBParallelTest {
    @TempDir
    Path temp;

    @Test
    void matchesSequentialForEveryThreadCountAndRepetition() throws Exception {
        check("../data/raw/example_CEPB.txt", "example", "2", "50");
        check("../data/processed/test/SIGN_positive_first100.txt", "sign", "15", "10");
    }

    /** Ban chia nho nhanh nang cung phai cho dung tap mau cua ban goc. */
    @Test
    void stealingMatchesSequentialForEveryThreadCountAndRepetition() throws Exception {
        check("../data/raw/example_CEPB.txt", "example-stealing", "2", "50", true);
        check("../data/processed/test/SIGN_positive_first100.txt", "sign-stealing", "15", "10", true);
    }

    private void check(String input, String name, String support, String cost) throws Exception {
        check(input, name, support, cost, false);
    }

    private void check(String input, String name, String support, String cost, boolean stealing) throws Exception {
        Path baseline = temp.resolve(name + "-baseline.txt");
        RunCEPB.main(new String[] {input, baseline.toString(), support, cost, "-1000", "1"});
        Set<String> expected = patterns(baseline);
        assertTrue(!expected.isEmpty(), "Expected a nonempty baseline: " + name);
        for (int threads : new int[] {1, 2, 4, 8}) {
            for (int repeat = 1; repeat <= 20; repeat++) {
                Path output = temp.resolve(name + "-parallel.txt");
                String[] arguments = {
                    input, output.toString(), support, cost, "-1000", Integer.toString(threads), "1"
                };
                if (stealing) {
                    RunCEPBStealing.main(arguments);
                } else {
                    RunCEPBParallel.main(arguments);
                }
                Set<String> actual = patterns(output);
                if (!expected.equals(actual)) {
                    Set<String> missing = new TreeSet<>(expected);
                    missing.removeAll(actual);
                    Set<String> extra = new TreeSet<>(actual);
                    extra.removeAll(expected);
                    throw new AssertionError(name + " threads=" + threads + " repeat=" + repeat
                            + "\nOnly baseline: " + missing.stream().limit(10).toList()
                            + "\nOnly parallel: " + extra.stream().limit(10).toList());
                }
            }
        }
    }

    private Set<String> patterns(Path output) throws Exception {
        Set<String> result = new HashSet<>();
        for (String line : Files.readAllLines(output)) {
            if (line.isBlank() || line.startsWith("@")) {
                continue;
            }
            int occupancy = line.indexOf(" #OCCUP: ");
            assertTrue(occupancy > 0, "Invalid CEPB output: " + line);
            result.add(line.substring(0, occupancy));
        }
        return result;
    }
}

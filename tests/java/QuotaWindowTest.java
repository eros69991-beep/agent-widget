import com.agentwidget.app.QuotaWindow;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Objects;

/** Android 的 QuotaWindow.java 的测试，由 tests/test_quota_window.py 编译运行。参数是情况表的路径。 */
public class QuotaWindowTest {
    static final double NOW = 1_800_000_000;

    static Double value(String text) {
        return text.equals("-") ? null : Double.valueOf(text);
    }

    static Double at(String text) {
        return text.equals("-") ? null : (Double) (NOW + Double.parseDouble(text));
    }

    public static void main(String[] args) throws Exception {
        int checked = 0, failures = 0;
        for (String line : Files.readAllLines(Paths.get(args[0]), StandardCharsets.UTF_8)) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] c = line.split("\t");
            Double actual = QuotaWindow.remaining(Double.parseDouble(c[1]), at(c[2]), at(c[3]), NOW);
            checked++;
            if (!Objects.equals(actual, value(c[4]))) {
                failures++;
                System.out.println("失败：" + c[0] + "，应该是 " + value(c[4]) + "，实际是 " + actual);
            }
        }
        if (checked == 0) System.out.println("情况表是空的");
        System.exit(failures == 0 && checked > 0 ? 0 : 1);
    }
}

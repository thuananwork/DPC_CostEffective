package common;

/**
 * Chương trình mẫu để kiểm tra môi trường: in ra phiên bản Java,
 * hệ điều hành và số luồng logic của máy.
 * (Dùng tiếng Việt không dấu trong thông báo để tránh lỗi hiển thị trên cửa sổ lệnh Windows.)
 */
public class Hello {

    public static String describe() {
        Runtime rt = Runtime.getRuntime();
        return "Hello from Java " + System.getProperty("java.version")
                + " | OS: " + System.getProperty("os.name")
                + " | Logical processors: " + rt.availableProcessors()
                + " | Max heap (MB): " + (rt.maxMemory() / (1024 * 1024));
    }

    public static void main(String[] args) {
        System.out.println(describe());
    }
}

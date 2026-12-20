# cost_effective

Dự án Java (Maven), chạy được trên Windows và macOS.

- src/main/java/baseline  mã gốc SPMF (CEPB, CorCEPB, CEPN), giữ nguyên, ghi rõ nguồn và giấy phép GPL v3
- src/main/java/parallel  bản cải tiến (song song hóa)
- src/main/java/common    đọc dữ liệu, đo thời gian, so sánh kết quả
- src/test/java           test tự động

## Yêu cầu
- JDK 17 trở lên (đã thử với JDK 22)
- Maven (hoặc dùng Maven Wrapper `mvnw` sau khi đã tạo)

## Lệnh (chạy trong thư mục cost_effective)

| Việc | Windows (PowerShell hoặc Command Prompt) | macOS (Terminal) |
|---|---|---|
| Biên dịch | `mvn compile` | `mvn compile` |
| Chạy test | `mvn test` | `mvn test` |
| Dùng wrapper | `mvnw.cmd test` | `./mvnw test` |

## Quy tắc để chạy được ở cả hai hệ điều hành
- Dùng đường dẫn tương đối, không viết cứng kiểu `D:\...` hay `/Users/...`.
- Trong Java dùng `java.nio.file.Path` / `Paths.get(...)`, không ghép chuỗi với dấu `\` hoặc `/`.
- Đọc/ghi file luôn chỉ rõ UTF-8.
- Không dùng file `.bat` hay `.sh` để chạy thí nghiệm; dùng Python (`pathlib`) để chạy được ở cả hai nơi.

## Lưu ý khi gõ lệnh trong PowerShell
Tham số có dấu chấm phải đặt trong ngoặc kép, ví dụ:
`mvn wrapper:wrapper "-Dmaven=3.10.0"`
(không có ngoặc kép, PowerShell cắt chuỗi ở dấu chấm và Maven báo lỗi "Unknown lifecycle phase").

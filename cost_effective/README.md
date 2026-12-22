# cost_effective

Dự án Java Maven của đồ án. Cách chạy xem `README.md` ở thư mục cha.

- `src/main/java/ca/pfv/spmf`: mã CEPB gốc của SPMF, giữ nguyên. Nguồn và giấy phép GPL v3 ghi trong `NGUON_SPMF.md`.
- `src/main/java/parallel`: bản song song của nhóm.
- `src/main/java/common`: chương trình chạy các bản.
- `src/test/java`: kiểm thử, mỗi bản song song được so với bản gốc 160 lần.

Yêu cầu JDK 17 trở lên. Kiểm thử bằng `.\mvnw.cmd test`.

Tham số có dấu chấm khi gõ trong PowerShell phải đặt trong ngoặc kép, ví dụ `mvn wrapper:wrapper "-Dmaven=3.10.0"`.

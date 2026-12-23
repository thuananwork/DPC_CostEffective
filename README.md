# Đồ án: Tính toán phân tán và song song (GCOS129)

Đề tài: song song hóa thuật toán CEPB trong bài báo "Mining cost-effective patterns in event logs" (Fournier-Viger và cộng sự, Knowledge-Based Systems, 2020). DOI: 10.1016/j.knosys.2019.105241

Nhóm: Nguyễn Thuận An (2541863001), Phan Chí Thanh (2541863049), lớp 25SCT33.

## Cấu trúc

- `cost_effective/`: dự án Java Maven
  - `src/main/java/ca/pfv/spmf`: mã CEPB gốc của SPMF 2.70 (GPL v3), không sửa
  - `src/main/java/parallel`: hai bản song song của nhóm: `AlgoCEPBParallel` chia theo nhánh gốc, `AlgoCEPBStealing` chia nhỏ nhánh nặng
  - `src/main/java/common`: chương trình chạy từng bản
  - `src/test/java`: kiểm thử so với bản gốc
- `data/`: `raw` là dữ liệu gốc, `processed` là dữ liệu đã gán chi phí và nhãn
- `tools/scripts/`: script sinh dữ liệu và chạy đo
- `tools/diag_memorylogger/`: lớp rỗng thay cho hàm đo bộ nhớ, dùng cho bản "bỏ hàm đo"
- `results/may_ban/`: số liệu đo chính thức trên máy bàn (`final24.csv` là đợt chính, `chia_nhanh.csv` là đợt bổ sung, `nhanh_*.csv` là thời gian từng nhánh)

## Yêu cầu

JDK 17 trở lên (đã chạy với JDK 22). Không cần cài Maven vì có sẵn Maven Wrapper.

## Cách chạy (PowerShell, đứng trong thư mục `cost_effective`)

Biên dịch và kiểm thử:

```powershell
.\mvnw.cmd test
```

Bản gốc, giữ kết quả trong bộ nhớ:

```powershell
java -Xmx6g -cp target/classes common.RunCEPBMemory ../data/processed/SIGN_cost_binary_positive.txt 22 30 -1000 1
```

Bản gốc đã bỏ hàm đo bộ nhớ (biên dịch lớp rỗng một lần rồi chạy):

```powershell
javac -d ..\tools\diag_memorylogger\classes ..\tools\diag_memorylogger\src\ca\pfv\spmf\tools\MemoryLogger.java
java -Xmx6g -cp "..\tools\diag_memorylogger\classes;target/classes" common.RunCEPBMemory ../data/processed/SIGN_cost_binary_positive.txt 22 30 -1000 1
```

Bản song song 4 luồng:

```powershell
java -Xmx6g -cp target/classes common.RunCEPBParallel ../data/processed/SIGN_cost_binary_positive.txt - 22 30 -1000 4 1
```

Bản chia nhỏ nhánh nặng, 4 luồng:

```powershell
java -Xmx6g -cp target/classes common.RunCEPBStealing ../data/processed/SIGN_cost_binary_positive.txt - 22 30 -1000 4 1
```

Thứ tự tham số: file dữ liệu, file kết quả (`-` là không ghi file), minsup, maxcost, minOccupancy, số luồng, bật cận dưới. `RunCEPBMemory` không có file kết quả và số luồng.

Kết quả đúng của ví dụ trên, giống nhau ở cả bốn bản: 523.004 mẫu, 39.062.333 ứng viên.

Cấu hình đo chính thức cần máy 32 GB RAM (`-Xmx24g`).

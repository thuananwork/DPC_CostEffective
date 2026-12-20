# Nguồn mã baseline (SPMF)

Các file trong `src/main/java/ca/pfv/spmf/` được **sao chép nguyên văn, không sửa** từ mã nguồn SPMF
phiên bản 2.70 (https://www.philippe-fournier-viger.com/spmf/), tác giả Philippe Fournier-Viger.

- `ca/pfv/spmf/algorithms/sequentialpatterns/cost/` : thuật toán CEPB / CorCEPB / CEPN (lớp chính `AlgoCEPM`)
- `ca/pfv/spmf/tools/MemoryLogger.java` : lớp đo bộ nhớ mà thuật toán dùng

SPMF phát hành theo giấy phép GNU GPL v3. Khi dùng trong báo cáo phải ghi rõ nguồn và giấy phép này.
Mọi thay đổi của nhóm nằm trong các gói `parallel` và `common`, không nằm trong các file gốc ở trên.

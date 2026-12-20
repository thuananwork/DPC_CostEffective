# Đồ án: Tính toán và phân tán song song

Đề tài: Mining cost-effective patterns in event logs (Fournier-Viger et al., Knowledge-Based Systems, 2020).
DOI: 10.1016/j.knosys.2019.105241

Mục tiêu: làm lại thực nghiệm của bài gốc (baseline), đề xuất cải tiến (song song hóa), so sánh với baseline.

## Cấu trúc
- docs/      kế hoạch, bài báo PDF, ghi chú học, câu hỏi vấn đáp
- notebook/  Jupyter: phân tích kết quả, vẽ biểu đồ
- tools/     spmf.jar, script Python chạy thí nghiệm, requirements.txt
- data/      raw (dữ liệu gốc, không sửa) và processed (đúng định dạng SPMF)
- results/   raw (CSV kết quả đo) và figures (biểu đồ)
- cost_effective/  dự án Java Maven: baseline, parallel, common, test

## Quy ước
- Dữ liệu gốc không bao giờ sửa.
- Mọi con số trong báo cáo phải sinh ra từ script hoặc notebook chạy lại được.
- Tên file kết quả: YYYYMMDD_<thuattoan>_<ghichu>.csv
- Tên thư mục và file dùng chữ không dấu, không khoảng trắng.

## Cách chạy
(Sẽ bổ sung khi hoàn thành giai đoạn 0 và 2.)

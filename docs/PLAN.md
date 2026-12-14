# Kế hoạch: cobol-bank-batch

Hệ thống xử lý batch cuối ngày (End-of-Day, EOD) cho một ngân hàng nhỏ, viết bằng COBOL theo phong cách mainframe.
Đây là **dự án 1/2** trong bộ portfolio. Dự án 2 (`cobol-bank-modernization`) sẽ dùng lại chính hệ thống này để hiện đại hóa.

## 1. Mục tiêu

- Chứng minh viết được COBOL kiểu doanh nghiệp: file indexed, packed decimal, SORT, báo cáo control break, xử lý lỗi, return code, restart.
- Có test tự động và CI, như một dự án thật.
- Có một phần chạy trên z/OS thật (IBM Z Xplore) để bù cho việc GnuCOBOL không phải mainframe.
- Thời gian dự kiến: **5–6 tuần**.

**Câu chuyện cho CV:** "Xây dựng hệ thống batch cuối ngày bằng COBOL: 7 chương trình, file indexed, packed decimal, restart sau lỗi, regression test tự động trong CI, và chạy được trên z/OS bằng JCL."

## 2. Luồng job EODBATCH

| Step   | Chương trình | Việc làm | Đầu vào (DD) | Đầu ra (DD) |
|--------|--------------|----------|--------------|-------------|
| STEP00 | ACCTLOAD | Nạp file tài khoản text vào master indexed (chỉ dùng để dựng dữ liệu) | ACCTIN | ACCTMAST |
| STEP10 | TXNVALID | Kiểm tra giao dịch, tách file hợp lệ và file reject | TXNIN, ACCTMAST | TXNVAL, TXNREJ, CTLTOT |
| STEP20 | TXNSORT | Sắp xếp giao dịch theo tài khoản, ngày, giờ (lệnh SORT) | TXNVAL | TXNSRT |
| STEP25 | (backup) | Sao lưu master trước khi cập nhật tại chỗ, như IDCAMS REPRO | ACCTMAST | acctmast.bak |
| STEP30 | ACCTUPDT | Ghi giao dịch vào master, reject khi không đủ số dư hoặc trùng mã | TXNSRT, ACCTMAST | ACCTMAST, JOURNAL, TXNREJ, CTLTOT |
| STEP40 | INTCALC | Tính lãi ngày cho tài khoản tiết kiệm đang hoạt động | ACCTMAST | ACCTMAST, JOURNAL, CTLTOT |
| STEP50 | BRRPT | Báo cáo cuối ngày, tổng theo chi nhánh và tổng toàn ngân hàng | JOURNAL, ACCTMAST | EODRPT |
| STEP60 | RECON | Đối soát control totals của tất cả các step | CTLTOT, ACCTMAST | (return code) |

Tên file được gán qua biến môi trường `DD_<tên>` trong `scripts/run-eod.sh`, tương tự câu lệnh DD trong JCL.
Ngày nghiệp vụ được truyền qua command line (`ACCEPT ... FROM COMMAND-LINE`), tương tự `PARM=` trong JCL.

## 3. Quy tắc nghiệp vụ

### 3.1 Mã lý do reject

| Mã   | Ý nghĩa | Step phát hiện |
|------|---------|----------------|
| R001 | Loại giao dịch không hợp lệ (không phải D, W, F) | TXNVALID |
| R002 | Số tiền không phải số, hoặc bằng 0 | TXNVALID |
| R003 | Không tìm thấy tài khoản | TXNVALID |
| R004 | Tài khoản không hoạt động (bị phong tỏa hoặc đã đóng) | TXNVALID |
| R005 | Ngày giao dịch khác ngày nghiệp vụ | TXNVALID |
| R006 | Rút tiền vượt số dư | ACCTUPDT |
| R007 | Trùng mã giao dịch | ACCTUPDT |

`scripts/gen_data.py` sinh sẵn ít nhất một bản ghi lỗi cho mỗi mã.

### 3.2 Ghi sổ

- **D (gửi tiền):** cộng vào số dư.
- **W (rút tiền):** trừ số dư. Reject R006 nếu số dư sau khi trừ nhỏ hơn 0.
- **F (phí):** luôn trừ, kể cả khi số dư bị âm (ngân hàng vẫn thu phí). Ghi chú điều này trong báo cáo.
- Cập nhật `ACCT-LAST-TXN-DATE` cho mỗi tài khoản có giao dịch.

### 3.3 Tính lãi (INTCALC)

- Chỉ áp dụng cho tài khoản tiết kiệm (`S`), đang hoạt động (`A`), số dư dương.
- Lãi ngày = số dư × lãi suất năm (%) / 100 / 365.
- Làm tròn tới 2 chữ số thập phân theo kiểu **banker's rounding** (`ROUNDED MODE IS NEAREST-EVEN`). Quy tắc này phải ghi rõ vì dự án 2 sẽ so sánh kết quả từng byte.
- Đơn giản hóa: lãi được cộng thẳng vào số dư mỗi ngày. Ngân hàng thật thường tích lũy lãi rồi trả cuối tháng; có thể làm phần đó nếu còn thời gian.

### 3.4 Return code

| RC | Ý nghĩa | Ví dụ |
|----|---------|-------|
| 0  | Bình thường | |
| 4  | Cảnh báo, job chạy tiếp | Có giao dịch bị reject |
| 8  | Lỗi, job dừng | Tỷ lệ reject > 10%, hoặc đối soát lệch |
| 12 | Lỗi nghiêm trọng | FILE STATUS bất thường khi mở hoặc đọc file |
| 16 | Abend | Lỗi không lường trước |

Mọi lệnh OPEN, READ, WRITE, REWRITE phải kiểm tra FILE STATUS.

### 3.5 Control totals và đối soát

Mỗi step ghi số bản ghi và tổng tiền vào CTLTOT. RECON kiểm tra:

- Số giao dịch đọc vào = hợp lệ + reject (STEP10).
- Số dư đầu ngày + gửi − rút − phí + lãi = số dư cuối ngày (tổng toàn ngân hàng).
- Lệch bất kỳ khoản nào thì RC = 8.

## 4. Các mốc (milestones)

Mỗi mốc là một hoặc vài commit nhỏ, có test đi kèm.

### M0. Khung dự án (đã xong)
Cấu trúc thư mục, copybook, chương trình stub, `run-eod.sh` có restart, bộ sinh dữ liệu, CI.

### M1. Nạp dữ liệu: ACCTLOAD (tuần 1)
- Đọc ACCTIN, chuyển sang ACCTREC (số dư sang COMP-3), ghi vào file indexed.
- Xử lý khóa trùng và FILE STATUS.
- **Xong khi:** đọc lại master bằng một chương trình kiểm tra nhỏ thấy đúng 20 tài khoản và đúng số dư.

### M2. Kiểm tra giao dịch: TXNVALID (tuần 1–2)
- Áp dụng R001–R005, tra tài khoản bằng READ theo khóa.
- Đặt quy tắc R001–R005 trong chương trình con `VALIDTXN` (TXNVALID gọi bằng `CALL`, trao đổi qua `LINKAGE SECTION`). Dự án 2 sẽ gọi chính chương trình con này từ REST API, nên nó không được tự mở file: TXNVALID tra tài khoản rồi truyền trạng thái tài khoản vào.
- Ghi TXNVAL, TXNREJ và control totals.
- **Xong khi:** mỗi mã R001–R005 xuất hiện trong TXNREJ, và RC = 4.

### M3. Sắp xếp và ghi sổ: TXNSORT, ACCTUPDT (tuần 2–3)
- TXNSORT dùng lệnh `SORT` của COBOL (thử cả USING/GIVING và INPUT/OUTPUT PROCEDURE).
- ACCTUPDT cập nhật master bằng READ/REWRITE, ghi JOURNAL, reject R006 và R007.
- **Xong khi:** chạy lại từ `--restart STEP30` cho đúng kết quả như chạy một lần (nhờ bản backup).

### M4. Tính lãi: INTCALC (tuần 3)
- Theo đúng mục 3.3.
- **Xong khi:** có bảng tính tay cho 3 tài khoản khớp với kết quả chương trình.

### M5. Báo cáo và đối soát: BRRPT, RECON (tuần 3–4)
- Báo cáo có tiêu đề, số trang, ngắt trang mỗi 55 dòng, tổng theo chi nhánh, tổng toàn ngân hàng. Định dạng số có dấu phân cách hàng nghìn (edited picture).
- RECON theo mục 3.5.
- **Xong khi:** lưu `eod-report.txt` và `txn-reject.txt` vào `tests/expected/`, `make test` pass.

### M6. Kiểm thử (tuần 4–5)
- Regression test bằng golden file (`tests/run-tests.sh`) chạy trong CI.
- Unit test cho các đoạn logic quan trọng (tính lãi, kiểm tra giao dịch) bằng **COBOL Check** của Open Mainframe Project.
- Test thêm: file đầu vào rỗng, tỷ lệ reject cao (RC = 8), restart sau lỗi giữa chừng.

### M7. Chạy trên z/OS (tuần 5)
- Đăng ký IBM Z Xplore (miễn phí, có badge Credly).
- Đưa ít nhất TXNVALID và ACCTUPDT lên z/OS, tạo VSAM KSDS bằng IDCAMS, viết JCL thật cho job.
- Lưu JCL vào `zos/` và ghi lại khác biệt giữa GnuCOBOL và Enterprise COBOL trong `docs/zos-notes.md`.

### M8. Hoàn thiện để đưa vào CV (tuần 6)
- README: sơ đồ luồng job, ví dụ báo cáo, cách chạy trong 3 lệnh.
- Viết một bài ngắn (blog hoặc LinkedIn) về những gì học được.
- Gắn tag `v1.0`, chuyển repo sang public.

## 5. Ngoài phạm vi

- Giao diện người dùng, online transaction (CICS): để dành cho dự án 2 (REST API).
- Nhiều loại tiền tệ, chuyển khoản giữa các tài khoản: chỉ làm nếu còn thời gian.

## 6. Liên kết với dự án 2

Copybook (`copybooks/*.cpy`) và các quy tắc ở mục 3 là **hợp đồng** giữa hai dự án. Dự án 2 sẽ đọc copybook để sinh schema và viết lại INTCALC để so sánh kết quả. Muốn đổi layout hay quy tắc thì cập nhật file này trước.

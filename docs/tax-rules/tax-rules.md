# Quy tắc thuế hộ kinh doanh – v2.0 (DRAFT_UNVERIFIED)

Chủ: Ngọc Thái (BA). Người đọc chính: Hoài Bảo (backend Tax), Mai Trinh (màn Thuế), Tấn Tài (test).
Dữ liệu máy đọc: `config/tax/tax-params.v1.json` (version `2026.2-draft`, `schema_version` 2).
Test vector: `docs/test-plan/tax-test-vectors.csv` (TV-01…TV-17, UTF-8).

> Toàn bộ nội dung tổng hợp từ bản tóm tắt văn bản trên các trang tư vấn, chưa đối chiếu toàn văn. Trạng thái `DRAFT_UNVERIFIED` chỉ được bỏ khi giảng viên xác nhận các câu hỏi ở mục 10. App chỉ tính **tạm tính** và xuất **tờ khai nháp**, không nộp thuế thật.

## 1. Ngưỡng doanh thu và công thức tổng quát

**Ngưỡng:** 1.000.000.000 đ/năm (NĐ 141/2026 nâng từ 500 triệu, áp dụng từ 01/01/2026).
Ngưỡng xét trên **tổng doanh thu năm của cả hộ**, cộng tất cả ngành và địa điểm, không xét riêng từng ngành.

| Khung | Doanh thu năm (DT) | GTGT | TNCN | Kỳ khai | Quyết toán | HĐĐT | Sổ |
|---|---|---|---|---|---|---|---|
| B0 | DT ≤ 1 tỷ | Không nộp | Không nộp | Thông báo DT 1 lần/năm | Không | Không bắt buộc | S1a-HKD |
| B1 | 1 tỷ < DT ≤ 3 tỷ | DT × tỷ lệ ngành | Chọn: **Cách tỷ lệ** (DT − 1 tỷ) × tỷ lệ ngành; hoặc **Cách thu nhập** (DT − chi phí) × 15% | Quý | Chỉ khi chọn cách thu nhập | Bắt buộc | S2a (cách tỷ lệ); S2b–S2e (cách thu nhập) |
| B2 | 3 tỷ < DT ≤ 50 tỷ | DT × tỷ lệ ngành | (DT − chi phí) × 17% (bắt buộc) | Quý | Có | Bắt buộc | S2b–S2e |
| B3 | DT > 50 tỷ | DT × tỷ lệ ngành | (DT − chi phí) × 20% (bắt buộc) | Tháng | Có | Bắt buộc | S2b–S2e |

Công thức chi tiết (tiền là số nguyên VND; tỷ lệ tính bằng phân số chính xác, không dùng số thực):

```
GTGT          = Σ_ngành floor(DT_ngành × tỷ_lệ_GTGT_ngành)                 khi DT_năm > 1 tỷ
TNCN tỷ lệ    = Σ_ngành floor(max(0, DT_ngành − mức_trừ_ngành) × tỷ_lệ_TNCN_ngành)
                với Σ mức_trừ_ngành = 1 tỷ (chia theo tỷ trọng, mục 6.2)
TNCN thu nhập = floor(max(0, DT − chi_phí_được_trừ) × thuế_suất)         thuế_suất 15% / 17% / 20%
```

- GTGT tính trên **toàn bộ** doanh thu, không trừ 1 tỷ.
- Chỉ cách tỷ lệ của TNCN mới trừ 1 tỷ. Cách thu nhập không trừ 1 tỷ.
- Thu nhập âm thì TNCN = 0. Không chuyển lỗ sang kỳ sau (chờ xác minh).

### 1.1 Doanh thu tính thuế
- **Gồm:** tiền bán hàng hóa, dịch vụ (kể cả chưa thu tiền); tiền thưởng, hỗ trợ doanh số, khuyến mại, chiết khấu thanh toán, trợ giá, phụ thu; bồi thường vi phạm hợp đồng.
- **Không gồm:** chiết khấu thương mại, giảm giá, hàng bán bị trả lại; tiền đặt cọc chưa thành tiền thanh toán; tiền thu hộ, chi hộ có chứng từ; đơn đã hủy (bút toán đảo).
- **Ngày ghi nhận:** `client_created_at` theo giờ Việt Nam (FR-09). Không dùng ngày đồng bộ.

### 1.2 Chi phí được trừ (chỉ dùng cho cách thu nhập)
- Điều kiện: chi thực tế, liên quan kinh doanh, có hóa đơn hoặc chứng từ hợp lệ.
- Mỗi khoản từ **5.000.000 đ** trở lên phải thanh toán không dùng tiền mặt. Trả tiền mặt thì không được trừ, app cảnh báo khi nhập chi phí (UC-10).
- **Không được trừ:** lương của chủ hộ và thành viên hộ (trừ bảo hiểm bắt buộc); tiền phạt, bồi thường do vi phạm; chi sinh hoạt cá nhân và gia đình; khoản không có chứng từ; chi phí OCR chưa được người dùng xác nhận.

## 2. Thuế suất đầy đủ của 6 nhóm ngành

| # | Mã cấu hình | Nhóm ngành | Ví dụ trong DT13 | GTGT | TNCN cách tỷ lệ |
|---|---|---|---|---|---|
| 1 | `GOODS_DISTRIBUTION` | Phân phối, cung cấp hàng hóa | Tạp hóa; phụ tùng bán kèm khi sửa xe | 1% | 0,5% |
| 2 | `SERVICE` | Dịch vụ; xây dựng không bao thầu nguyên vật liệu | Tiền công sửa xe, cắt tóc, lưu trú | 5% | 2% |
| 3 | `PRODUCTION_TRANSPORT` | Sản xuất, vận tải, dịch vụ gắn với hàng hóa; xây dựng có bao thầu nguyên vật liệu | Quán cơm (ăn uống), chế biến, vận tải | 3% | 1,5% |
| 4 | `RENTAL_AGENT` | Cho thuê tài sản; đại lý bảo hiểm, xổ số, bán hàng đa cấp | Cho thuê mặt bằng, xe; hoa hồng đại lý | 5% (*) | 5% |
| 5 | `DIGITAL_CONTENT` | Sản xuất, cung cấp nội dung thông tin số | Game, phim, ảnh, nhạc, quảng cáo số | 5% | 5% |
| 6 | `OTHER` | Hoạt động kinh doanh khác | Ngành không thuộc 5 nhóm trên | 2% | 1% |

(*) Hoa hồng **đại lý bán đúng giá** (xổ số, bảo hiểm, đa cấp) không phải nộp GTGT, chỉ nộp TNCN 5%. Sản phẩm có `activity_code` thuộc `AGENT_LOTTERY`, `AGENT_INSURANCE` hoặc `AGENT_MULTI_LEVEL` thì GTGT = 0.

**Quy tắc gán ngành (ADR-012):**
- Ngành gắn theo **sản phẩm** (`product.sector_code`). Ngành của hộ chỉ là giá trị mặc định khi tạo sản phẩm.
- Sản phẩm chưa gán ngành thì dùng `OTHER`.
- Ánh xạ tạm cho 3 hộ khảo sát:
  - Tạp hóa → `GOODS_DISTRIBUTION`
  - Quán cơm tấm → `PRODUCTION_TRANSPORT` (chờ Q3)
  - Sửa xe → tiền công `SERVICE`, phụ tùng bán kèm `GOODS_DISTRIBUTION`

> **Thay đổi so với họp 06/12:** họp 06/12 đã bỏ `OTHER` (còn 5 nhóm). Bản này khôi phục `OTHER` để đủ 6 nhóm theo bảng tỷ lệ của nghị định, kèm đề xuất ADR-021. Backend và mobile cần cập nhật enum nếu nhóm đồng ý.

## 3. Kỳ kê khai, hạn nộp và quyết toán

| Loại | Áp dụng | Kỳ | Hạn nộp hồ sơ | Hạn nộp tiền | Mẫu |
|---|---|---|---|---|---|
| Thông báo doanh thu | B0 | Năm | 31/01 năm sau | Không có | 01/TKN-CNKD |
| Khai quý | B1, B2 | Quý | Ngày cuối tháng đầu quý sau (Q1: 30/04; Q2: 31/07; Q3: 31/10; Q4: 31/01 năm sau) | Cùng hạn hồ sơ | 01/CNKD |
| Khai tháng | B3 | Tháng | Ngày 20 tháng sau | Cùng hạn hồ sơ | 01/CNKD |
| Quyết toán TNCN | B1 nếu chọn cách thu nhập; B2; B3 | Năm | 31/03 năm sau | Cùng hạn hồ sơ | 02/CNKD-TNCN-QTT |
| Thông báo tài khoản | Mọi hộ | Khi phát sinh hoặc thay đổi | – | – | 01/BK-STK |

**Quy tắc ngày nghỉ:** hạn trùng thứ Bảy, Chủ nhật hoặc ngày lễ thì lùi sang ngày làm việc tiếp theo. Lịch năm 2026–2027:

| Kỳ | Hạn luật | Hạn thực tế |
|---|---|---|
| Q1/2026 | 30/04/2026 (thứ Năm) | 30/04/2026 (*) |
| Q2/2026 | 31/07/2026 (thứ Sáu) | 31/07/2026 |
| Q3/2026 | 31/10/2026 (thứ Bảy) | 02/11/2026 |
| Q4/2026 và thông báo DT năm 2026 | 31/01/2027 (Chủ nhật) | 01/02/2027 |
| Quyết toán 2026 | 31/03/2027 (thứ Tư) | 31/03/2027 |

(*) 30/04 là ngày lễ, nên hạn thực tế phụ thuộc lịch nghỉ lễ năm đó. App lấy danh sách ngày lễ từ cấu hình, không viết cứng.

**Nhắc hạn (UC-15):** nhắc trước 7, 3 và 1 ngày (`reminder_days_before`). Nhắc tự đóng khi kỳ đã chốt.

**Hộ mới thành lập năm 2026:** thành lập nửa đầu năm thì khai 31/07/2026 và 31/01/2027; thành lập nửa cuối năm thì khai 31/01/2027 (giữ từ v1.1, chờ xác minh).

## 4. Xử lý các mốc doanh thu 1, 3, 50 tỷ (ADR-018)

Nguyên tắc: **cận trên thuộc khung dưới** (`boundary_rule = UPPER_INCLUSIVE`). Doanh thu đúng bằng mốc vẫn ở khung thấp hơn.

| Doanh thu năm | Khung | Kết quả | Test |
|---|---|---|---|
| 1.000.000.000 | B0 | Không nộp GTGT, TNCN | TV-04 |
| 1.000.000.001 | B1 | GTGT 50.000.000 (dịch vụ 5% trên toàn bộ DT); TNCN tỷ lệ floor(1 × 2%) = 0 | TV-05 |
| 3.000.000.000 | B1 | Vẫn được chọn cách tỷ lệ | TV-07 |
| 3.000.000.001 | B2 | Bắt buộc 17% trên thu nhập | TV-08 |
| 50.000.000.000 | B2 | 17%, khai quý | TV-09 |
| 50.000.000.001 | B3 | 20%, khai tháng | TV-10 |

Lưu ý: ở sát mốc 1 tỷ, GTGT nhảy từ 0 lên tính trên toàn bộ doanh thu (vách thuế). Màn M-70 phải hiển thị rõ điều này khi cảnh báo 80% và 100% ngưỡng.

## 5. Quy tắc làm tròn (ADR-017)

- Tính bằng số nguyên hoặc BigInt và phân số chính xác. Không dùng `double`.
- Làm tròn **xuống (floor) đến đồng**, **một lần** cho mỗi bộ (sắc thuế × ngành × kỳ). Không làm tròn từng dòng hóa đơn.
- Số phải nộp của kỳ = tổng các số đã làm tròn theo ngành.
- Khi tính lũy kế (mục 6.3), số phải nộp kỳ này = floor(lũy kế) − tổng đã khai. Cách này không cộng dồn sai số làm tròn.
- Ví dụ TV-15: DT 1.000.000.333 hàng hóa → GTGT floor(10.000.003,33) = **10.000.003**; TNCN tỷ lệ floor(333 × 0,5%) = floor(1,665) = **1**.

## 6. Kinh doanh nhiều ngành và vượt ngưỡng giữa năm

### 6.1 Nhiều ngành
- Doanh thu tách theo `sector_code` của từng sản phẩm trên dòng đơn. GTGT và TNCN tính riêng từng ngành rồi cộng lại.
- Không tách được (ví dụ nhập tổng tay) thì áp **tỷ lệ ngành cao nhất** trong các ngành hộ có (`unsplit_revenue_rule`).
- Xét khung (B0–B3) theo **tổng doanh thu cả hộ**.

### 6.2 Chia mức trừ 1 tỷ cho nhiều ngành (đề xuất ADR-019)
- Mức trừ 1 tỷ của cách tỷ lệ chia cho các ngành theo tỷ trọng doanh thu: `mức_trừ_ngành = floor(1 tỷ × DT_ngành / DT_hộ)`. Phần lẻ đồng dồn vào ngành có doanh thu lớn nhất.
- Ví dụ TV-14: sửa xe, tiền công 900 triệu (`SERVICE`) và phụ tùng 600 triệu (`GOODS_DISTRIBUTION`), DT 1,5 tỷ.
  - Mức trừ: dịch vụ 600 triệu, hàng hóa 400 triệu.
  - TNCN = (300tr × 2%) + (200tr × 0,5%) = 6.000.000 + 1.000.000 = **7.000.000**.
  - GTGT = 900tr × 5% + 600tr × 1% = **51.000.000**.

### 6.3 Vượt ngưỡng giữa năm (đề xuất ADR-020)
- Khung xác định theo **doanh thu lũy kế từ đầu năm** (`CUMULATIVE_REVENUE_YTD`).
- **Vượt 1 tỷ:**
  - Bắt đầu khai quý từ quý có doanh thu lũy kế vượt 1 tỷ.
  - GTGT của quý đó tính trên toàn bộ doanh thu lũy kế (nộp bù cho các quý trước).
  - TNCN tỷ lệ tính trên (lũy kế − 1 tỷ). Các quý sau tính lũy kế rồi trừ số đã khai. Không trừ 1 tỷ lần hai.
  - Đăng ký HĐĐT trong **30 ngày** kể từ ngày cuối kỳ tính thuế có lũy kế vượt 1 tỷ.
- **Vượt 3 tỷ:** năm hiện tại giữ phương pháp đang dùng đến hết năm, quyết toán theo khung doanh thu cả năm. Năm sau bắt buộc `PROFIT_17`.
- **Vượt 50 tỷ:** chuyển sang khai tháng từ tháng tiếp theo kỳ vượt. Quyết toán năm theo `PROFIT_20`.
- **Khóa phương pháp:** đã chọn cách thu nhập thì giữ **2 năm** liên tiếp.
- **Cảnh báo trên app:** vàng ở 80% ngưỡng, đỏ ở 100% (BR-09, UC-15).

Ví dụ TV-16/TV-17: mỗi quý bán 300 triệu hàng hóa và 100 triệu dịch vụ.

| Quý | Lũy kế | GTGT lũy kế | GTGT nộp kỳ | TNCN lũy kế | TNCN nộp kỳ |
|---|---|---|---|---|---|
| Q1 | 400 triệu | 0 | 0 | 0 | 0 |
| Q2 | 800 triệu | 0 | 0 | 0 | 0 |
| Q3 | 1,2 tỷ | 24.000.000 | **24.000.000** | 1.750.000 | **1.750.000** |
| Q4 | 1,6 tỷ | 32.000.000 | **8.000.000** | 5.250.000 | **3.500.000** |

Cách tính TNCN Q3: mức trừ chia hàng hóa 750 triệu, dịch vụ 250 triệu → (150tr × 0,5%) + (50tr × 2%) = 750.000 + 1.000.000 = 1.750.000.

## 7. Mẫu tờ khai và cách app dựng bản nháp

| Mẫu | Tên | Khi nào | Trường app tự điền (`return-draft`) |
|---|---|---|---|
| 01/TKN-CNKD | Thông báo doanh thu thực tế | B0, cuối năm | Năm, tổng DT, DT theo ngành |
| 01/CNKD | Tờ khai GTGT, TNCN hộ kinh doanh (kèm bảng kê DT theo ngành) | B1–B3, mỗi quý hoặc tháng | Kỳ, DT theo ngành, GTGT theo ngành, phương pháp TNCN, TNCN, chi phí (nếu cách thu nhập), số đã khai, số phải nộp |
| 02/CNKD-TNCN-QTT | Quyết toán TNCN theo thu nhập | B1 cách thu nhập, B2, B3; cuối năm | DT, chi phí được trừ, thu nhập tính thuế, thuế suất, TNCN năm, đã khai, còn phải nộp hoặc nộp thừa |
| 01/BK-STK | Thông báo tài khoản ngân hàng, ví điện tử | Khi có hoặc đổi tài khoản | Lấy từ Cài đặt (UC-17) |

**Sổ kế toán (TT 152/2025):**

| Mẫu sổ | Nội dung | Dùng cho |
|---|---|---|
| S1a-HKD | Doanh thu | B0 |
| S2a-HKD | Doanh thu | B1 cách tỷ lệ |
| S2b-HKD | Doanh thu | Cách thu nhập |
| S2c-HKD | Doanh thu, chi phí | Cách thu nhập |
| S2d-HKD | Vật liệu, dụng cụ, hàng hóa | Cách thu nhập |
| S2e-HKD | Tiền | Cách thu nhập |
| S3a-HKD | Nghĩa vụ thuế khác | Ngoài phạm vi DT13 |

Lưu sổ tối thiểu 5 năm.

**Nghĩa vụ khác:**
- Bãi bỏ lệ phí môn bài từ 01/01/2026 (NQ 198/2025).
- Sàn thương mại điện tử có chức năng thanh toán khấu trừ, nộp thay thuế. Doanh thu đó vẫn cộng vào doanh thu năm để xét khung, nhưng không tính thuế lần hai (chờ xác minh).

## 8. Căn cứ pháp lý

| Văn bản | Dùng cho | Đã đối chiếu toàn văn |
|---|---|---|
| Luật Thuế TNCN số 109/2025/QH15 | Cách tỷ lệ và cách thu nhập, thuế suất 15/17/20%, khóa phương pháp 2 năm | Chưa |
| Luật Quản lý thuế (sửa đổi) và văn bản hướng dẫn | Kỳ khai, hạn nộp, lùi hạn ngày nghỉ | Chưa |
| Nghị quyết 198/2025/QH15 | Bỏ thuế khoán; bãi bỏ lệ phí môn bài từ 01/01/2026 | Chưa |
| Nghị định 68/2026/NĐ-CP (05/03/2026) | Điều 3 GTGT; Điều 4 TNCN; Điều 5 doanh thu; Điều 6 chi phí; Điều 8 kỳ khai, HĐĐT; Điều 12 xử lý số đã nộp | Chưa |
| Nghị định 141/2026/NĐ-CP (ban hành 29/04/2026, hiệu lực 01/01/2026) | Nâng ngưỡng 500 triệu lên 1 tỷ; sửa khoản 5 Điều 8 NĐ 68 về HĐĐT | Chưa |
| Thông tư 18/2026/TT-BTC | Hồ sơ, mẫu 01/CNKD, 01/TKN-CNKD, 02/CNKD-TNCN-QTT, 01/BK-STK | Chưa (một nguồn ghi căn cứ mẫu là thông tư khác) |
| Thông tư 152/2025/TT-BTC | Mẫu sổ S1a, S2a–S2e, S3a | Chưa |

Nguồn thứ cấp đã đọc ngày 21/12/2026:
- Các bài trên xcyber.vn về NĐ 68/2026, NĐ 141/2026, kê khai theo quý, doanh thu tính thuế và sổ kế toán.
- sgca.vn và dvl.com.vn: hai trang này vẫn dùng ngưỡng 500 triệu, nên chỉ dùng cho nội dung không phụ thuộc ngưỡng.
- Tóm tắt NĐ 141 trên xaydungchinhsach.chinhphu.vn.
- Công văn Thuế tỉnh Đồng Nai (từ v1.1).

**Việc cần làm:** tải toàn văn từ vanban.chinhphu.vn hoặc Công báo, đối chiếu từng Điều, rồi đổi cột "Đã đối chiếu".

## 9. Quyết định liên quan

| ADR | Nội dung | Trạng thái |
|---|---|---|
| ADR-012 | Ngành gắn theo sản phẩm | Đã chốt |
| ADR-013 | Backend là nguồn tính thuế duy nhất; app chỉ xem trước khi offline | Đã chốt |
| ADR-017 | Làm tròn FLOOR theo sắc thuế, ngành, kỳ | Đã chốt |
| ADR-018 | Cận trên thuộc khung dưới | Đã chốt |
| ADR-019 | Chia mức trừ 1 tỷ theo tỷ trọng doanh thu ngành | Đề xuất |
| ADR-020 | Vượt ngưỡng giữa năm: tính lũy kế, trừ số đã khai | Đề xuất |
| ADR-021 | Khôi phục nhóm `OTHER` (6 nhóm) | Đề xuất |

## 10. Điểm còn mở (gửi giảng viên)

| # | Câu hỏi | Giả định hiện tại |
|---|---|---|
| Q1 | Doanh thu đúng 1 tỷ thuộc khung miễn? | Có (ADR-018) |
| Q2 | Vượt 1 tỷ giữa năm có nộp bù GTGT các quý trước? | Có (ADR-020) |
| Q3 | Quán ăn thuộc PRODUCTION_TRANSPORT hay SERVICE? | PRODUCTION_TRANSPORT |
| Q4 | Mức trừ 1 tỷ khi nhiều ngành chia thế nào? | Theo tỷ trọng (ADR-019) |
| Q5 | Hộ 1–3 tỷ theo cách tỷ lệ có quyết toán năm? | Không |
| Q6 | Mã mẫu tờ khai chính thức theo TT 18/2026? | 01/CNKD, 01/TKN-CNKD, 02/CNKD-TNCN-QTT |
| Q7 | Bảng đối chiếu thuế của giảng viên (Gate 3) | Chưa có |

## 11. Lịch sử thay đổi

| Ngày | Phiên bản | Thay đổi |
|---|---|---|
| 2026-11-01 | v1.1-draft | Ngưỡng 1 tỷ (NĐ 141), thêm khung theo doanh thu, kỳ khai, sổ, HĐĐT |
| 2026-12-21 | v2.0-draft (`2026.2-draft`) | Đủ 6 nhóm ngành (khôi phục OTHER; RENTAL_AGENT có GTGT 5%, đại lý bán đúng giá miễn GTGT); công thức chi tiết; lịch hạn nộp có lùi ngày nghỉ; quyết toán và mẫu tờ khai; mốc 1/3/50 tỷ; làm tròn; nhiều ngành; vượt ngưỡng giữa năm; căn cứ pháp lý có trạng thái đối chiếu; test vector TV-07…TV-17, đổi CSV sang UTF-8 |

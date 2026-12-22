# Nghiệm thu Auth Golden — Lê Hoài Bảo

Ngày: 2026-12-23  
Repository: [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)  
PR: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Checkpoint đã kiểm thử: `3520188aea0ea07ddc439530e764db4d9523c83b`

## Kết luận

- **21/21 PNG có mặt, được mở và kiểm tra trực quan**; cả 21 được Git theo dõi. Rule `.gitignore` rộng cho golden có ngoại lệ cụ thể để theo dõi `test/features/auth/presentation/goldens/*.png`; ảnh failure diff vẫn bị ignore.
- **Kiểm thử kỹ thuật PASS:** Flutter CI chạy full suite cả base và proposal trên checkpoint này; proposal 782/782, base 777/777; analyze thành công. Bốn file test golden được chạy trong full suite. Cùng bộ ảnh đã tiếp tục pass ở CI gần trước đó trên cùng code Mobile (HEAD trước chỉ thay docs), nên có bằng chứng render ổn định qua hai workflow.
- **Chưa thể nghiệm thu khớp thiết kế đã duyệt.** Không tìm thấy file Figma/SVG/mockup gốc trong Git objects hoặc trên các nhánh đã fetch. Tài liệu BA có mô tả M-10 nhưng mô tả luồng đăng nhập bằng PIN 6 số, trong khi golden hiện tại mô tả nhập điện thoại → OTP SMS. Vì vậy các PNG là baseline tái lập được theo code/test hiện hành, không phải bằng chứng duyệt thiết kế. Đây là lệch hợp đồng cần nhóm xác nhận, không tự ý đổi UI hoặc cập nhật ảnh.
- Không phát hiện sai khác nội bộ giữa ảnh với state, copy, màu token và widget được test ở 390×844 (DPR 1); `m10b_otp_boxes_states.png` là ảnh component test riêng 390×300. Không có kiểm thử responsive ở nhiều kích thước màn hình.
- Flutter SDK không có trong PATH của môi trường workstation hiện tại nên không tuyên bố chạy local. CI dùng Flutter **3.50.4** / Dart **3.14.4**, Linux runner và font BeVietnamPro + Material Icons được bundle.

## Nguồn đối chiếu và giới hạn

Đã fetch toàn bộ remote refs và rà soát `origin/main`, nhánh design-system của Gia Bảo, nhánh UI polish của Mai Trinh và `origin/ngoc-thai/BA-lead`. Tài liệu UX mới nhất tìm được là `docs/ui-ux/ui-ux-design.md` trên `origin/ngoc-thai/BA-lead` (commit `e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9`, 2026-12-21), kèm `docs/architecture/screen-review.md` và `docs/architecture/screens.md`. Các tài liệu tham chiếu Figma “ĐT13 POS” frame 03 nhưng file nguồn không có trong branch/history. Không có mockup Auth bitmap/SVG để so pixel hoặc đo layout.

Mục M-10 trong UX document yêu cầu số điện thoại và PIN 6 số, gửi `phone`, `pin`, `device_id` tới `POST /auth/login`; frame Figma 03 được mô tả có nhãn thử nghiệm. Golden `m10a/m10b/m10c` lại dùng số điện thoại và SMS OTP. `m10d` registration, `m10e` forgot PIN và `m10f` change phone cũng không có frame Auth gốc đi kèm trong repository. Tài liệu `mobile/README.md`, `AppColors`, `AppTypography`, widget code và golden test chỉ chứng minh implementation hiện tại; không thay thế Figma đã duyệt.

Do đó trạng thái từng ảnh dưới đây là **PASS kỹ thuật / CHƯA ĐỦ CĂN CỨ thiết kế**. Không có sửa code, thay baseline hoặc giả lập approval trong lượt nghiệm thu này.

## Kiểm tra từng ảnh

| File | Màn hình/trạng thái | Nguồn đối chiếu cụ thể | Kết quả quan sát | Sửa đổi | Trạng thái |
|---|---|---|---|---|---|
| `m10a_phone_valid.png` | M-10a, điện thoại hợp lệ, CTA bật | `login_golden_test.dart`, Login/Phone widgets, AppTheme/token; BA M-10 | Số được format, CTA bật; flow đang dùng OTP thay PIN theo tài liệu BA | Không | PASS code; thiếu thiết kế chuẩn |
| `m10a_offline_error.png` | Offline và đầu số không hợp lệ | Cùng test M-10a, phone validator, offline banner | Banner mất mạng và lỗi đầu số hiện rõ; CTA disabled | Không | PASS code; thiếu thiết kế chuẩn |
| `m10b_otp_boxes_states.png` | Ô OTP rỗng/đang nhập/đã điền, component | `login_golden_test.dart`, `OtpBoxes`, token | Ba state có caret, fill và viền tương ứng; fixture 390×300, không phải trang đầy đủ | Không | PASS component; thiếu thiết kế chuẩn |
| `m10b_page_typing.png` | OTP page đã nhập 3 số | `login_golden_test.dart`, `OtpPage`, `OtpBoxes` | Số, resend timer, paste/help và CTA disabled khớp state test | Không | PASS code; thiếu thiết kế chuẩn |
| `m10c_wrong.png` | OTP sai, còn lượt thử | `login_error_golden_test.dart`, `OtpPage`, `AuthFailureText` | Lỗi đỏ, số lần thử và trạng thái input khớp test | Không | PASS code; thiếu thiết kế chuẩn |
| `m10c_expired.png` | OTP hết hạn | Cùng file, `OtpExpired` state | Copy hết hạn và nút gửi mã mới khớp state test | Không | PASS code; thiếu thiết kế chuẩn |
| `m10c_locked.png` | OTP bị khóa tạm | Cùng file, `OtpLocked` state | Cảnh báo khóa và thời gian retry hiển thị đúng fixture | Không | PASS code; thiếu thiết kế chuẩn |
| `m10d_empty.png` | Đăng ký trống, CTA disabled | `register_golden_test.dart`, `RegisterPage` | Ba trường, consent và nút disabled đúng state rỗng | Không | PASS code; thiếu thiết kế chuẩn |
| `m10d_form.png` | Đăng ký đã điền, consent chọn | Cùng file, test `fill` và widget registration | Tên, số điện thoại, MST, consent và CTA đúng fixture | Không | PASS code; thiếu thiết kế chuẩn |
| `m10d_exists.png` | Số điện thoại đã có tài khoản | Cùng file, `seedRegistered`, register CTA | Lỗi tồn tại và link Đăng nhập được hiển thị; CTA vẫn bật theo implementation hiện tại | Không; chính sách CTA cần BA/UI owner xác nhận | PASS state theo code; thiết kế chưa xác minh |
| `m10d_step2.png` | Bước OTP đăng ký, đã nhập 3 số | Cùng file, register flow/OTP widgets | Tiến trình bước 2, masked phone, OTP và resend đúng fixture | Không | PASS code; thiếu thiết kế chuẩn |
| `m10e_step1_info.png` | Quên PIN, giới thiệu quy trình | `m10ef_golden_test.dart`, `ForgotPinPage` | Tiến độ bước 1, masked phone và CTA gửi mã khớp widget | Không | PASS code; chưa có frame gốc |
| `m10e_step2_otp.png` | Quên PIN, OTP rỗng | Cùng file, forgot PIN step 2 | Stepper, OTP boxes và resend hiển thị đúng | Không | PASS code; chưa có frame gốc |
| `m10e_step2_wrong.png` | Quên PIN, OTP sai | Cùng file, forgot PIN OTP error state | Lỗi và số lượt thử khớp fixture | Không | PASS code; chưa có frame gốc |
| `m10e_step3_pin.png` | Đặt PIN mới, hai hàng trống | Cùng file, forgot PIN step 3 | Hướng dẫn PIN, hai hàng ô và keypad đúng state | Không | PASS code; chưa có frame gốc |
| `m10e_step3_weak.png` | PIN yếu | Cùng file, PIN policy validation | Ô PIN lỗi và copy cảnh báo khớp state | Không | PASS code; chưa có frame gốc |
| `m10f_step2_empty.png` | Đổi số, form trống | Cùng file, `PhoneChangePage` | Current phone verified, warning, trường và CTA disabled đúng state | Không | PASS code; chưa có frame gốc |
| `m10f_step2_filled.png` | Đổi số, form hợp lệ | Cùng file, phone-change fields | Hai số mới và PIN che/mask được hiển thị, CTA bật | Không | PASS code; chưa có frame gốc |
| `m10f_step2_pin_error.png` | Đổi số, PIN sai | Cùng file, `pin_error` state | Lỗi PIN và số lần còn lại khớp widget/test | Không | PASS code; chưa có frame gốc |
| `m10f_step3_otp.png` | Xác minh số mới, OTP rỗng | Cùng file, phone change step 3 | Stepper và masked new phone đúng fixture | Không | PASS code; chưa có frame gốc |
| `m10f_step3_typing.png` | Xác minh số mới, đã nhập OTP | Cùng file, phone change OTP state | Ba số nhập và các ô trống khớp fixture | Không | PASS code; chưa có frame gốc |

## CI và reproducibility

- [Mobile Flutter run 51187965564](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187965564), checkpoint `3520188`: PASS. Base: 777/777; proposal: 782/782; analyze pass.
- [Mobile Flutter run 51187104293](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104293), checkpoint trước chỉ cập nhật tài liệu: PASS. Cùng số 777/782 và analyze pass.
- Job `auth-golden-candidates` hiển thị SKIPPED do chỉ chạy khi `workflow_dispatch`; job này chỉ sinh artifact candidate. Full suite base/proposal vẫn chạy trong pull_request và cả hai đều PASS.
- `flutter analyze` được gọi với `--no-fatal-infos --no-fatal-warnings`; analyze exit thành công nhưng không đồng nghĩa không có info/deprecation diagnostics.
- PNG đã được tạo từ Linux Flutter 3.50.4 trong workflow candidate trước đó. `.gitignore` loại golden nói chung nhưng có ngoại lệ theo dõi đúng 21 Auth PNG; không có ảnh nào bị bỏ khỏi Git.

## Kết luận nghiệm thu cá nhân

Mình nghiệm thu rằng 21 golden là ảnh được version control, render ổn định trên pinned CI, và khớp state/widget hiện hành theo test. Mình **không nghiệm thu thay nhóm** rằng chúng đúng Figma đã duyệt: Figma gốc chưa có trong source kiểm tra được, và M-10 tài liệu BA còn nêu flow PIN khác flow OTP hiện tại. PR #92 nên giữ trạng thái chờ duyệt thiết kế/contract này; không tự đổi trạng thái Draft thành Ready và không gán approval cho Gia Bảo.

Nguồn thực tế cần chủ Mobile/Gia Bảo xác nhận nếu muốn đóng gap: frame Auth hiện hành và quyết định M-10 dùng PIN hay phone→OTP; nếu UX mới là chủ đích, cập nhật BA/IA và mapping M-code cho đăng ký, quên PIN, đổi số. Đây là thông tin thiếu sau khi đã rà repository/history; không ảnh hưởng tới kết quả kỹ thuật của các golden test.

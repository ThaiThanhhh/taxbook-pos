# Nghiệm thu Auth Golden — Lê Hoài Bảo

Ngày: 2026-12-23  
Repository: [ThaiThanhhh/taxbook-pos](https://github.com/ThaiThanhhh/taxbook-pos)  
PR: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Checkpoint đã kiểm thử: `3520188aea0ea07ddc439530e764db4d9523c83b`

## Kết luận

- **21/21 PNG có mặt, được mở và kiểm tra trực quan**; cả 21 được Git theo dõi. Rule `.gitignore` rộng cho golden có ngoại lệ cụ thể để theo dõi `test/features/auth/presentation/goldens/*.png`; ảnh failure diff vẫn bị ignore.
- **Kiểm thử kỹ thuật PASS:** Flutter CI chạy full suite cả base và proposal trên checkpoint này; proposal 782/782, base 777/777; analyze thành công. Bốn file test golden được chạy trong full suite. Cùng bộ ảnh đã tiếp tục pass ở CI gần trước đó trên cùng code Mobile (HEAD trước chỉ thay docs), nên có bằng chứng render ổn định qua hai workflow.
- **Thiết kế được duyệt chưa thể đối chiếu pixel-by-pixel.** Không tìm thấy file Figma/SVG/mockup gốc trong Git objects hoặc trên các nhánh đã fetch. Theo xác nhận nghiệp vụ trực tiếp của owner trong yêu cầu V3, quy trình chính là đăng nhập phone+PIN rồi OTP, đăng ký qua OTP rồi đặt PIN; PIN và OTP bổ sung nhau. Điều này phù hợp khái niệm M-10 của BA và không còn được xem là mâu thuẫn nghiệp vụ. Lưu ý: 21 golden test hiện chụp route legacy `/login/phone` (phone → OTP), không chụp route đăng nhập mới `/auth/login` (phone+PIN → OTP), nên không chứng minh visual của màn đăng nhập mới.
- Không phát hiện sai khác nội bộ giữa ảnh với state, copy, màu token và widget được test ở 390×844 (DPR 1); `m10b_otp_boxes_states.png` là ảnh component test riêng 390×300. Không có kiểm thử responsive ở nhiều kích thước màn hình.
- Flutter SDK không có trong PATH của môi trường workstation hiện tại nên không tuyên bố chạy local. CI dùng Flutter **3.50.4** / Dart **3.14.4**, Linux runner và font BeVietnamPro + Material Icons được bundle.

## Nguồn đối chiếu và giới hạn

Đã fetch toàn bộ remote refs và rà soát `origin/main`, nhánh design-system của Gia Bảo, nhánh UI polish của Mai Trinh và `origin/ngoc-thai/BA-lead`. Tài liệu UX mới nhất tìm được là `docs/ui-ux/ui-ux-design.md` trên `origin/ngoc-thai/BA-lead` (commit `e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9`, 2026-12-21), kèm `docs/architecture/screen-review.md` và `docs/architecture/screens.md`. Các tài liệu tham chiếu Figma “ĐT13 POS” frame 03 nhưng file nguồn không có trong branch/history. Không có mockup Auth bitmap/SVG để so pixel hoặc đo layout.

Mục M-10 trong UX document yêu cầu phone+PIN 6 số tới `POST /auth/login`; backend/OpenAPI sau đó trả OTP challenge để xác nhận Firebase. Owner đã xác nhận đây là quy trình đúng cho đồ án. `pumpLoginApp()` của golden harness route `AppRoutes.login` (`/login/phone`, `PhonePage`) và `AppRoutes.loginOtp`; nó không route `AppRoutes.authLogin` (`/auth/login`, `LoginPage`) hay `AppRoutes.authRegister`. Vì vậy `m10a/m10b/m10c` mô tả route cũ, không phải toàn bộ M-10 mới; `m10d` là `AppRoutes.register` cũ. `m10e/f` kiểm tra quên PIN/đổi số. Các ảnh vẫn pass như regression của widget/route hiện tại, nhưng chưa phủ golden cho route mới và không thể đối chiếu pixel với Figma gốc.

Có thêm một lỗi tích hợp thật ở lớp API (không phải lỗi visual): `AuthApi` Mobile gọi `/auth/otp/request` với payload OTP cũ và `/auth/otp/verify` bằng `phone` + mã SMS thô; Mobile register dùng bearer `verificationToken`. Backend/OpenAPI hiện dùng `POST /auth/login` phone+PIN → `challenge_id`, `POST /auth/register/start` → challenge, `POST /auth/otp/verify` với `challenge_id` + `firebase_id_token`, và `/auth/register` nhận proof/challenge trong body. Backend test `backend/test/sql/auth-http-check.cjs` chủ động xác nhận payload legacy phone+otp trả 422. Mobile `pubspec.yaml` chưa có `firebase_auth`/`firebase_core` và chưa có Firebase client config; vì vậy không thể đổi code sang Firebase proof rồi chạy real auth end-to-end mà không có sandbox verifier/config. Workflow Mobile hiện chạy full widget/unit suite bằng `FakeAuthRepository`, không kiểm tra network contract thật.

Do đó trạng thái từng ảnh dưới đây là **PASS kỹ thuật / CHƯA ĐỦ CĂN CỨ thiết kế**. Không có sửa code, thay baseline hoặc giả lập approval trong lượt nghiệm thu này.

## Kiểm tra từng ảnh

| File | Màn hình/trạng thái | Nguồn đối chiếu cụ thể | Kết quả quan sát | Sửa đổi | Trạng thái |
|---|---|---|---|---|---|
| `m10a_phone_valid.png` | Legacy `/login/phone`, phone hợp lệ, CTA bật | `login_golden_test.dart`, `PhonePage`, AppTheme/token | Số được format, CTA bật; không phải ảnh `/auth/login` phone+PIN | Không | PASS legacy code; chưa có approved Figma |
| `m10a_offline_error.png` | Legacy `/login/phone`, offline và đầu số sai | Cùng test, phone validator, offline banner | Banner mất mạng và lỗi đầu số hiện rõ; CTA disabled | Không | PASS legacy code; chưa có approved Figma |
| `m10b_otp_boxes_states.png` | Ô OTP rỗng/đang nhập/đã điền, component | `login_golden_test.dart`, `OtpBoxes`, token | Ba state có caret, fill và viền tương ứng; fixture 390×300 | Không | PASS component; chưa có approved Figma |
| `m10b_page_typing.png` | Legacy OTP page đã nhập 3 số | `login_golden_test.dart`, `OtpPage`, `OtpBoxes` | Số, resend timer, paste/help và CTA disabled khớp state test | Không | PASS legacy code; chưa có approved Figma |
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

Mình nghiệm thu rằng 21 golden là ảnh được version control, render ổn định trên pinned CI, và khớp state/widget của các route mà test hiện tại dựng. Xác nhận nghiệp vụ của owner đã giải quyết ý nghĩa PIN+OTP. Mình **không nghiệm thu thay nhóm** rằng ảnh khớp Figma đã duyệt, và không gọi 21 legacy-route goldens là golden coverage cho route `/auth/login` mới.

Dependency còn lại là hợp đồng/adapter Mobile Auth: cần tích hợp theo challenge + Firebase ID token, hỗ trợ mock verifier riêng sandbox mà không gửi SMS thật, và có Firebase test-client configuration hoặc phương án verify trong CI. Cần phối hợp Mobile owner/Gia Bảo với backend Auth owner/Quang Dũng để chốt test adapter/config; không tự bật emulator verifier hay tạo demo token trong runtime production. Ngoài ra, source Figma gốc chưa được tìm thấy trong repository/history, nên visual approval nhóm còn chờ chủ sở hữu.

## Cập nhật sau tích hợp PR #58 (2026-12-23)

Hai commit Auth mới của Quang Dũng `b3166d6` và `5ca0a21` đã được tích hợp giữ nguyên tác giả vào PR #92 bằng merge commit `4aeec2e`. Mobile có adapter challenge/Firebase proof, household onboarding và refresh rotation. `LoginPage` dùng `LoginCoordinator` khi Firebase-enabled; legacy raw OTP adapter còn cho flow/test legacy và fake-auth route, nên không xem sự tồn tại riêng của adapter là lỗi của route mới.

Flutter CI proposal trên merge commit ban đầu fail ở `flutter analyze` vì thiếu `mobile/lib/firebase_options.dart`. Đã sửa tại `a21ba1a` bằng options loader nhận `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID` và `FIREBASE_PROJECT_ID` qua dart-defines; không nhúng giá trị project. Gradle Google Services plugin chỉ chạy khi có `google-services.json`, còn fake-auth sandbox không khởi tạo Firebase. Trên HEAD `a21ba1a`, Flutter suite đang rerun; chưa ghi nhận kết quả PASS cho commit này tại thời điểm ghi cập nhật. Cấu hình Firebase test project vẫn cần để xác minh E2E OTP thật không gửi SMS tới người dùng. Figma gốc chưa có nên trạng thái đối chiếu thiết kế từng ảnh không đổi.

## Kiểm tra lại sau tích hợp Auth/Household (HEAD `e0c3238`)

Flutter proposal CI tại `a21ba1a` chạy analyzer thành công nhưng suite ghi nhận 947 pass và 3 fail: một test household do enum đã nhận `OTHER` nhưng test cũ gọi giá trị đó invalid, và hai test secure-token cũ ghi access token riêng. Đã sửa nguyên nhân fixture/expectation bằng migration/API household sáu nhóm và test storage theo atomic `AuthSession`. Các workflow tại `e0c3238` đang chạy; chưa ghi nhận PASS cho Flutter suite đến khi Actions hoàn tất. Local không có Flutter/Dart SDK.

## Cập nhật self-acceptance V3 — xác minh HEAD `dfee97c` (23/12/2026)

**GitHub:** PR #92 mở, Draft, base `main`, mergeable; chưa có review decision. Không merge vào main.

**Auth:** chủ sản phẩm xác nhận quy trình đăng ký bằng điện thoại → OTP xác minh → đặt PIN → đăng nhập bằng PIN; quên PIN/đổi số cần OTP. Đã đối chiếu Mobile `LoginCoordinator`/`RegistrationCoordinator` và Backend Auth challenge/Firebase proof, PIN endpoint, household onboarding và refresh rotation. Tích hợp hai commit của Quang Dũng `b3166d6` và `5ca0a21` bằng merge commit `4aeec2e`, không sửa PR #58 (vẫn Draft). Firebase-enabled client chỉ chạy Android dev; không có Firebase test configuration để xác nhận OTP SMS E2E và không gửi SMS thật. Backend Auth CI dùng verifier test double.

**Mai Trinh:** PR #18 (daily profit), #19 (top products), #21 (Ledger screen) và #25 (Tax screen) đã merge; nhánh của Mai cho reports daily-profit, top-products và tax-calculation là ancestor của nhánh tích hợp. PR #23 OCR cũng đã merge. Không cherry-pick lại. Flutter suite kiểm tra UI/repository contracts; chưa có kết nối Flutter runtime tới backend sandbox chung nên không tuyên bố Mobile→PostgreSQL E2E.

**Sửa mới trên PR #92:** `1475b01` thêm `OTHER` vào household validation/OpenAPI bằng migration forward `015_household_other_sector.sql` và integration/DTO tests; `e0c3238` cập nhật secure-storage regression test cho atomic access/refresh session; `dfee97c` đổi fixture ngành không hợp lệ từ `OTHER` sang `UNKNOWN`. Lần CI `e0c3238` có 950 pass/1 fail vì fixture cũ đó; đã sửa và CI xanh trên `dfee97c`.

**Kết quả CI trên đúng HEAD `dfee97c464670928b933bfc9fbf2ae5c5fb5cc8f`:** [CI 51364634898](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634898), [Backend Sales/Inventory 51364634973](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634973), [Backend Ledger/Tax 51364635048](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364635048), [Mobile Flutter 51364634875](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51364634875) đều SUCCESS. Flutter base 777/777, proposal 951/951; analyze exit 0 với flags `--no-fatal-infos --no-fatal-warnings` (có diagnostic info/deprecation). Backend Jest 283 passed, 93 skipped; real PostgreSQL workflow, migration rehearsal, demo hai lần, benchmark và production audit đều thành công; production audit ghi 0 vulnerabilities. 93 Jest skip còn lại là các test có điều kiện/fixture ngoài phạm vi lệnh suite; xem log workflow cho danh sách. `auth-golden-candidates` bị skip do chỉ chạy khi dispatch thủ công, không phải test thất bại.

**Workstation:** household integration tests 21/21; Ledger 130 pass/2 skip; Reports 4 pass/1 skip. Migration rehearsal local không chạy vì không cấu hình `TEST_DATABASE_URL`; không có fallback sang `DATABASE_URL`. CI PostgreSQL isolated đã chạy rehearsal thành công.

**Giới hạn:** không có cấu hình Firebase sandbox để chạy OTP client thật; không có Mobile-to-Backend shared sandbox proof. 21 golden là candidate technical baselines, chưa có Figma/source design để ký duyệt pixels. PR #92 vẫn cần review nhóm; không nhận approval thay reviewer.

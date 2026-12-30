# In vận đơn A7 cho iPhone

Ứng dụng độc lập cho iOS 16 trở lên với ba tab **Đơn nháp**, **Tem** và **Tài khoản**. Mã Swift xử lý đăng nhập, tải đơn và gửi lệnh in. Giao diện, hình minh họa và phông chữ Be Vietnam Pro nằm trong app. Ứng dụng không dùng tài khoản hoặc máy chủ ChốtLive.

## Cài trên iPhone

Bản IPA do quy trình build tạo ra chưa ký. Có thể ký và cài bằng [Sideloadly](https://sideloadly.io/) trên Windows với thiết bị và tài khoản Apple của bạn.

1. Nối iPhone với máy tính qua USB. Xác nhận tin cậy đúng máy tính của bạn trên iPhone nếu được hỏi.
2. Mở Sideloadly, chọn iPhone, kéo tệp **In-van-don-A7.ipa** vào ô IPA và làm theo các bước ký bằng tài khoản Apple của bạn. Không gửi mật khẩu hoặc OTP vào cuộc trò chuyện.
3. Nếu iOS yêu cầu tin cậy nhà phát triển, kiểm tra đúng tài khoản mình vừa dùng tại **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị**. Xem [hướng dẫn của Sideloadly](https://sideloadly.io/faq) nếu gặp lỗi cài đặt.

## In tem rời

1. Vào tab **Tem**. Bạn cũng có thể bấm **In tem** ngay trên màn hình đăng nhập. Các hình tem nằm sẵn trong app. In tem rời không yêu cầu tài khoản Viettel Post và không thay đổi danh sách hay lịch sử in đơn.
2. Chạm thanh máy in, chọn đúng khổ giấy và độ phân giải rồi kết nối máy in. Thiết lập máy in dùng chung với **Đơn nháp**.
3. Chạm vào hình để xem tem lớn. **Máy ảnh** có dòng **Mã đơn hàng** để viết tay trên giấy. Có thêm các tem Cảm ơn, Hàng dễ vỡ, Tránh nước, Quà tặng và Đánh giá.
4. Chọn nhanh số lượng hoặc chạm vào con số để nhập từ 1 đến 99. Kiểm tra số lượng rồi bấm **In**. Nên thử một bản trước khi in hàng loạt.

Với máy in thật, app gửi hình một lần kèm số bản trong [lệnh PRINT của TSPL](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=49). Khi máy đã nhận lệnh, app không thể dừng từng bản trong lô. Máy in ảo nhận từng bản riêng. Trong chế độ **Chia sẻ PDF**, mỗi bản là một trang.

## In vận đơn lần đầu

1. Mở **In vận đơn** và nhập tài khoản Viettel Post. Nếu được yêu cầu OTP, chọn SMS hoặc email rồi nhập mã trong app. Dữ liệu phiên được lưu trong Keychain của thiết bị. App không lưu mật khẩu.
2. Chạm thanh máy in màu đen. Chọn **Loại tem** và đúng kích thước cuộn giấy. Mặc định A7 là 74 × 105 mm, có thêm 75 × 100 và 70 × 100 mm. Đặt độ phân giải theo tem thông số trên máy.
3. Chọn **Bluetooth · TSPL**, bật máy A318BT, chạm **Tìm máy in** và chọn đúng thiết bị. Cho phép Bluetooth khi iPhone hỏi. Chọn **In thử 1 tem**, kiểm tra lề, chiều in và giấy chỉ tiến một tem. Dùng **Chia sẻ PDF** nếu máy không xuất hiện, không hỗ trợ lệnh TSPL hoặc in sai. Trong chế độ PDF hãy mở file trong FlashLabel và kết nối máy in bằng ứng dụng đó.
4. Bấm biểu tượng máy in ở cạnh tên để in một đơn. Để in nhiều đơn, chạm từng tên hoặc **Chọn tất cả**, kiểm tra số đơn đã chọn rồi bấm **In … đơn**. Khi tìm theo tên, **Chọn kết quả** chỉ tác động đến các dòng đang hiện. Những đơn đã chọn trước đó vẫn được giữ và tính vào tổng số sẽ in. Có thể tìm không dấu.
5. Giữ app mở trong lúc gửi. **Chưa in** chuyển sang **Đã in** sau khi app gửi xong lệnh qua Bluetooth, kể cả khi gửi đến máy in ảo. Mỗi đơn có trạng thái riêng trên iPhone theo tài khoản và mã đơn. Đơn in từ ứng dụng khác hoặc trước bản 1.0.5 sẽ chưa có lịch sử. Lấy liên kết, tạo PDF và in tem thử không đổi trạng thái này trên iPhone. Khi bị ngắt, những đơn chưa gửi vẫn được chọn. Kiểm tra tem thực tế ở dòng **Cần kiểm tra** để tránh in trùng.
6. Trong **Tài khoản**, chọn khoảng thời gian tải đơn, từ 7 đến 365 ngày gần nhất. Mặc định là 30 ngày theo giờ Việt Nam. Khi đổi shop, chạm **Đăng xuất** và xác nhận.

## Tốc độ và lịch sử in

- Từ bản 1.0.6, chọn **Phiếu Viettel Post**, **Bluetooth · TSPL** và **Lấy liên kết → Khi hiện tên** để giảm thời gian chờ. App chỉ xin liên kết A7 cho những đơn đang thấy, ưu tiên đơn đã chọn. App giữ tối đa 24 liên kết trong bộ nhớ tối đa 10 phút và xóa chúng khi tải lại danh sách, đăng xuất hoặc đưa app xuống nền. Hãy tải lại danh sách sau khi sửa đơn ở nơi khác.
- Chọn **Khi chọn đơn** để chỉ xin trước liên kết của những đơn đã đánh dấu. Chọn **Khi bấm In** để đợi đến lúc in mới xin liên kết. Với cả ba cách, app chỉ tải nội dung phiếu khi bạn bấm **In**. Khi in qua Bluetooth, app kiểm tra kết nối máy in trước khi tải tem.
- Trong lần thử trên đơn nháp, Viettel Post giữ **Chưa in** khi cấp liên kết và đổi sang **Đã in** ngay khi tải trang in. Xuất PDF cũng tải trang này. Nếu bạn hủy chia sẻ, dừng giữa chừng hoặc mất kết nối máy in, trang web có thể đã ghi **Đã in** cho các phiếu đã tải. App không đặt lại trạng thái trên Viettel Post.
- Khi in nhiều đơn, app xử lý tối đa hai đơn đã chọn cùng lúc và gửi lần lượt đúng thứ tự. Khi đang gửi một tem, app có thể đã tải tem kế tiếp. Lịch sử trên iPhone chỉ cập nhật khi gửi xong từng lệnh Bluetooth. Màn hình kết quả đo từ khi bấm In đến khi app gửi xong. Hãy kiểm tra giấy để xác nhận tem đã ra.
- Máy in ảo bản Nhanh cho Windows nhận lệnh TSPL đã nén không mất dữ liệu. Các gói được đánh số, ráp lại và kiểm tra trước khi xác nhận tem. Máy in thật nhận TSPL nguyên bản ở đúng DPI đã chọn. Xem [cách thử máy in ảo](May-in-ao/Huong-dan.txt).

## Chọn loại tem

- **Phiếu Viettel Post** là lựa chọn mặc định. App xin phiếu theo lựa chọn **In đơn → 1 liên → In A7** cho từng đơn đã chọn. App nhận cả PDF và trang in HTML của Viettel Post. Với trang HTML, app kiểm tra mã ghi dưới mã vạch, hình mã vạch và hình QR, rồi chỉ lấy phần tem. App xoay phiếu ngang cho vừa cuộn giấy. Nếu tải phiếu thất bại, app dừng và thông báo. App không tự chuyển sang tem nội bộ, duyệt đơn, sửa đơn, hủy đơn hay gọi bưu tá.
- Để kiểm tra mẫu trước khi dùng giấy, vào **Máy in A7 → Loại tem → Phiếu Viettel Post**, đặt **Cách in → Chia sẻ PDF** và in thử một đơn nháp. Kiểm tra mã vận đơn trên PDF rồi chọn lại **Bluetooth · TSPL** để in tem. Nếu gặp lỗi, ghi lại thông báo và số HTTP nếu có. Không chia sẻ đường dẫn in vì đường dẫn này có thể mở được thông tin người nhận.
- **Mã nội bộ** là tùy chọn phụ. App tạo tem trên iPhone với tên người nhận, mã đơn nháp, mã vạch Code 128 và dòng nhắc chưa duyệt gửi hàng. Chỉ dùng để phân loại hàng nội bộ.
- Chế độ **Chia sẻ PDF** gộp một trang mỗi đơn. Chỉ lưu và chia sẻ PDF tại nơi bạn tin cậy vì tệp có thể chứa thông tin người nhận.

## Giới hạn và kiểm tra

App dùng luồng đăng nhập và đọc danh sách tương ứng trang [Viettel Post](https://viettelpost.vn/). Giao diện web của hãng có thể thay đổi. Đăng nhập thực tế, quyền lấy phiếu và giao thức của từng phiên bản máy in cần được kiểm tra bằng tài khoản và phần cứng thật. [Thông tin dòng máy A318BT](https://flashlabel.vn/may-in-don-hang-flashlabel-a318bt-in-tu-dien-thoai-kho-a7-in-don-shopee-ma-van-don-phieu-gui-hang/) và [hướng dẫn in PDF của hãng](https://help.flashlabel.com/support/solutions/articles/150000193686-how-to-print-images-and-pdfs-with-ios).

## Mã nguồn

Dùng XcodeGen trên macOS để tạo project từ project.yml và build scheme InVanDon. Workflow trong .github/workflows/ios.yml tạo IPA không ký và chạy XCTest trên iPhone Simulator. Các dữ liệu kiểm thử là dữ liệu giả. Giấy phép phông chữ nằm trong App/Web/fonts/OFL.txt.

Kiểm tra bổ sung trong thư mục checks dùng Python 3. Chạy từ thư mục dự án.

- `python checks/ui.py` dùng Playwright và Chromium để kiểm tra giao diện với dữ liệu mẫu. Ảnh lưu ở .work/check.
- `python checks/ui.py --webkit` chạy lại các thao tác đó trên WebKit.
- `python checks/make_stickers.py` dùng Chromium để tạo các tệp PDF, hình xem trước và danh sách tem trong `App/Web/tem`. Để thêm tem, khai báo thiết kế trong `designs` rồi chạy lại lệnh này.
- `python checks/ipa.py <đường-dẫn-IPA>` kiểm tra cấu trúc bản cài đặt và tài nguyên giao diện.
- `python checks/barcode.py <thư-mục-kết-quả-máy-ảo>` dùng PyMuPDF, Pillow và zxing-cpp để đối chiếu mã vạch trên PDF và gói lệnh TSPL do XCTest tạo.
- `python checks/stickers.py <thư-mục-kết-quả-máy-ảo>` kiểm tra ba bản PDF giống nhau, khổ giấy, chiều xoay, lề và hình tem từ lệnh TSPL so với ảnh trong tab Tem.

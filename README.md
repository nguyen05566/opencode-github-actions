# linux-on-github

Repo mẫu chạy Linux trên GitHub Actions.

## Nội dung

| File | Mục đích |
| --- | --- |
| `.github/workflows/linux.yml` | Chạy thủ công (Actions → `linux` → *Run workflow*): hiển thị thông tin runner Ubuntu (`uname`, `/etc/os-release`, CPU, RAM, ổ đĩa) và chạy lệnh bạn nhập vào ô `command` |

## Cách dùng

1. Vào tab **Actions** → chọn workflow **linux** → **Run workflow**.
2. Ô `command` để trống nếu chỉ muốn xem thông tin máy Linux; hoặc nhập lệnh bất kỳ, ví dụ:
   ```
   python3 --version && pip list | head
   ```
3. Xem kết quả trong log của job.

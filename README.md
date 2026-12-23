# opencode-github-actions

Repo mẫu cài [OpenCode CLI](https://opencode.ai) trong GitHub Actions.

## Nội dung

| File | Mục đích |
| --- | --- |
| `.github/workflows/opencode.yml` | Workflow thủ công (Actions → `opencode` → *Run workflow*): cài CLI bằng `curl -fsSL https://opencode.ai/install \| bash`, sau đó kiểm tra `opencode --version` và `opencode auth list` |

## API key nhập ở đâu?

Key **không** khai báo trong file YAML. Khi mở OpenCode (TUI: gõ `opencode` trong terminal), bạn nhập key ngay trong OpenCode:

```bash
opencode auth login   # chọn provider và dán API key
opencode auth list    # xem các provider đã đăng nhập
```

Lưu ý: TUI cần terminal tương tác nên **không mở được trong GitHub Actions runner** (không có TTY). Workflow này chỉ cài đặt CLI; muốn dùng TUI và nhập key tương tác thì chạy OpenCode trên máy của bạn, trong Colab VM, hoặc trong GitHub Codespaces.

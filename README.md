# opencode-github-actions

Repo mẫu để dùng [OpenCode](https://opencode.ai) ngay trên GitHub Actions.

## Có gì trong repo

| File | Mục đích |
| --- | --- |
| `.github/workflows/opencode.yml` | Comment `/oc ...` hoặc `/opencode ...` trong issue/PR → OpenCode xử lý và trả lời / tạo PR |
| `.github/workflows/opencode-cli.yml` | Cài OpenCode CLI (`curl -fsSL https://opencode.ai/install \| bash`) rồi chạy `opencode run "<prompt>"` thủ công |
| `opencode.json` | Cấu hình model mặc định cho CLI |

## Thiết lập

1. **Thêm API key** của provider bạn dùng vào
   *Settings → Secrets and variables → Actions → New repository secret*,
   ví dụ `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`, `OPENROUTER_API_KEY`...

2. **(Tuỳ chọn) Đổi model** bằng biến repo
   *Settings → Secrets and variables → Actions → Variables*: `OPENCODE_MODEL`
   (mặc định `anthropic/claude-sonnet-5-5`). Với workflow CLI, sửa `model` trong `opencode.json`.

3. **Cấp quyền ghi cho GITHUB_TOKEN** (để OpenCode comment / push được):
   *Settings → Actions → General → Workflow permissions* → chọn
   **Read and write permissions**.

## Cách dùng

- **Trên issue/PR**: comment
  ```
  /oc giải thích lỗi này
  ```
  hoặc
  ```
  /oc fix this
  ```
  OpenCode sẽ đọc thread, có thể tạo branch và mở PR.

- **Thủ công**: tab *Actions* → workflow `opencode-cli` → *Run workflow* → nhập prompt.

## Ghi chú

- Workflow trigger bằng comment chỉ chạy khi file workflow đã có trên nhánh mặc định.
- Nếu muốn dùng chế độ OIDC + GitHub App chính thức (không cần `use_github_token`):
  cài app tại <https://github.com/apps/opencode-agent>, bỏ `GITHUB_TOKEN`/`use_github_token`
  trong workflow và thêm `permissions: id-token: write`.
- Tài liệu đầy đủ: <https://opencode.ai/docs/github/>

# Neovim project profiles

Open a source file with `nvim`, or run `nvim .` and select a file. `:ProjectInfo` shows which profile and directory own the current file. A C++ file in a native plugin and a React file in a docs site can use different tools in the same editor session.

If an editing tool is missing, choose **Fetch tools** to build that profile in the background. **Skip** keeps basic editing available and suppresses the prompt for that profile version. `:ProjectTools` retries or provisions a profile explicitly. The first Java or Unity download can be large. No tool bundle is added to your login `PATH`.

Profiles use project-local `node_modules/.bin`, then the environment that launched Neovim, then their cached Nix tools. For a repo that pins a JDK, compiler or Node version in a dev shell, start with `nix develop -c nvim .`. Install the project's own dependencies as usual. Profile bundles supply editor tools, not application dependencies.

## Daily commands

- `gd`: definition. `grr`: references. `K`: hover. `Ctrl-N` / `Ctrl-P`: select completion; `Ctrl-Y`: accept. `]d` / `[d`: diagnostics.
- `:ProjectFormat`: format the current buffer. Review the change before saving.
- `:ProjectTasks`: select a build, test, or debugging target. Your last choice appears first next time. Use `:ProjectTasks!` to choose another open project. Commands run in a Neovim terminal at the detected root. Use `Ctrl-\ Ctrl-N` to return to normal mode.
- `/` searches the buffer; `:Explore` opens the file browser. Use `:checkhealth vim.lsp` to inspect attached servers.

| Profile | Project workflow |
|---|---|
| Unity | Let Unity generate its C# project files for OmniSharp. Build a detected build profile or Linux player; run EditMode or PlayMode tests. Batch builds/tests need the project free for the batch Editor. To debug instead, open the project in Unity with managed debugging enabled, set a breakpoint with `F9`, then select **Debug: attach Unity Editor**. `F5` continues; `:lua require('dap').step_over()` steps. The adapter targets this project's `Library/EditorInstance.json`. |
| React, Next.js, Vite | Choose a script from `package.json`. TypeScript handles TS/JS and JSX; the Tailwind server starts for projects declaring `tailwindcss`. To debug server-side code, start Node with `--inspect`, choose **Debug: attach to Node inspector**, then use `sb()`, `cont`, or `next` in the debugger. Browser code still runs in the browser. |
| C/C++ | Select a CMake preset, configure a debug build, or run a Make target. Build before choosing **Debug: local executable**. Select the binary, then use `break main`, `run`, and `next` in GDB. Keep a compilation database available to `clangd` for nonstandard include paths. |
| Java / Minecraft | Use the project’s `mvnw` or `gradlew` when present. **Gradle: choose project task** queries the wrapper, including mod-specific tasks. Start a debug-enabled client (e.g. `./gradlew runClient --debug-jvm` for a `JavaExec` task); choose **Debug: attach to JVM** and its JDWP port. Use `stop in package.Class.method`, `cont`, and `where` in `jdb`. |
| Markdown, YAML, Nix | Standalone files work without a project marker. Each format has its own server and formatter; opening a note never requests Java or Unity tools. |

Fetched bundles are GC-rooted links under `stdpath('data')/project-editor` (normally `~/.local/share/nvim/project-editor`). Remove an old link to let normal Nix garbage collection reclaim it. Project selections live under `stdpath('state')/project-editor`.

## Add a stack

Create a JSON file in `users/spyro/modules/productivity/neovim/profiles/`. Its filename is the profile ID. For example, copy `nix.json` to `rust.json` and replace its contents with:

```json
{
  "markers": ["Cargo.toml"],
  "filetypes": ["rust"],
  "packages": ["rust-analyzer", "cargo", "rustc", "rustfmt"],
  "servers": [{"cmd": ["rust-analyzer"]}],
  "commands": {"Build": ["cargo", "build"], "Test": ["cargo", "test"]}
}
```

Use Neovim filetype names and packages from the flake’s pinned `nixpkgs`. The nearest matching directory wins, up to the Git boundary. Set `standalone` only when editing outside a project makes sense. Commands are argument lists; they run only when selected. Without `formatter`, `:ProjectFormat` uses the language server.

From the flake root, run `nvim --headless -l users/spyro/modules/productivity/neovim/check.lua`. Track the new profile with Git before `nix flake check` so the flake sees it. Deploy with `config build two-b`, open a matching file, and confirm the root with `:ProjectInfo`.

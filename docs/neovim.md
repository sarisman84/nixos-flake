# Neovim project profiles

Run `nvim .`, then `:ProjectInfo` to see the profile for the directory. When you open a source file, its nearest project takes over. A C++ plugin and a React docs site can use different tools in the same editor session.

If an editing tool is missing, choose **Fetch tools** to build that profile in the background. **Skip** keeps basic editing available and suppresses the prompt for that profile version. `:ProjectTools` retries or provisions a profile explicitly. The first Java or Unity download can be large. No tool bundle is added to your login `PATH`.

Profiles use project-local `node_modules/.bin`, then the environment that launched Neovim, then their cached Nix tools. For a repo that pins a JDK, compiler or Node version in a dev shell, start with `nix develop -c nvim .`. Install the project's own dependencies as usual. Profile bundles supply editor tools, not application dependencies.

## Daily commands

- **File tree and shell:** `Space e` toggles the file tree. `Space t t` opens a shell in a lower split. Press `Ctrl-\`, then `Ctrl-N` to navigate out of terminal input, or type `exit` to end the shell.
- **OpenCode:** `Space a i` opens an inline prompt for the current buffer, or for highlighted lines in Visual mode. `Space a c` toggles the general chat window. Both use CodeCompanion with the installed `opencode acp` command and your normal OpenCode login.

- **Find files and text:** `Space f f` opens Telescope's file picker; `Space f g` searches file contents; `Space f b` selects an open buffer. NvChad displays open files as tabs. `Tab` / `Shift-Tab` switch files; `Space x` closes the current buffer.
- **Git:** GitSigns marks changed lines in the gutter. `:Gitsigns preview_hunk` shows the diff under the cursor.
- **Plugins and tools:** `:Lazy` shows which plugins have loaded. Plugin versions come from Nix. `:Mason` is available for optional tools; nothing is auto-installed by Mason. Profiles check its `bin` directory last. Use `:ProjectTools` for NixOS-compatible language server binaries.
- **Web:** Emmet expands abbreviations in HTML/JSX/TSX (`Ctrl-Y ,` in insert mode); `nvim-ts-autotag` closes and renames paired tags. Tree-sitter parsers ship with the editor. With `ts_ls` attached, use `:LspTypescriptGoToSourceDefinition`. With `clangd` attached to C/C++, use `:LspClangdSwitchSourceHeader` or `:LspClangdShowSymbolInfo`.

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

## Open scripts from Unity

In each Unity project where you want double-click integration, choose **Package Manager → Install package from disk** and select `~/.local/share/nvim-unity/package.json`. Home Manager supplies the pinned [nvim-unity](https://github.com/apyra/nvim-unity) package and `nvimunity` launcher. Choose **Neovim Code Editor** under **Preferences → External Tools** and **Konsole** under **Preferences → Neovim Settings**. Unity opens the first script in a terminal; later clicks target that editor through `~/.cache/nvimunity.sock`.

`:Ustatus` checks the current project using [nvim-unity-sync](https://github.com/apyra/nvim-unity-sync); `:Usync` updates compile entries in a single-assembly project. For multi-assembly projects like Star Bridge Protocol, retain the Unity integration that generates your `.sln` and per-assembly `.csproj` files. Both sync paths leave those files alone. You can use Neovim for editing and debugging without changing the project's external editor.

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

Use Neovim filetype names and packages from the flake’s pinned `nixpkgs`. Add `"config": "rust_analyzer"` to a server entry to inherit its `nvim-lspconfig` defaults and commands. The profile still owns the executable and root. The nearest matching directory wins, up to the Git boundary. Set `standalone` only when editing outside a project makes sense. Without `formatter`, `:ProjectFormat` uses the language server.

From the flake root, run `nvim --headless -l users/spyro/modules/productivity/neovim/check.lua`. Track the new profile with Git before `nix flake check` so the flake sees it. Deploy with `config build two-b`, open a matching file, and confirm the root with `:ProjectInfo`.
